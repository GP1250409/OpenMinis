#!/usr/bin/env python3
"""Source/algebra gates only; does not compile Swift or render CoreAnimation."""
from pathlib import Path
import math
import random
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PATH = "src/ios/Views/ContentView/Support/NagramOptics.swift"
src = (ROOT / PATH).read_text()
# Fixed pre-change baseline; remains valid after this patch is committed.
BASELINE = "f17fb84bd7956fdefead049f42f1bd0558935f8b"
old = subprocess.check_output(["git", "show", f"{BASELINE}:{PATH}"], cwd=ROOT, text=True)


def section(text, start, end):
    return text.split(start, 1)[1].split(end, 1)[0]


style = section(src, "private static func legacyRimStyle(", "/// Upstream renders")
for token in (
    "fillColor.getHue(nil, saturation: &s, brightness: &b, alpha: &a)",
    "let baseAlpha: CGFloat = isDark ? 0.3 : 0.6",
    "s == 0.0 && abs(a - 0.7) < 0.1 && !isDark",
    "s <= 0.3 && !isDark", "b >= 0.2",
    "let maxAlpha: CGFloat = isDark ? 0.7 : 0.8",
    "alpha: baseAlpha, blendMode: .normal",
    "alpha: 0.7 * baseAlpha, blendMode: .normal",
    "alpha: max(0.5, min(1.0, maxAlpha * s)) * baseAlpha, blendMode: .overlay",
    "alpha: 0.5 * baseAlpha, blendMode: .normal",
):
    assert token in style, token
assert "0.8 * (isClearStyle ? 2.0 : 1.0)" in src
assert "let clearBoost" not in src
assert "outerHairlineLayer.borderWidth = 0.0" in src
assert "(1.0 - a) + a * min(1.0, 2.0 * channel)" in src
assert 'compositingFilter =' not in src
colors = section(src, "    func applyColors()", "    // NextAlone/Nagram-iOS")
assert "Self.legacyRimStyle(fillColor: effectiveFill, isDark: isDark)" in colors
assert "UIColor(cgColor: fillLayer.backgroundColor ?? UIColor.clear.cgColor)" in colors
assert "let rimBase" not in colors
assert "innerRimLayer.borderColor = Self.blend" not in colors
# Preserve local themed fill, filters, accessibility fallback and press/shadow logic.
for start, end in (
    ("    private func rebuildFilters()", "    func applyColors()"),
    ("        if reduce {\n            fillLayer", "        let tintStrength"),
    ("        let baseFill: UIColor", "        // Exact Nagram GlassBackgroundView inner rim"),
    ("    private var navBarSuppressesShadowInLightMode", "struct NagramGlass"),
    ("    /// Records the live press", "    override init(frame:"),
):
    old_part = section(old, start, end)
    new_end = "        // Upstream selects the rim" if end.startswith("        // Exact") else end
    assert old_part == section(src, start, new_end), start
# Animation implementation must differ only in the requested width rule.
start, end = "    func animateShape(", "    override func traitCollectionDidChange"
a, b = section(old, start, end), section(src, start, end)
a = a.replace("let clearBoost = 1.0 - NagramOpticsThemeBridge.currentGlassTintStrength\n        let rimWidth: CGFloat = isClearStyle ? 1.2 : (0.8 + 0.3 * clearBoost)", "let rimWidth = legacyRimWidth")
assert a == b, "shape animation changed beyond rim width"
# Compare premultiplied transparent foreground overlay against normal-source
# equivalent over the same fill, then arbitrary scene; coverage folds into As.
rng = random.Random(20261215)
for _ in range(10000):
    cb, ab, stroke_alpha, coverage, scene = [rng.random() for _ in range(5)]
    alpha = stroke_alpha * coverage
    blend = min(1.0, 2.0 * cb)
    # W3C/CoreGraphics general source-over blend equation (Cs = white).
    upstream = (1-alpha)*ab*cb + (1-ab)*alpha + ab*alpha*blend
    source = (1-ab) + ab*blend
    local = alpha*source + (1-alpha)*ab*cb
    out_alpha = alpha + (1-alpha)*ab
    assert math.isclose(upstream + (1-out_alpha)*scene,
                        local + (1-out_alpha)*scene, abs_tol=1e-12)
print("PASS: upstream rim branches/width, no custom boosts/hairline, preserved fill/accessibility/animation, 10000 transparent overlay samples")
