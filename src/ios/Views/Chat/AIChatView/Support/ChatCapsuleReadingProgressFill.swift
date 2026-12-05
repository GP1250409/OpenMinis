import Combine
import SwiftUI

/// Position in the currently loaded conversation, using the list's own top
/// and natural bottom rather than the offset including temporary blank space.
enum ChatCapsuleReadingProgressGeometry {
    static func fraction(offset: CGFloat, top: CGFloat, bottom: CGFloat, hideWithin: CGFloat) -> CGFloat? {
        let travel = bottom - top
        guard offset.isFinite, travel.isFinite, hideWithin.isFinite, hideWithin >= 0,
              travel > max(1, hideWithin), bottom - offset > hideWithin else { return nil }
        return min(1, max(0, (offset - top) / travel))
    }
}

/// Only this small background layer observes the scroll stream. Don't put its
/// value in the chat VM's observable state or the toolbar's Equatable key.
@MainActor
struct ChatCapsuleReadingProgressFill: View {
    let vm: AIChatViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fraction: CGFloat = 0
    @State private var visible = false

    var body: some View {
        GeometryReader { geometry in
            // Ported from Nagram BrowserAddressBarComponent.swift (L570):
            // `navigationBar.primaryTextColor` subtle tint fill across capsule width.
            Rectangle()
                .fill(ChatColors.primaryText.opacity(colorScheme == .dark ? 0.11 : 0.08))
                .frame(width: geometry.size.width * fraction, height: geometry.size.height)
                .animation(nil, value: fraction)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(visible ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: visible)
        .onAppear(perform: refresh)
        .onReceive(viewportChanges) { _ in refresh() }
    }

    private var viewportChanges: AnyPublisher<Void, Never> {
        // Offsets, dynamic row heights and settled jump/inset transitions.
        // Sample after UIKit's synchronous layout and limit bursts to ~1/frame.
        Publishers.Merge3(
            vm.contentOffsetYSignal.map { _ in () },
            vm.contentSizeDeltaSignal.map { _ in () },
            vm.$isNearBottom.map { _ in () }
        )
        .throttle(for: .milliseconds(16), scheduler: DispatchQueue.main, latest: true)
        .eraseToAnyPublisher()
    }

    private func refresh() {
        if let next = vm.captureChatCapsuleReadingProgress?() {
            if fraction != next { fraction = next }
            if !visible { visible = true }
        } else if visible {
            // Retain the final width while fading out at the newest message.
            visible = false
        }
    }
}
