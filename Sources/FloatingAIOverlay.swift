import SwiftUI
import UIKit

struct FloatingAIOverlay: View {
    let isLoading: Bool
    let loadingStatusText: String
    let loadingProvider: AIProvider
    let loadingModelBadge: String
    let entry: AIAnswerEntry?
    let historyIndex: Int
    let historyCount: Int
    let cardOpacity: Double
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onExplainMore: () -> Void
    let onFollowUp: (String) -> Void
    let onHistoryPrev: () -> Void
    let onHistoryNext: () -> Void
    let onCopied: () -> Void
    let onClose: () -> Void

    @State private var origin: CGPoint?
    @State private var cardWidth: CGFloat?
    @State private var customBodyHeight: CGFloat?
    @State private var isMinimized = false
    @State private var didCopy = false
    @State private var copyFeedbackID = UUID()
    @State private var isPulsing = false
    @State private var showFollowUpInput = false
    @State private var followUpText = ""
    @FocusState private var isFollowUpFocused: Bool

    @State private var measuredTextHeight: CGFloat = 22
    @State private var renderedCardSize: CGSize = CGSize(width: 240, height: 86)
    @State private var dragStartOrigin: CGPoint?
    @State private var resizeStartSize: CGSize?

    private let coordinateSpaceName = "aiOverlaySpace"
    private let edgePadding: CGFloat = 8
    private let minCardWidth: CGFloat = 195
    private let minBodyHeight: CGFloat = 26
    private let maxAutoBodyHeight: CGFloat = 148

    private var isVisible: Bool {
        isLoading || entry != nil
    }

    private var isDragging: Bool {
        dragStartOrigin != nil
    }

    private var isResizing: Bool {
        resizeStartSize != nil
    }

    private var showFooterRow: Bool {
        guard let entry = entry, !entry.isError else { return false }
        return true
    }

    private var chromeVerticalOverhead: CGFloat {
        if !showFooterRow { return 54 }
        return showFollowUpInput ? 124 : 84
    }

