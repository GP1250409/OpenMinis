import SwiftUI

/// The compact title's drawing still hugs its two text rows. Anchor the real
/// buttons to the drawn subtitle so their hit areas can fill the capsule's
/// lower row without moving or resizing either label.
struct CompactChatCapsuleHitAnchors: PreferenceKey {
    struct Target {
        let bounds: Anchor<CGRect>
        let labelValue: String
    }

    struct Value {
        var model: Target?
        var thinking: Target?
    }

    static var defaultValue: Value { Value() }

    static func reduce(value: inout Value, nextValue: () -> Value) {
        let next = nextValue()
        value.model = next.model ?? value.model
        value.thinking = next.thinking ?? value.thinking
    }
}

struct CompactChatCapsuleHitFrames {
    let model: CGRect
    let thinking: CGRect?

    static func resolve(in size: CGSize, model: CGRect, thinking: CGRect?) -> Self {
        let rowTop = min(max(min(model.minY, thinking?.minY ?? model.minY), 0), size.height)
        let rowHeight = size.height - rowTop
        guard let thinking else {
            return Self(model: CGRect(x: 0, y: rowTop, width: size.width, height: rowHeight), thinking: nil)
        }

        // Use the measured order rather than assuming left-to-right layout.
        let modelIsLeading = model.midX <= thinking.midX
        let left = modelIsLeading ? model : thinking
        let right = modelIsLeading ? thinking : model
        let split = min(max((left.maxX + right.minX) / 2, 0), size.width)
        let leftFrame = CGRect(x: 0, y: rowTop, width: split, height: rowHeight)
        let rightFrame = CGRect(x: split, y: rowTop, width: size.width - split, height: rowHeight)
        return Self(model: modelIsLeading ? leftFrame : rightFrame, thinking: modelIsLeading ? rightFrame : leftFrame)
    }
}

struct CompactChatCapsuleHitOverlay: View {
    let anchors: CompactChatCapsuleHitAnchors.Value
    let opensModelPicker: () -> Void
    let opensThinkingSheet: () -> Void

    var body: some View {
        GeometryReader { proxy in
            if let model = anchors.model {
                let frames = CompactChatCapsuleHitFrames.resolve(
                    in: proxy.size,
                    model: proxy[model.bounds],
                    thinking: anchors.thinking.map { proxy[$0.bounds] }
                )
                ZStack {
                    hitButton(frame: frames.model, action: opensModelPicker)
                        .accessibilityLabel(Text("Model", comment: "VoiceOver label for the model picker button"))
                        .accessibilityValue(Text(verbatim: model.labelValue))
                        .accessibilityHint(Text("Opens the model picker", comment: "VoiceOver hint for the model picker button"))
                        .accessibilityIdentifier("chatGlassModelPicker")
                    if let thinking = anchors.thinking, let frame = frames.thinking {
                        hitButton(frame: frame, action: opensThinkingSheet)
                            .accessibilityLabel(Text("Thinking Level"))
                            .accessibilityValue(Text(verbatim: thinking.labelValue))
                            .accessibilityIdentifier("chatGlassThinkingLevel")
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                // Anchors resolved in the outer proxy are already mirrored on
                // RTL devices. Position these invisible controls in those coords.
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private func hitButton(frame: CGRect, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(x: frame.midX, y: frame.midY)
    }
}
