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
            ? .easeOut(duration: 0.15)
            : .spring(response: 0.26, dampingFraction: 0.86)
    }

    var snappySpring: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.12)
            : .spring(response: 0.20, dampingFraction: 0.82)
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
                Rectangle().fill(.regularMaterial)
            }
        }
    }

    private var lowPowerFill: some View {
        let base: Color
        switch (style, colorScheme) {
        case (.chromeBar, .dark):
            base = Color(red: 0.10, green: 0.11, blue: 0.14).opacity(0.96)
        case (.chromeBar, _):
            base = Color(red: 0.97, green: 0.98, blue: 0.99).opacity(0.97)
        case (.regular, .dark):
            base = Color(red: 0.13, green: 0.14, blue: 0.18).opacity(0.95)
        case (.regular, _):
            base = Color(red: 0.98, green: 0.98, blue: 0.99).opacity(0.96)
        case (.ultraThin, .dark):
            base = Color(red: 0.11, green: 0.12, blue: 0.16).opacity(0.93)
        case (.ultraThin, _):
            base = Color(red: 0.98, green: 0.99, blue: 1.00).opacity(0.94)
        }
        return base
    }
}

/// Top-lit specular glass rim shared across Luma floating chrome and overlays.
struct LumaGlassRim: View {
    let cornerRadius: CGFloat
    var accent: Color? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let topColor = colorScheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.75)
        let bottomColor = accent?.opacity(0.32) ?? (colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.08))
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .stroke(
                LinearGradient(
                    colors: [topColor, bottomColor],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
    }
}
