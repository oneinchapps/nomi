import SwiftUI
import UIKit

extension View {
    /// Waagerechtes Wischen über einer senkrechten ScrollView, z. B. zwischen Wochen. In den Inhalt der ScrollView setzen.
    ///
    /// SwiftUI-Gesten kommen dafür nicht in Frage: Ein `DragGesture` blockiert seit iOS 18 das Scrollen, und eine
    /// Geste am Eltern-View sieht Wischer über Knöpfen nicht. Darum hängt ein UIKit-Pan direkt an der ScrollView.
    /// Er startet nur bei klar waagerechter Bewegung gleich nach dem Aufsetzen – Halten und Ziehen von Einträgen bleibt frei.
    func horizontalSwipe(
        onChanged: @escaping (CGFloat) -> Void,
        onEnded: @escaping (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    ) -> some View {
        background(HorizontalSwipeAttacher(onChanged: onChanged, onEnded: onEnded))
    }
}

private struct HorizontalSwipeAttacher: UIViewRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.coordinator = context.coordinator
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    /// Unsichtbar im Inhalt; sucht beim Einhängen die umgebende ScrollView und setzt dort den Pan an
    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let coordinator else { return }
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            coordinator.attach(to: view)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat) -> Void = { _ in }
        var onEnded: (CGFloat, CGFloat) -> Void = { _, _ in }
        private lazy var pan: QuickPan = {
            let pan = QuickPan(target: self, action: #selector(handle(_:)))
            pan.delegate = self
            return pan
        }()

        func attach(to view: UIView?) {
            guard let view, pan.view !== view else { return }
            pan.view?.removeGestureRecognizer(pan)
            view.addGestureRecognizer(pan)
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            let translation = pan.translation(in: pan.view).x
            switch pan.state {
            case .changed:
                onChanged(translation)
            case .ended:
                onEnded(translation, pan.velocity(in: pan.view).x)
            case .cancelled, .failed:
                onEnded(0, 0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? QuickPan else { return false }
            let velocity = pan.velocity(in: pan.view)
            let isHorizontal = abs(velocity.x) > abs(velocity.y) * 1.5
            // Länger gehalten = Ziehen eines Eintrags, kein Wischen
            let isQuick = ProcessInfo.processInfo.systemUptime - pan.touchedAt < 0.35
            return isHorizontal && isQuick
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }

    /// Merkt sich, wann der Finger aufgesetzt hat
    final class QuickPan: UIPanGestureRecognizer {
        private(set) var touchedAt: TimeInterval = 0

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible { touchedAt = touches.first?.timestamp ?? 0 }
            super.touchesBegan(touches, with: event)
        }
    }
}
