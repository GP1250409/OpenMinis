#!/usr/bin/env python3
"""Run the shipping chat capsule geometry and coordinator read against a small fixture (no UIKit)."""
from pathlib import Path
import subprocess
import tempfile
import textwrap

root = Path(__file__).resolve().parents[1]
ios = root / 'src/ios'
chat = ios / 'Views/Chat/AIChatView'
fill = (chat / 'Support/ChatCapsuleReadingProgressFill.swift').read_text()
nav = (chat / 'AIChatView+NavigationTitle.swift').read_text()
coord = ios / 'Agent/MessageList/CollectionViewMessageListV3/Coordinator'
scroll = (coord / 'MessageListV3Coordinator+Scroll.swift').read_text()
bind = (coord / 'MessageListV3Coordinator+Bindings.swift').read_text()
surface = (ios / 'Views/ContentView/Support/LiquidGlassSurface.swift').read_text()


def between(text, start, end):
    a = text.index(start)
    return text[a:text.index(end, a + len(start))]


compact = between(nav, '        } else if usesCompactGlassNav {', '\n        } else {')
assert 'titleIsVisuallyLocked ? nil' in compact and '.id(ObjectIdentifier(vm))' in compact
assert compact.index('decoration: progress') < compact.index('.overlayPreferenceValue(')
assert nav.count('ChatCapsuleReadingProgressFill(vm: vm)') == 1
assert 'opensModelPicker: { showModelPicker = true }' in compact
assert 'opensThinkingSheet: { showThinkingLevelSheet = true }' in compact
capsule = between(surface, 'struct LiquidGlassNavTitleCapsule:', '// MARK: - UIKit Liquid Glass Disc')
assert 'var decoration: AnyView? = nil' in capsule
assert capsule.index('.background {') < capsule.index('.modifier(LiquidGlassSurface(shape: Capsule()')
assert '.clipShape(Capsule())' in capsule and '.allowsHitTesting(false)' in capsule
assert 'vm.contentOffsetYSignal.map' in fill and 'vm.contentSizeDeltaSignal.map' in fill
assert 'vm.$isNearBottom.map' in fill and 'accessibilityReduceMotion' in fill
assert '@ObservedObject' not in fill and '[weak self, weak vm]' in bind and 'self.vm === vm' in bind

geometry = between(fill, 'enum ChatCapsuleReadingProgressGeometry', '\n/// Only this small')
read = between(scroll, '        func captureChatCapsuleReadingProgress()', '\n        /// Diagnostics:')
bottom = between(scroll, '        func bottomRestingOffset(', '\n        /// When content overflows')
stubs = '''
import Foundation
struct Insets { var top: CGFloat = 0; var bottom: CGFloat = 0 }
final class UIScrollView {
    var bounds = CGRect(x: 0, y: 0, width: 390, height: 600)
    var adjustedContentInset = Insets(top: 64, bottom: 200)
    var safeAreaInsets = Insets(bottom: 30)
    var contentSize = CGSize(width: 390, height: 1200)
    var contentOffset = CGPoint(x: 0, y: 358)
    var window: Int? = 1
}
struct Model { var isLoadingSession = false; var messages = [1, 2, 3] }
struct Controller { var collectionView = UIScrollView() }
final class Coordinator {
    enum Mode { case userBrowsing, autoScrolling }
    var scrollMode: Mode = .userBrowsing
    var vm: Model? = Model()
    var viewController: Controller? = Controller()
    var isAnimatingScrollToBottom = false
    var searchHidesComposer = false
    static let searchBottomInset: CGFloat = 16
    let baseBottomInset: CGFloat = 150
    let nearBottomThreshold: CGFloat = 20
}
'''
checks = '''
var checks = 0
func expect(_ pass: Bool, _ context: String) {
    precondition(pass, context)
    checks += 1
}
let coord = Coordinator()
let cv = coord.viewController!.collectionView
func progress() -> CGFloat? { coord.captureChatCapsuleReadingProgress() }
expect(progress() == 0.5, "halfway, excluding transient bottom padding")
cv.adjustedContentInset.bottom = 290
expect(progress() == 0.5, "padding inflation cannot change the indication")
cv.contentOffset.y = -80
expect(progress() == 0, "rubber-band above first row clamps to zero")
cv.contentOffset.y = 759
expect(progress()! > 0.97, "approaching bottom remains visible")
cv.contentOffset.y = 760
expect(progress() == nil, "hide at bottom tolerance")
cv.contentOffset.y = 900
expect(progress() == nil, "bottom bounce stays hidden")
cv.contentOffset.y = 358
coord.scrollMode = .autoScrolling
expect(progress() == nil, "stream auto-follow stays hidden even with an unsettled offset")
coord.isAnimatingScrollToBottom = true
expect(progress() == 0.5, "explicit animated return can still follow the offset")
coord.isAnimatingScrollToBottom = false
coord.scrollMode = .userBrowsing
coord.searchHidesComposer = true
cv.contentOffset.y = 291
expect(progress() == 0.5, "search uses its own bottom inset")
coord.searchHidesComposer = false
cv.contentOffset.y = 358
cv.contentSize.height = 2044
expect(progress() == 0.25, "a larger loaded range recomputes proportion")
cv.bounds.size.height = 0
expect(progress() == nil, "pre-layout viewport")
cv.bounds.size.height = 600
cv.contentSize.height = 100
expect(progress() == nil, "short conversation")
cv.contentSize.height = 1200
coord.vm?.isLoadingSession = true
expect(progress() == nil, "no decoration during session load")
coord.vm?.isLoadingSession = false
coord.vm?.messages = []
expect(progress() == nil, "empty draft")
coord.vm = Model()
cv.window = nil
expect(progress() == nil, "unmounted list cannot publish old progress")
for travel in stride(from: CGFloat(128), through: 8192, by: 128) {
    for i in 0..<32 {
        let fraction = CGFloat(i) / 32
        let top: CGFloat = -60
        let position = top + travel * fraction
        let result = ChatCapsuleReadingProgressGeometry.fraction(offset: position, top: top,
                                                                bottom: top + travel, hideWithin: 0)
        expect(result == fraction, "offset normalized continuously")
    }
}
expect(ChatCapsuleReadingProgressGeometry.fraction(offset: .nan, top: 0, bottom: 500, hideWithin: 20) == nil,
       "invalid geometry never reaches a layer frame")
print("CHAT_CAPSULE_READING_PROGRESS_OK checks=\\(checks)")
'''
with tempfile.TemporaryDirectory(prefix='chat-capsule-progress-') as d:
    folder = Path(d)
    program = folder / 'main.swift'
    program.write_text(stubs + '\n' + geometry + '\nextension Coordinator {\n'
                       + textwrap.dedent(read) + textwrap.dedent(bottom) + '\n}\n' + checks)
    executable = folder / 'check'
    subprocess.run(['swiftc', '-swift-version', '5', str(program), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
print('CHAT_CAPSULE_READING_PROGRESS_WIRING_OK compact only, no hits; no chat-wide published progress')
