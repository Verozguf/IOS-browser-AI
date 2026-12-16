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

/// Attaches a silent, non-blocking 3-finger tap gesture recognizer to the active UIWindow
/// so Stealth Mode can be toggled anywhere on screen without shaking the phone.
struct ThreeFingerTapWindowInstaller: UIViewRepresentable {
    let isEnabled: Bool
    let onTrigger: () -> Void

    func makeUIView(context: Context) -> StealthTapHostView {
        let view = StealthTapHostView()
        view.isTapEnabled = isEnabled
        view.onTrigger = onTrigger
        return view
    }

    func updateUIView(_ uiView: StealthTapHostView, context: Context) {
        uiView.isTapEnabled = isEnabled
        uiView.onTrigger = onTrigger
    }

    final class StealthTapHostView: UIView, UIGestureRecognizerDelegate {
        var onTrigger: (() -> Void)?
        var isTapEnabled: Bool = true {
            didSet {
                tapRecognizer.isEnabled = isTapEnabled
            }
        }

        private weak var attachedWindow: UIWindow?
        private lazy var tapRecognizer: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap(_:)))
            recognizer.numberOfTouchesRequired = 3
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
                tapRecognizer.isEnabled = isTapEnabled
                window.addGestureRecognizer(tapRecognizer)
                attachedWindow = window
            }
        }

        deinit {
            detachFromWindow()
        }

        private func detachFromWindow() {
            attachedWindow?.removeGestureRecognizer(tapRecognizer)
            attachedWindow = nil
        }

        @objc private func handleThreeFingerTap(_ gesture: UITapGestureRecognizer) {
            guard isTapEnabled, gesture.state == .ended else { return }
            onTrigger?()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
