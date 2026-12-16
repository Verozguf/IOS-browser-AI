import SwiftUI
import UIKit

struct CropSelectionOverlay: View {
    let provider: AIProvider
    let isLowPowerMode: Bool
    let onConfirm: (CGRect) -> Void
    let onCancel: () -> Void

    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var finalizedRect: CGRect?

    private var activeRect: CGRect? {
        if let start = dragStart, let current = dragCurrent {
            return normalizedRect(from: start, to: current)
        }
        return finalizedRect
    }

    private var hasValidSelection: Bool {
        guard let rect = finalizedRect, dragStart == nil else { return false }
        return rect.width >= 36 && rect.height >= 36
    }

    var body: some View {
        GeometryReader { geo in
            let container = geo.size
            ZStack(alignment: .topLeading) {
                // Translucent dim with clear cutout over selected region
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: container))
                    if let rect = activeRect, rect.width > 4, rect.height > 4 {
                        path.addRoundedRect(in: rect, cornerSize: CGSize(width: 10, height: 10))
                    }
                }
                .fill(Color.black.opacity(0.46), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .gesture(cropDragGesture(in: container))

                // Selection border + glowing corner brackets
                if let rect = activeRect, rect.width > 4, rect.height > 4 {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(provider.accentColor, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)

                    CropCornerBrackets(rect: rect, color: .white)
                        .allowsHitTesting(false)
                }

                // Top instruction pill
                HStack(spacing: 8) {
                    Image(systemName: "crop")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(provider.accentColor)

                    Text(hasValidSelection ? "Область вибрано" : "Обведіть задачу пальцем")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button(action: {
                        Haptics.light()
                        onCancel()
                    }) {
                        Text("Скасувати")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.93))
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 7)
                .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(provider.accentColor.opacity(0.32), lineWidth: 1)
                )
                .compositingGroup()
                .shadow(color: Color.black.opacity(isLowPowerMode ? 0.14 : 0.22), radius: isLowPowerMode ? 5 : 12, x: 0, y: isLowPowerMode ? 2 : 4)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .top)

                // Floating action bar near selection once finger lifts
                if hasValidSelection, let rect = finalizedRect {
                    actionBar(for: rect, in: container)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(isLowPowerMode ? .easeOut(duration: 0.16) : .spring(response: 0.24, dampingFraction: 0.84), value: hasValidSelection)
        }
    }

    private func actionBar(for rect: CGRect, in container: CGSize) -> some View {
        let showBelow = rect.maxY + 64 < container.height
        let barY = showBelow
            ? min(container.height - 34, rect.maxY + 28)
            : max(68, rect.minY - 28)
        let barX = min(max(rect.midX, 118), max(118, container.width - 118))

        return HStack(spacing: 8) {
            Button(action: {
                Haptics.light()
                finalizedRect = nil
            }) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 34, height: 34)
                    .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.9))
            .accessibilityLabel("Виділити заново")

            Button(action: {
                Haptics.medium()
                onConfirm(rect)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: provider.iconName)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Запитати \(provider.shortButtonTitle)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(provider.accentColor)
                .clipShape(Capsule())
                .compositingGroup()
                .shadow(
                    color: provider.accentColor.opacity(isLowPowerMode ? 0.24 : 0.4),
                    radius: isLowPowerMode ? 4 : 8,
                    x: 0,
                    y: isLowPowerMode ? 2 : 3
                )
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.94))
        }
        .position(x: barX, y: barY)
    }

    private func cropDragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let clampedStart = clampPoint(value.startLocation, in: container)
                let clampedCurrent = clampPoint(value.location, in: container)
                if dragStart == nil {
                    finalizedRect = nil
                    Haptics.selection()
                }
                dragStart = clampedStart
                dragCurrent = clampedCurrent
            }
            .onEnded { value in
                let clampedStart = clampPoint(value.startLocation, in: container)
                let clampedEnd = clampPoint(value.location, in: container)
                let rect = normalizedRect(from: clampedStart, to: clampedEnd)
                dragStart = nil
                dragCurrent = nil
                if rect.width >= 36 && rect.height >= 36 {
                    finalizedRect = rect
                    Haptics.light()
                } else {
                    finalizedRect = nil
                }
            }
    }

    private func clampPoint(_ pt: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(pt.x, 4), max(4, size.width - 4)),
            y: min(max(pt.y, 4), max(4, size.height - 4))
        )
    }

    private func normalizedRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }
}

private struct CropCornerBrackets: View {
    let rect: CGRect
    let color: Color

    var body: some View {
        Canvas { context, _ in
            let len: CGFloat = min(14, min(rect.width, rect.height) * 0.35)
            var path = Path()

            // Top-left
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))

            // Top-right
            path.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))

            // Bottom-left
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - len))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + len, y: rect.maxY))

            // Bottom-right
            path.move(to: CGPoint(x: rect.maxX - len, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - len))

            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            )
        }
    }
}
