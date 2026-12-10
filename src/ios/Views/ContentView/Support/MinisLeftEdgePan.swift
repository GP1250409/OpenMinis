import UIKit

/// App-owned left-edge shortcuts. This does not replace UIKit's interactive
/// pop recognizer, whose edge width is not publicly configurable.
final class MinisLeftEdgePan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    static let hitWidth: CGFloat = 24
    private let canStart: () -> Bool
    private let onCommit: () -> Void

    init(canStart: @escaping () -> Bool, onCommit: @escaping () -> Void) {
        self.canStart = canStart
        self.onCommit = onCommit
        super.init(target: nil, action: nil)
        delegate = self
        maximumNumberOfTouches = 1
        delaysTouchesBegan = false
        cancelsTouchesInView = true
        addTarget(self, action: #selector(handlePan))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view, canStart() else { return false }
        let x = touch.location(in: view).x - view.bounds.minX
        return x >= 0 && x < Self.hitWidth
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard canStart() else { return false }
        let speed = velocity(in: view)
        return speed.x > 0 && speed.x > abs(speed.y) * 1.5
    }

    @objc private func handlePan() {
        guard state == .ended, canStart() else { return }
        let movement = translation(in: view)
        let speed = velocity(in: view)
        guard movement.x > abs(movement.y) * 1.25,
              movement.x >= 48 || (movement.x >= 18 && speed.x >= 420) else { return }
        onCommit()
    }
}
