#!/usr/bin/env python3
"""
Source & asset catalog integrity regression gate for MinisMod Tabler Icons.

Verifies:
  1. Every SF Symbol literal passed to `Image(minisSymbol:)`, `Label(..., minisSymbol:)`,
     and `UIImage.minisSymbol(...)` across src/ios is mapped in `src/ios/Shared/MinisIcons.swift`.
  2. Every asset referenced by `MinisIcons.swift` (`sfToTabler` + `customAssetToTabler`)
     exists in `src/ios/TablerIcons.xcassets/<name>.symbolset/` with valid `Contents.json`
     and valid Apple SF Symbols Template v.3.0 SVG (`Notes`, `Guides`, `Symbols`,
     `Ultralight-S`, `Regular-S`, `Black-S`, matching path counts & pure M/L/C/Z commands).
  3. Zero unmigrated `Image(systemName:)` or `UIImage(systemName:)` calls remain outside
     allowed fallback/test/shim files.
  4. `project.pbxproj` wires `MinisIcons.swift` and `TablerIcons.xcassets` into both
     `Minis` and `AgentWidgetExtension`.
"""
import json, os, re, sys
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
IOS = ROOT / "src/ios"
CATALOG = IOS / "TablerIcons.xcassets"
REGISTRY = IOS / "Shared/MinisIcons.swift"
PBX = IOS / "Minis.xcodeproj/project.pbxproj"

