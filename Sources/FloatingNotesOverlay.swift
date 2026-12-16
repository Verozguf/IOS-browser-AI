import SwiftUI
import UIKit

struct FloatingNotesOverlay: View {
    @Binding var notes: String
    let cardOpacity: Double
    let isLowPowerMode: Bool
    let latestAIAnswer: String?
    let onCopied: () -> Void
    let onClose: () -> Void

    @State private var origin: CGPoint?
    @State private var isMinimized = false
    @State private var didCopy = false
    @State private var copyToken = UUID()
    @State private var confirmClear = false
    @State private var clearToken = UUID()
    @State private var renderedSize = CGSize(width: 268, height: 220)
    @GestureState private var dragDelta: CGSize = .zero

    private let coordinateSpaceName = "notesOverlaySpace"
    private let edgePadding: CGFloat = 8

    private var isDragging: Bool {
        dragDelta != .zero
    }

    private var uiAnim: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.28, dampingFraction: 0.84)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Group {
                    if isMinimized {
                        minimizedPill(in: geo.size)
                    } else {
                        expandedPad(in: geo.size)
                    }
                }
                .background(
                    GeometryReader { cardProxy in
                        Color.clear
                            .preference(key: NotesCardSizeKey.self, value: cardProxy.size)
                    }
                )
                .scaleEffect(isDragging ? 1.015 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isDragging)
                .opacity(isDragging ? max(cardOpacity, 0.94) : cardOpacity)
                .offset(liveClampedOffset(in: geo.size))
                .transition(.scale(scale: 0.93).combined(with: .opacity))
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: coordinateSpaceName)
            .animation(uiAnim, value: isMinimized)
        }
        .onPreferenceChange(NotesCardSizeKey.self) { newSize in
            guard !isDragging else { return }
            if newSize.width > 0 && newSize.height > 0 && newSize != renderedSize {
                renderedSize = newSize
            }
        }
    }

    private func cardWidth(in container: CGSize) -> CGFloat {
        min(max(container.width - 52, 220), 296)
    }

    private func clampedPoint(_ raw: CGPoint, in container: CGSize) -> CGPoint {
        let estimatedW = isMinimized ? min(renderedSize.width, 160) : cardWidth(in: container)
        let estimatedH = isMinimized ? min(renderedSize.height, 40) : max(renderedSize.height, 212)
        let width = min(estimatedW, max(1, container.width - edgePadding * 2))
        let height = min(estimatedH, max(1, container.height - edgePadding * 2))
        let maxX = max(edgePadding, container.width - width - edgePadding)
        let maxY = max(edgePadding, container.height - height - edgePadding)
        return CGPoint(
            x: min(max(raw.x, edgePadding), maxX),
            y: min(max(raw.y, edgePadding), maxY)
        )
    }

    private func baseOrigin(in container: CGSize) -> CGPoint {
        let defaultPoint = CGPoint(
            x: max(edgePadding, container.width - cardWidth(in: container) - edgePadding),
            y: max(edgePadding, container.height * 0.16)
        )
        return clampedPoint(origin ?? defaultPoint, in: container)
    }

    private func liveClampedOffset(in container: CGSize) -> CGSize {
        let base = baseOrigin(in: container)
        if dragDelta == .zero {
            return CGSize(width: base.x, height: base.y)
        }
        let shifted = clampedPoint(
            CGPoint(x: base.x + dragDelta.width, y: base.y + dragDelta.height),
            in: container
        )
        return CGSize(width: shifted.x, height: shifted.y)
    }

    private func dragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(coordinateSpaceName))
            .updating($dragDelta) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                let base = baseOrigin(in: container)
                origin = clampedPoint(
                    CGPoint(x: base.x + value.translation.width, y: base.y + value.translation.height),
                    in: container
                )
            }
    }

    private func minimizedPill(in container: CGSize) -> some View {
        HStack(spacing: 6) {
            Button(action: {
                Haptics.light()
                isMinimized = false
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "note.text")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.orange)
                    Text("Шпаргалка")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.primary)
                }
                .padding(.vertical, 6)
                .padding(.leading, 10)
            }
            .buttonStyle(.plain)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .padding(.trailing, 5)
        }
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.12 : (isDragging ? 0.24 : 0.16)),
            radius: isLowPowerMode ? 5 : (isDragging ? 14 : 9),
            x: 0,
            y: isLowPowerMode ? 2 : 4
        )
        .highPriorityGesture(dragGesture(in: container))
    }

    private func expandedPad(in container: CGSize) -> some View {
        let width = cardWidth(in: container)

        return VStack(alignment: .leading, spacing: 0) {
            // Draggable Header
            VStack(spacing: 4) {
                Capsule()
                    .fill(isDragging ? Color.orange.opacity(0.85) : Color.secondary.opacity(0.38))
                    .frame(width: isDragging ? 36 : 30, height: 3.5)
                    .padding(.top, 5)
                    .animation(.easeOut(duration: 0.16), value: isDragging)

                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "note.text")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("Шпаргалка")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(.orange)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(Capsule())

                    Spacer(minLength: 4)

                    if let aiText = latestAIAnswer?.trimmingCharacters(in: .whitespacesAndNewlines), !aiText.isEmpty {
                        headerButton(systemName: "plus.bubble", tint: .purple, label: "Додати останню відповідь ШІ") {
                            Haptics.selection()
                            if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                notes = aiText
                            } else {
                                notes += "\n\n• \(aiText)"
                            }
                        }
                    }

                    if !notes.isEmpty {
                        headerButton(
                            systemName: confirmClear ? "trash.fill" : "trash",
                            tint: confirmClear ? .red : .secondary,
                            label: confirmClear ? "Натисніть ще раз, щоб очистити" : "Очистити шпаргалку"
                        ) {
                            if confirmClear {
                                notes = ""
                                confirmClear = false
                                Haptics.medium()
                            } else {
                                Haptics.light()
                                let token = UUID()
                                clearToken = token
                                confirmClear = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                    if clearToken == token { confirmClear = false }
                                }
                            }
                        }
                        .animation(.easeOut(duration: 0.16), value: confirmClear)

                        headerButton(
                            systemName: didCopy ? "checkmark" : "doc.on.doc",
                            tint: didCopy ? .green : .secondary,
                            label: "Копіювати шпаргалку"
                        ) {
                            UIPasteboard.general.string = notes
                            onCopied()
                            Haptics.success()
                            let token = UUID()
                            copyToken = token
                            didCopy = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                if copyToken == token { didCopy = false }
                            }
                        }
                    }

                    headerButton(systemName: "minus", tint: .secondary, label: "Згорнути") {
                        Haptics.light()
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        isMinimized = true
                    }

                    headerButton(systemName: "xmark", tint: .secondary, label: "Закрити") {
                        Haptics.light()
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        onClose()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(dragGesture(in: container))

            Divider()
                .opacity(0.45)

            ZStack(alignment: .topLeading) {
                if notes.isEmpty {
                    Text("Запишіть формули, дати або конспект...")
                        .font(.system(size: 13.5))
                        .foregroundColor(.secondary.opacity(0.65))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }

                TransparentTextEditor(text: $notes)
                    .frame(height: 162)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
        }
        .frame(width: width)
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .ultraThin))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(isDragging ? 0.55 : 0.32), lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.14 : (isDragging ? 0.24 : 0.16)),
            radius: isLowPowerMode ? 6 : (isDragging ? 16 : 12),
            x: 0,
            y: isLowPowerMode ? 3 : (isDragging ? 8 : 5)
        )
    }

    private func headerButton(
        systemName: String,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 22, height: 22)
                .background(Color(uiColor: .secondarySystemFill))
                .clipShape(Circle())
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.84))
        .accessibilityLabel(label)
    }
}

private struct TransparentTextEditor: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        textView.textColor = .label
        textView.isScrollEnabled = true
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 4, bottom: 8, right: 4)
        textView.text = text
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.markedTextRange == nil && uiView.text != text {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var text: String

        init(text: Binding<String>) {
            _text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            let updated = textView.text ?? ""
            if text != updated {
                text = updated
            }
        }
    }
}

private struct NotesCardSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}
