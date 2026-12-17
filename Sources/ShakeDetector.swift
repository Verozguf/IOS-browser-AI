import SwiftUI
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("BypassBrowserDeviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

/// Attaches silent, non-blocking 2-finger (Immersive fullscreen chrome toggle)
/// and 3-finger (Stealth Mode toggle) tap recognizers to the active UIWindow.
struct MultiFingerTapWindowInstaller: UIViewRepresentable {
    let isTwoFingerEnabled: Bool
    let isThreeFingerEnabled: Bool
    let onTwoFingerTap: () -> Void
    let onThreeFingerTap: () -> Void

    func makeUIView(context: Context) -> MultiFingerTapHostView {
        let view = MultiFingerTapHostView()
        view.isTwoFingerEnabled = isTwoFingerEnabled
        view.isThreeFingerEnabled = isThreeFingerEnabled
        view.onTwoFingerTap = onTwoFingerTap
        view.onThreeFingerTap = onThreeFingerTap
        return view
    }

    func updateUIView(_ uiView: MultiFingerTapHostView, context: Context) {
        uiView.isTwoFingerEnabled = isTwoFingerEnabled
        uiView.isThreeFingerEnabled = isThreeFingerEnabled
        uiView.onTwoFingerTap = onTwoFingerTap
        uiView.onThreeFingerTap = onThreeFingerTap
    }

    final class MultiFingerTapHostView: UIView, UIGestureRecognizerDelegate {
        var onTwoFingerTap: (() -> Void)?
        var onThreeFingerTap: (() -> Void)?

        var isTwoFingerEnabled: Bool = true {
            didSet {
                twoFingerRecognizer.isEnabled = isTwoFingerEnabled
            }
        }

        var isThreeFingerEnabled: Bool = true {
            didSet {
                threeFingerRecognizer.isEnabled = isThreeFingerEnabled
            }
        }

        private weak var attachedWindow: UIWindow?

        private lazy var threeFingerRecognizer: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap(_:)))
            recognizer.numberOfTouchesRequired = 3
            recognizer.numberOfTapsRequired = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        private lazy var twoFingerRecognizer: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
            recognizer.numberOfTouchesRequired = 2
            recognizer.numberOfTapsRequired = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            isHidden = true
            // Ensure a 3-finger Stealth tap never accidentally also triggers a 2-finger Immersive tap.
            twoFingerRecognizer.require(toFail: threeFingerRecognizer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil {
                detachFromWindow()
            }
            super.willMove(toWindow: newWindow)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window !== attachedWindow else { return }
            detachFromWindow()
            if let window = window {
                threeFingerRecognizer.isEnabled = isThreeFingerEnabled
                twoFingerRecognizer.isEnabled = isTwoFingerEnabled
                window.addGestureRecognizer(threeFingerRecognizer)
                window.addGestureRecognizer(twoFingerRecognizer)
                attachedWindow = window
            }
        }

        deinit {
            detachFromWindow()
        }

        private func detachFromWindow() {
            attachedWindow?.removeGestureRecognizer(threeFingerRecognizer)
            attachedWindow?.removeGestureRecognizer(twoFingerRecognizer)
            attachedWindow = nil
        }

        @objc private func handleTwoFingerTap(_ gesture: UITapGestureRecognizer) {
            guard isTwoFingerEnabled, gesture.state == .ended else { return }
            onTwoFingerTap?()
        }

        @objc private func handleThreeFingerTap(_ gesture: UITapGestureRecognizer) {
            guard isThreeFingerEnabled, gesture.state == .ended else { return }
            onThreeFingerTap?()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if (gestureRecognizer === twoFingerRecognizer && otherGestureRecognizer === threeFingerRecognizer) ||
                (gestureRecognizer === threeFingerRecognizer && otherGestureRecognizer === twoFingerRecognizer) {
                return false
            }
            return true
        }
    }
}