def main():
    assert REGISTRY.is_file(), "Missing src/ios/Shared/MinisIcons.swift"
    assert CATALOG.is_dir(), "Missing src/ios/TablerIcons.xcassets"
    assert (CATALOG / "Contents.json").is_file(), "Missing TablerIcons.xcassets/Contents.json"

    reg_text = REGISTRY.read_text(encoding="utf-8")
    mapped = dict(re.findall(r'"([^"]+)":\s*"(tb\.[^"]+)"', reg_text))
    assert len(mapped) >= 300, f"Expected >= 300 mapped icons, got {len(mapped)}"

    # 1. Verify every asset referenced in MinisIcons.swift exists and is valid Template v.3.0 SVG
    assets = sorted(set(mapped.values()))
    svg_checks = 0
    for asset in assets:
        ss_dir = CATALOG / f"{asset}.symbolset"
        assert ss_dir.is_dir(), f"Missing symbolset dir: {ss_dir}"
        cj_path = ss_dir / "Contents.json"
        assert cj_path.is_file(), f"Missing Contents.json in {ss_dir}"
        cj = json.loads(cj_path.read_text(encoding="utf-8"))
        assert cj["symbols"][0]["filename"] == f"{asset}.svg", f"Bad Contents.json filename for {asset}"
        svg_path = ss_dir / f"{asset}.svg"
        assert svg_path.is_file(), f"Missing SVG file: {svg_path}"
        svg_txt = svg_path.read_text(encoding="utf-8")
        tree = ET.fromstring(svg_txt)
        ids = {el.attrib.get("id") for el in tree.iter() if "id" in el.attrib}
        for req_id in ("Notes", "Guides", "Symbols", "Capline-S", "Baseline-S", "H-reference",
                       "left-margin-Ultralight-S", "right-margin-Ultralight-S",
                       "left-margin-Regular-S", "right-margin-Regular-S",
                       "left-margin-Black-S", "right-margin-Black-S",
                       "Ultralight-S", "Regular-S", "Black-S"):
            assert req_id in ids, f"{asset}.svg missing required id={req_id}"
        # Ensure all 3 weight groups have identical path counts and only M/L/C/Z commands
        counts = []
        for wid in ("Ultralight-S", "Regular-S", "Black-S"):
            grp = next(el for el in tree.iter() if el.attrib.get("id") == wid)
            paths = [p.attrib.get("d", "") for p in grp if p.tag.endswith("path")]
            assert paths, f"{asset}.svg {wid} has no paths"
            for d in paths:
                bad_cmds = set(re.findall(r"[A-Za-z]", d)) - {"M", "L", "C", "Z"}
                assert not bad_cmds, f"{asset}.svg {wid} has non-cubic commands: {bad_cmds}"
            counts.append(len(paths))
        assert len(set(counts)) == 1, f"{asset}.svg mismatched weight path counts: {counts}"
        svg_checks += 1

    # 2. Verify all minisSymbol string literals across src/ios are mapped
    skip_parts = ("/MinisTests/", "/MinisUITests/", "/Shared/MinisIcons.swift", "/Shared/Platform/PlatformImage.swift")
    unmapped_literals = set()
    stray_system_calls = []
    for path in sorted(IOS.rglob("*.swift")):
        sp = str(path)
        if any(k in sp for k in skip_parts):
            continue
        txt = path.read_text(encoding="utf-8")
        for m in re.finditer(r'(?:minisSymbol:\s*"|minisSymbol\(\s*")([a-z0-9]+(?:\.[a-z0-9]+)*)"', txt):
            sym = m.group(1)
            if sym not in mapped:
                unmapped_literals.add((sp.replace(str(IOS) + "/", ""), sym))
        # Check for stray real Image(systemName:) / UIImage(systemName:) / Label(..., systemImage:) outside comments/strings
        # Simple check: exclude triple-quoted sample blocks in Debug/SessionDataSimulator.swift
        if not sp.endswith("Debug/SessionDataSimulator.swift"):
            for i, line in enumerate(txt.splitlines(), 1):
                code = line.split("//", 1)[0]
                if re.search(r'\b(?:Image|UIImage)\s*\(\s*systemName:', code):
                    stray_system_calls.append(f"{sp.replace(str(IOS)+'/', '')}:{i}: {code.strip()}")
                elif re.search(r'\bLabel\s*\([^;\n]*\bsystemImage:', code):
                    stray_system_calls.append(f"{sp.replace(str(IOS)+'/', '')}:{i}: {code.strip()}")

    assert not unmapped_literals, f"Unmapped minisSymbol literals: {sorted(unmapped_literals)[:20]}"
    assert not stray_system_calls, f"Stray unmigrated systemName calls: {stray_system_calls[:10]}"

    # 3. Verify project.pbxproj wiring
    pbx_txt = PBX.read_text(encoding="utf-8")
    for token in (
        "E5TB00001 /* TablerIcons.xcassets in Resources */",
        "E5TB00002 /* TablerIcons.xcassets in Resources */",
        "E5TB00003 /* MinisIcons.swift in Sources */",
        "E5TB00004 /* MinisIcons.swift in Sources */",
        "E5TB00011 /* TablerIcons.xcassets */",
        "E5TB00012 /* MinisIcons.swift */",
    ):
        assert pbx_txt.count(token) >= 2, f"project.pbxproj missing wiring for {token}"

    # 4. Verify AppearanceSettingsView & MinisApp icon style toggle wiring
    app_txt = (IOS / "MinisApp.swift").read_text(encoding="utf-8")
    assert 'MinisIcons.defaultsKey' in app_txt and '.id(appLanguage)' in app_txt and '.id(minisIconStyle)' in app_txt
    appear_txt = (IOS / "Views/Settings/AppearanceSettingsView.swift").read_text(encoding="utf-8")
    assert '@AppStorage("minisIconStyle")' in appear_txt
    assert '"Tabler 图标"' in appear_txt and '"SF 图标"' in appear_txt
    assert '"Tabler Icons"' in appear_txt and '"SF Symbols"' in appear_txt
    icon_sec = appear_txt[appear_txt.index('isZhLocale ? "图标风格" : "Icon Style"'):appear_txt.index('isZhLocale ? "图标" : "Icons"')]
    assert icon_sec.index('UserDefaults.standard.set("appearance", forKey: "pendingSettingsReopen")') < icon_sec.index('ViewModelCache.shared.suspendAllForTreeRemount()') < icon_sec.index('minisIconStyle = newValue')

    print(f"TABLER_ICONS_REGRESSION_PASS mapped={len(mapped)} symbolsets={svg_checks} stray=0")

if __name__ == "__main__":
    main()
