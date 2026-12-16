import SwiftUI
import UIKit

/// Tracks iOS Low Power Mode in real time so the UI stays locked at 60fps
/// by swapping expensive real-time backdrop blurs and heavy shadow passes
/// for GPU-light OLED-tuned translucent surfaces automatically.
final class PowerModeMonitor: ObservableObject {
    @Published private(set) var isLowPowerMode: Bool

    private var observer: NSObjectProtocol?

    init() {
        self.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        self.observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
            if self.isLowPowerMode != enabled {
                self.isLowPowerMode = enabled
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var uiSpring: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.18)
            : .spring(response: 0.28, dampingFraction: 0.84)
    }

    var snappySpring: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.14)
            : .spring(response: 0.22, dampingFraction: 0.80)
    }
}

/// Adaptive glass background: uses native SwiftUI Material in normal mode and
/// switches to a crisp, GPU-light translucent surface in Low Power Mode so
/// dragging, scrolling, and transitions stay silky smooth on OLED displays.
struct AdaptiveGlassBackground: View {
    let isLowPowerMode: Bool
    var style: Style = .ultraThin

    enum Style {
        case ultraThin
        case regular
        case chromeBar
    }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if isLowPowerMode {
            lowPowerFill
        } else {
            switch style {
            case .ultraThin:
                Rectangle().fill(.ultraThinMaterial)
            case .regular:
                Rectangle().fill(.regularMaterial)
            case .chromeBar:
                Rectangle().fill(.bar)
            }
        }
    }

    private var lowPowerFill: some View {
        let base: Color
        switch (style, colorScheme) {
        case (.chromeBar, .dark):
            base = Color(red: 0.11, green: 0.11, blue: 0.13)
        case (.chromeBar, _):
            base = Color(red: 0.97, green: 0.97, blue: 0.98)
        case (.regular, .dark):
            base = Color(red: 0.14, green: 0.14, blue: 0.17).opacity(0.94)
        case (.regular, _):
            base = Color(red: 0.98, green: 0.98, blue: 0.99).opacity(0.95)
        case (.ultraThin, .dark):
            base = Color(red: 0.12, green: 0.12, blue: 0.15).opacity(0.92)
        case (.ultraThin, _):
            base = Color(red: 0.98, green: 0.98, blue: 0.99).opacity(0.93)
        }
        return base
    }
}
