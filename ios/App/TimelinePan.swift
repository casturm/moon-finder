import SwiftUI
import UIKit

// Only horizontal pans claim the scrub surface so vertical scrolling remains available.
struct TimelinePan: UIViewRepresentable {
    var onChange: (Double) -> Void
    var onEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.control = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var control: TimelinePan

        init(_ control: TimelinePan) { self.control = control }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed, .ended:
                control.onChange(Double(recognizer.translation(in: recognizer.view).x))
                if recognizer.state == .ended { control.onEnd() }
            case .cancelled, .failed:
                control.onEnd()
            default:
                break
            }
        }
    }
}