    private var activeTint: Color {
        if isLoading {
            return loadingProvider.accentColor
        }
        guard let entry = entry else { return .purple }
        return entry.isError ? .orange : entry.provider.accentColor
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if isLoading {
                    loadingPill(in: geo.size)
                        .background(sizeReader)
                        .scaleEffect(isDragging ? 1.03 : 1.0)
                        .opacity(min(max(cardOpacity + 0.05, 0.55), 1.0))
                        .offset(clampedOffset(in: geo.size))
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                } else if let currentEntry = entry {
                    Group {
                        if isMinimized {
                            minimizedPill(entry: currentEntry, in: geo.size)
                        } else {
                            expandedCard(entry: currentEntry, in: geo.size)
                        }
                    }
                    .background(sizeReader)
                    .scaleEffect(isDragging ? 1.015 : 1.0)
                    .opacity(isDragging || isResizing || showFollowUpInput ? max(cardOpacity, 0.94) : cardOpacity)
                    .offset(clampedOffset(in: geo.size))
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: coordinateSpaceName)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isLoading)
            .animation(.spring(response: 0.30, dampingFraction: 0.82), value: entry?.id)
            .animation(.spring(response: 0.28, dampingFraction: 0.84), value: isMinimized)
            .animation(.spring(response: 0.24, dampingFraction: 0.84), value: showFollowUpInput)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isDragging)
        }
        .allowsHitTesting(isVisible)
        .onPreferenceChange(CardSizePreferenceKey.self) { newSize in
            if newSize.width > 0 && newSize.height > 0 && newSize != renderedCardSize {
                renderedCardSize = newSize
            }
        }
        .onChange(of: entry?.id) { newID in
            if newID != nil {
                isMinimized = false
                didCopy = false
                showFollowUpInput = false
                followUpText = ""
                isFollowUpFocused = false
            }
        }
        .onChange(of: isLoading) { loading in
            if loading {
                showFollowUpInput = false
                isFollowUpFocused = false
            } else if entry != nil {
                isMinimized = false
                didCopy = false
            }
        }
    }

    // MARK: - Sizing & Position Helpers

    private func defaultCardWidth(in container: CGSize) -> CGFloat {
        min(max(container.width - 56, minCardWidth), 278)
    }

    private func effectiveWidth(in container: CGSize) -> CGFloat {
        let maxAllowed = max(minCardWidth, container.width - edgePadding * 2)
        let target = cardWidth ?? defaultCardWidth(in: container)
        return min(max(target, minCardWidth), maxAllowed)
    }

    private func effectiveBodyHeight(in container: CGSize) -> CGFloat {
        let maxAllowed = max(minBodyHeight, container.height * 0.65)
        if let custom = customBodyHeight {
            return min(max(custom, minBodyHeight), maxAllowed)
        }
        return min(max(measuredTextHeight, 20), min(maxAutoBodyHeight, maxAllowed))
    }

    private func activeCardSize(in container: CGSize) -> CGSize {
        if !isLoading && entry != nil && !isMinimized {
            return CGSize(
                width: effectiveWidth(in: container),
                height: effectiveBodyHeight(in: container) + chromeVerticalOverhead
            )
        }
        return renderedCardSize
    }

    private func clampedOrigin(in container: CGSize) -> CGPoint {
        let currentSize = activeCardSize(in: container)
        let cardW = min(currentSize.width, max(1, container.width - edgePadding * 2))
        let cardH = min(currentSize.height, max(1, container.height - edgePadding * 2))

        let maxX = max(edgePadding, container.width - cardW - edgePadding)
        let maxY = max(edgePadding, container.height - cardH - edgePadding)

        let raw: CGPoint
        if let saved = origin {
            raw = saved
        } else {
            let centeredX = (container.width - cardW) / 2
            raw = CGPoint(x: centeredX, y: 10)
        }

        return CGPoint(
            x: min(max(raw.x, edgePadding), maxX),
            y: min(max(raw.y, edgePadding), maxY)
        )
    }

    private func clampedOffset(in container: CGSize) -> CGSize {
        let pt = clampedOrigin(in: container)
        return CGSize(width: pt.x, height: pt.y)
    }

    private func dragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(coordinateSpaceName))
            .onChanged { value in
                let start: CGPoint
                if let existing = dragStartOrigin {
                    start = existing
                } else {
                    let initial = clampedOrigin(in: container)
                    dragStartOrigin = initial
                    start = initial
                }

                let currentSize = activeCardSize(in: container)
                let cardW = min(currentSize.width, max(1, container.width - edgePadding * 2))
                let cardH = min(currentSize.height, max(1, container.height - edgePadding * 2))
                let maxX = max(edgePadding, container.width - cardW - edgePadding)
                let maxY = max(edgePadding, container.height - cardH - edgePadding)

                origin = CGPoint(
                    x: min(max(start.x + value.translation.width, edgePadding), maxX),
                    y: min(max(start.y + value.translation.height, edgePadding), maxY)
                )
            }
            .onEnded { _ in
                dragStartOrigin = nil
            }
    }

    private func resizeGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(coordinateSpaceName))
            .onChanged { value in
                let start: CGSize
                if let existing = resizeStartSize {
                    start = existing
                } else {
                    let currentW = effectiveWidth(in: container)
                    let currentH = effectiveBodyHeight(in: container)
                    let initial = CGSize(width: currentW, height: currentH)
                    resizeStartSize = initial
                    if origin == nil {
                        origin = clampedOrigin(in: container)
                    }
                    Haptics.selection()
                    start = initial
                }

                let currentOrigin = clampedOrigin(in: container)
                let maxW = max(minCardWidth, container.width - currentOrigin.x - edgePadding)
                let maxH = max(minBodyHeight, container.height - currentOrigin.y - chromeVerticalOverhead - edgePadding)

                cardWidth = min(max(start.width + value.translation.width, minCardWidth), maxW)
                customBodyHeight = min(max(start.height + value.translation.height, minBodyHeight), maxH)
            }
            .onEnded { _ in
                resizeStartSize = nil
            }
    }

    private var sizeReader: some View {
        GeometryReader { proxy in
            Color.clear
                .preference(key: CardSizePreferenceKey.self, value: proxy.size)
        }
    }

    private var glassBorderGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(isResizing ? 0.55 : 0.32),
                activeTint.opacity(isResizing ? 0.72 : 0.36)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Loading Pill

    private func loadingPill(in container: CGSize) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(loadingProvider.accentColor.opacity(isPulsing ? 0.24 : 0.08))
                    .frame(width: 24, height: 24)
                    .scaleEffect(isPulsing ? 1.18 : 0.92)

                Image(systemName: loadingProvider.iconName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(loadingProvider.accentColor)
                    .scaleEffect(isPulsing ? 1.08 : 0.92)
            }
            .animation(
                isPulsing ? .easeInOut(duration: 0.85).repeatForever(autoreverses: true) : .easeOut(duration: 0.15),
                value: isPulsing
            )
            .onAppear { isPulsing = true }
            .onDisappear { isPulsing = false }

            Text(loadingStatusText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            Text(loadingModelBadge)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)

            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel("Скасувати запит")
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(glassBorderGradient, lineWidth: 1)
        )
        .shadow(color: loadingProvider.accentColor.opacity(0.18), radius: 12, x: 0, y: 5)
        .highPriorityGesture(dragGesture(in: container))
    }

    // MARK: - Minimized Pill

    private func minimizedPill(entry: AIAnswerEntry, in container: CGSize) -> some View {
        let tint = entry.isError ? Color.orange : entry.provider.accentColor

        return HStack(spacing: 7) {
            Button(action: {
                Haptics.light()
                isMinimized = false
            }) {
                HStack(spacing: 6) {
                    Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : entry.provider.iconName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tint)

                    Text(entry.text.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.96))

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel("Закрити")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(maxWidth: min(container.width - 32, 236))
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(glassBorderGradient, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(isDragging ? 0.24 : 0.16), radius: isDragging ? 16 : 10, x: 0, y: 5)
        .highPriorityGesture(dragGesture(in: container))
    }

    // MARK: - Expanded Resizable Card

    private func expandedCard(entry: AIAnswerEntry, in container: CGSize) -> some View {
        let width = effectiveWidth(in: container)
        let bodyHeight = effectiveBodyHeight(in: container)
        let tint = entry.isError ? Color.orange : entry.provider.accentColor

        return ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 0) {
                // Draggable Header
                VStack(spacing: 4) {
                    Capsule()
                        .fill(isDragging ? tint.opacity(0.8) : Color.secondary.opacity(0.38))
                        .frame(width: isDragging ? 34 : 28, height: 3.5)
                        .padding(.top, 5)
                        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isDragging)

                    HStack(spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : entry.provider.iconName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(tint)

                            Text(entry.isError ? "Помилка" : "ШІ")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary)

                            if width >= 220 {
                                Text(entry.modelBadge)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            Haptics.light()
                            isMinimized = true
                        }

                        if !entry.isError {
                            headerIconButton(
                                systemName: didCopy ? "checkmark" : "doc.on.doc",
                                tint: didCopy ? .green : .secondary,
                                label: "Копіювати"
                            ) {
                                UIPasteboard.general.string = entry.text
                                onCopied()
                                Haptics.light()
                                let feedbackID = UUID()
                                copyFeedbackID = feedbackID
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                                    didCopy = true
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                    guard copyFeedbackID == feedbackID else { return }
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        didCopy = false
                                    }
                                }
                            }
                        }

                        headerIconButton(
                            systemName: "arrow.clockwise",
                            tint: .secondary,
                            label: "Повторити"
                        ) {
                            onRetry()
                        }

                        headerIconButton(
                            systemName: "minus",
                            tint: .secondary,
                            label: "Згорнути"
                        ) {
                            Haptics.light()
                            isMinimized = true
                        }

                        headerIconButton(
                            systemName: "xmark",
                            tint: .secondary,
                            label: "Закрити"
                        ) {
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

                // Auto-fitting Scrollable Answer Body
                ScrollView(.vertical, showsIndicators: true) {
                    Text(entry.text)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .background(
                            GeometryReader { textProxy in
                                Color.clear
                                    .preference(key: TextHeightPreferenceKey.self, value: textProxy.size.height)
                            }
                        )
                        .padding(.trailing, 14)
                }
                .frame(height: bodyHeight)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .onPreferenceChange(TextHeightPreferenceKey.self) { height in
                    let rounded = ceil(height)
                    if rounded > 0 && abs(rounded - measuredTextHeight) > 1 {
                        measuredTextHeight = rounded
                    }
                }

                if showFooterRow {
                    Divider()
                        .opacity(0.35)

                    HStack(spacing: 6) {
                        if historyCount > 1 {
                            HStack(spacing: 3) {
                                Button(action: onHistoryPrev) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 10, weight: .bold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.84))
                                .disabled(historyIndex <= 0)
                                .foregroundColor(historyIndex > 0 ? .primary : .secondary.opacity(0.3))

                                Text("\(historyIndex + 1)/\(historyCount)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.secondary)

                                Button(action: onHistoryNext) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                        .frame(width: 20, height: 20)
                                }
                                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.84))
                                .disabled(historyIndex >= historyCount - 1)
                                .foregroundColor(historyIndex < historyCount - 1 ? .primary : .secondary.opacity(0.3))
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(Capsule())
                        }

                        Spacer(minLength: 4)

                        Button(action: {
                            Haptics.light()
                            showFollowUpInput.toggle()
                            if showFollowUpInput {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                    isFollowUpFocused = true
                                }
                            } else {
                                isFollowUpFocused = false
                            }
                        }) {
                            HStack(spacing: 3) {
                                Image(systemName: showFollowUpInput ? "bubble.left.fill" : "bubble.left")
                                    .font(.system(size: 10, weight: .semibold))
                                if (historyCount <= 1 && width >= 250) || entry.isDetailed || width >= 315 {
                                    Text("Уточнити")
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                }
                            }
                            .foregroundColor(showFollowUpInput ? .white : tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(showFollowUpInput ? tint : tint.opacity(0.14))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                        .accessibilityLabel("Уточнити відповідь")

                        if !entry.isError && !entry.isDetailed {
                            Button(action: {
                                Haptics.light()
                                onExplainMore()
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text("Детальніше")
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundColor(tint)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(tint.opacity(0.14))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 24)
                    .padding(.vertical, 5)

                    if showFollowUpInput {
                        HStack(spacing: 6) {
                            TextField("Уточнити (напр. перевір ще раз)...", text: $followUpText)
                                .font(.system(size: 13))
                                .submitLabel(.send)
                                .focused($isFollowUpFocused)
                                .onSubmit {
                                    submitFollowUp()
                                }

                            Button(action: submitFollowUp) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(
                                        followUpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                            ? .secondary.opacity(0.4)
                                            : tint
                                    )
                            }
                            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
                            .disabled(followUpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityLabel("Надіслати уточнення")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color(uiColor: .secondarySystemFill))
                        .clipShape(Capsule())
                        .padding(.leading, 8)
                        .padding(.trailing, 24)
                        .padding(.bottom, 7)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }

            // Bottom-Right Resize Grip
            ResizeGripView(tint: isResizing ? tint : .secondary.opacity(0.6))
                .frame(width: 28, height: 28, alignment: .bottomTrailing)
                .padding(4)
                .contentShape(Rectangle())
                .gesture(resizeGesture(in: container))
                .onTapGesture(count: 2) {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                        cardWidth = nil
                        customBodyHeight = nil
                    }
                }
                .accessibilityLabel("Змінити розмір")
        }
        .frame(width: width)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(glassBorderGradient, lineWidth: isResizing ? 1.5 : 1)
        )
        .shadow(
            color: Color.black.opacity(isDragging ? 0.24 : 0.16),
            radius: isDragging ? 20 : 14,
            x: 0,
            y: isDragging ? 10 : 6
        )
    }

    private func headerIconButton(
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

    private func submitFollowUp() {
        let trimmed = followUpText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        followUpText = ""
        showFollowUpInput = false
        isFollowUpFocused = false
        onFollowUp(trimmed)
    }
}

// MARK: - Resize Grip & Preference Keys

private struct ResizeGripView: View {
    let tint: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let inset: CGFloat = 3
            path.move(to: CGPoint(x: size.width - inset - 9, y: size.height - inset))
            path.addLine(to: CGPoint(x: size.width - inset, y: size.height - inset - 9))
            path.move(to: CGPoint(x: size.width - inset - 4.5, y: size.height - inset))
            path.addLine(to: CGPoint(x: size.width - inset, y: size.height - inset - 4.5))

            context.stroke(
                path,
                with: .color(tint),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        }
        .frame(width: 16, height: 16)
    }
}

private struct CardSizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

private struct TextHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}
