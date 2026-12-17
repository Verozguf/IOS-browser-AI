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
    let compactPillMode: Bool
    let isImmersiveMode: Bool
    let whisperOpacity: Double
    let whisperFontSize: Double
    let whisperAutoFadeSeconds: Int
    let whisperHoldToPeek: Bool
    let whisperSuppressVisual: Bool
    let isPeekingWhisper: Bool
    let isLowPowerMode: Bool
    let verifyButtonLabel: String?
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onVerify: () -> Void
    let onExplainMore: () -> Void
    let onFollowUp: (String) -> Void
    let onHistoryPrev: () -> Void
    let onHistoryNext: () -> Void
    let onCopied: () -> Void
    let onClose: () -> Void

    @State private var origin: CGPoint?
    @State private var cardWidth: CGFloat?
    @State private var customBodyHeight: CGFloat?
    @State private var manuallyMinimized = false
    @State private var expandedEntryID: UUID?
    @State private var keepExpandedOnHistoryNav = false
    @State private var didCopy = false
    @State private var copyFeedbackID = UUID()
    @State private var autoFadeToken = UUID()
    @State private var isPulsing = false
    @State private var showFollowUpInput = false
    @State private var followUpText = ""
    @FocusState private var isFollowUpFocused: Bool

    private enum DragState: Equatable {
        case inactive
        case dragging(CGSize)

        var translation: CGSize {
            switch self {
            case .inactive: return .zero
            case .dragging(let delta): return delta
            }
        }

        var isActive: Bool {
            if case .dragging = self { return true }
            return false
        }
    }

    @State private var measuredTextHeight: CGFloat = 22
    @State private var renderedCardSize: CGSize = CGSize(width: 240, height: 86)
    @GestureState private var dragState: DragState = .inactive
    @State private var resizeStartSize: CGSize?

    private let coordinateSpaceName = "aiOverlaySpace"
    private let edgePadding: CGFloat = 8
    private let minCardWidth: CGFloat = 195
    private let minBodyHeight: CGFloat = 26
    private let maxAutoBodyHeight: CGFloat = 148

    private var shouldRenderWhisperText: Bool {
        if whisperHoldToPeek || whisperSuppressVisual {
            return isPeekingWhisper
        }
        return true
    }

    private var isVisible: Bool {
        if isImmersiveMode {
            guard entry != nil else { return false }
            if isShowingWhisper {
                return shouldRenderWhisperText && !whisperHoldToPeek && !whisperSuppressVisual
            }
            return true
        }
        return isLoading || entry != nil
    }

    private var isDragging: Bool {
        dragState.isActive
    }

    private var isResizing: Bool {
        resizeStartSize != nil
    }

    private var uiAnim: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.17)
            : .spring(response: 0.28, dampingFraction: 0.84)
    }

    private var dragScaleAnim: Animation {
        isLowPowerMode
            ? .easeOut(duration: 0.12)
            : .spring(response: 0.20, dampingFraction: 0.80)
    }

    private var isStreaming: Bool {
        isLoading && entry != nil
    }

    private var showFooterRow: Bool {
        guard let entry = entry, !entry.isError, !isStreaming else { return false }
        return true
    }

    private var chromeVerticalOverhead: CGFloat {
        if !showFooterRow { return 54 }
        return showFollowUpInput ? 124 : 84
    }

    private var activeTint: Color {
        if isLoading && entry == nil {
            return loadingProvider.accentColor
        }
        guard let entry = entry else { return .purple }
        if entry.isError { return .orange }
        if entry.isConsensus {
            return entry.consensusAgreed == true ? .green : .indigo
        }
        return entry.provider.accentColor
    }

    /// Ultra-discreet footnote style in Immersive Fullscreen mode:
    /// no loading banner, no dark card, no colors or shadows — only readable up close.
    private var isShowingWhisper: Bool {
        guard isImmersiveMode, let currentEntry = entry else { return false }
        return expandedEntryID != currentEntry.id
    }

    /// Deterministic minimized state: eliminates SwiftUI onChange timing races so
    /// compact mini-pill ("droplet") mode always renders as a tiny pill on Frame 1.
    private var isShowingPill: Bool {
        guard !isShowingWhisper, let currentEntry = entry else { return false }
        if manuallyMinimized { return true }
        guard compactPillMode else { return false }
        if currentEntry.isError || currentEntry.isDetailed { return false }
        if currentEntry.isConsensus && currentEntry.consensusAgreed == false { return false }
        return expandedEntryID != currentEntry.id
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if isLoading && entry == nil && !isImmersiveMode {
                    loadingPill(in: geo.size)
                        .background(sizeReader)
                        .scaleEffect(isDragging ? 1.025 : 1.0)
                        .animation(dragScaleAnim, value: isDragging)
                        .opacity(min(max(cardOpacity + 0.05, 0.55), 1.0))
                        .offset(liveClampedOffset(in: geo.size))
                        .transition(.scale(scale: 0.90).combined(with: .opacity))
                } else if let currentEntry = entry {
                    Group {
                        if isShowingWhisper {
                            whisperAnswerView(entry: currentEntry, in: geo.size)
                        } else if isShowingPill {
                            minimizedPill(entry: currentEntry, in: geo.size)
                        } else {
                            expandedCard(entry: currentEntry, in: geo.size)
                        }
                    }
                    .background(sizeReader)
                    .scaleEffect(isDragging ? (isShowingWhisper ? 1.0 : 1.012) : 1.0)
                    .animation(dragScaleAnim, value: isDragging)
                    .opacity(
                        isShowingWhisper
                            ? (shouldRenderWhisperText ? 1.0 : 0.0)
                            : (isDragging || isResizing || showFollowUpInput ? max(cardOpacity, 0.94) : cardOpacity)
                    )
                    .animation(.easeOut(duration: isPeekingWhisper ? 0.06 : 0.04), value: shouldRenderWhisperText)
                    .offset(liveClampedOffset(in: geo.size))
                    .transition(isShowingWhisper ? .opacity : .scale(scale: 0.93).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: coordinateSpaceName)
            .animation(uiAnim, value: isLoading)
            .animation(uiAnim, value: entry?.id)
            .animation(uiAnim, value: isShowingPill)
            .animation(.easeInOut(duration: 0.16), value: isShowingWhisper)
            .animation(uiAnim, value: showFollowUpInput)
        }
        .allowsHitTesting(isVisible)
        .onPreferenceChange(CardSizePreferenceKey.self) { newSize in
            guard !isDragging && !isResizing else { return }
            if newSize.width > 0 && newSize.height > 0 && newSize != renderedCardSize {
                renderedCardSize = newSize
            }
        }
        .onChange(of: entry?.id) { newID in
            didCopy = false
            showFollowUpInput = false
            followUpText = ""
            isFollowUpFocused = false
            manuallyMinimized = false
            autoFadeToken = UUID()
            if let id = newID {
                if keepExpandedOnHistoryNav {
                    expandedEntryID = id
                    keepExpandedOnHistoryNav = false
                }
                scheduleWhisperAutoFadeIfNeeded()
            } else {
                expandedEntryID = nil
                keepExpandedOnHistoryNav = false
            }
        }
        .onChange(of: isLoading) { loading in
            if loading {
                manuallyMinimized = false
                expandedEntryID = nil
                keepExpandedOnHistoryNav = false
                showFollowUpInput = false
                isFollowUpFocused = false
                autoFadeToken = UUID()
                if customBodyHeight == nil {
                    measuredTextHeight = 22
                }
            } else {
                didCopy = false
                scheduleWhisperAutoFadeIfNeeded()
            }
        }
        .onChange(of: compactPillMode) { _ in
            manuallyMinimized = false
            expandedEntryID = nil
            keepExpandedOnHistoryNav = false
        }
        .onChange(of: isImmersiveMode) { _ in
            origin = nil
            manuallyMinimized = false
            expandedEntryID = nil
            keepExpandedOnHistoryNav = false
            scheduleWhisperAutoFadeIfNeeded()
        }
        .onChange(of: whisperAutoFadeSeconds) { _ in
            scheduleWhisperAutoFadeIfNeeded()
        }
        .onChange(of: whisperHoldToPeek) { _ in
            scheduleWhisperAutoFadeIfNeeded()
        }
    }

    private func scheduleWhisperAutoFadeIfNeeded() {
        autoFadeToken = UUID()
        guard isShowingWhisper,
              !isStreaming,
              !whisperHoldToPeek,
              !whisperSuppressVisual,
              whisperAutoFadeSeconds > 0,
              let targetID = entry?.id else {
            return
        }
        let token = autoFadeToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(whisperAutoFadeSeconds)) {
            guard autoFadeToken == token,
                  entry?.id == targetID,
                  isShowingWhisper,
                  !isStreaming,
                  !isDragging,
                  !isResizing else {
                return
            }
            onClose()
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
        if entry != nil && isShowingWhisper {
            let maxWhisperW = min(max(120, container.width - 28), 300)
            let maxWhisperH = min(max(80, container.height * 0.45), 240)
            return CGSize(
                width: min(renderedCardSize.width, maxWhisperW),
                height: min(renderedCardSize.height, maxWhisperH)
            )
        }
        if entry != nil && !isShowingPill {
            return CGSize(
                width: effectiveWidth(in: container),
                height: effectiveBodyHeight(in: container) + chromeVerticalOverhead
            )
        }
        if entry != nil && isShowingPill {
            let maxPillW = min(max(80, container.width - 40), compactPillMode ? 148 : 236)
            return CGSize(
                width: min(renderedCardSize.width, maxPillW),
                height: min(renderedCardSize.height, compactPillMode ? 32 : 42)
            )
        }
        return renderedCardSize
    }

    private func clampedPoint(_ raw: CGPoint, in container: CGSize) -> CGPoint {
        let currentSize = activeCardSize(in: container)
        let cardW = min(currentSize.width, max(1, container.width - edgePadding * 2))
        let cardH = min(currentSize.height, max(1, container.height - edgePadding * 2))

        let maxX = max(edgePadding, container.width - cardW - edgePadding)
        let maxY = max(edgePadding, container.height - cardH - edgePadding)

        return CGPoint(
            x: min(max(raw.x, edgePadding), maxX),
            y: min(max(raw.y, edgePadding), maxY)
        )
    }

    private func clampedOrigin(in container: CGSize) -> CGPoint {
        let currentSize = activeCardSize(in: container)
        let cardW = min(currentSize.width, max(1, container.width - edgePadding * 2))
        let cardH = min(currentSize.height, max(1, container.height - edgePadding * 2))
        if isShowingWhisper {
            let bottomOffset: CGFloat = (whisperHoldToPeek || whisperSuppressVisual) ? 86 : 36
            let defaultWhisper = CGPoint(
                x: 12,
                y: max(edgePadding, container.height - cardH - bottomOffset)
            )
            return clampedPoint(origin ?? defaultWhisper, in: container)
        }
        let defaultX = (compactPillMode && isShowingPill)
            ? max(edgePadding, container.width - cardW - edgePadding)
            : (container.width - cardW) / 2
        let raw = origin ?? CGPoint(x: defaultX, y: 10)
        return clampedPoint(raw, in: container)
    }

    private func liveClampedOffset(in container: CGSize) -> CGSize {
        let base = clampedOrigin(in: container)
        let delta = dragState.translation
        if delta == .zero {
            return CGSize(width: base.x, height: base.y)
        }
        let shifted = clampedPoint(
            CGPoint(x: base.x + delta.width, y: base.y + delta.height),
            in: container
        )
        return CGSize(width: shifted.x, height: shifted.y)
    }

    private func dragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(coordinateSpaceName))
            .updating($dragState) { value, state, _ in
                state = .dragging(value.translation)
            }
            .onEnded { value in
                let base = clampedOrigin(in: container)
                origin = clampedPoint(
                    CGPoint(x: base.x + value.translation.width, y: base.y + value.translation.height),
                    in: container
                )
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
                Color.white.opacity(isResizing ? 0.65 : 0.42),
                activeTint.opacity(isResizing ? 0.55 : 0.28),
                activeTint.opacity(isResizing ? 0.78 : 0.46)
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
                isPulsing
                    ? .easeInOut(duration: isLowPowerMode ? 1.15 : 0.85).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.15),
                value: isPulsing
            )
            .onAppear { isPulsing = true }
            .onDisappear { isPulsing = false }

            Text(loadingStatusText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .id(loadingStatusText)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.16), value: loadingStatusText)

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
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .ultraThin))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(glassBorderGradient, lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: loadingProvider.accentColor.opacity(isLowPowerMode ? 0.14 : 0.22),
            radius: isLowPowerMode ? 5 : 12,
            x: 0,
            y: isLowPowerMode ? 2 : 5
        )
        .highPriorityGesture(dragGesture(in: container))
    }

    // MARK: - Minimized Pill

    private func entryTint(for entry: AIAnswerEntry) -> Color {
        if entry.isError { return .orange }
        if entry.isConsensus {
            return entry.consensusAgreed == true ? .green : .indigo
        }
        return entry.provider.accentColor
    }

    private func entryIconName(for entry: AIAnswerEntry) -> String {
        if entry.isError { return "exclamationmark.triangle.fill" }
        if entry.isConsensus {
            return entry.consensusAgreed == true ? "checkmark.seal.fill" : "square.split.2x1.fill"
        }
        return entry.provider.iconName
    }

    private func pillPreviewText(for entry: AIAnswerEntry) -> String {
        if entry.isConsensus {
            let lines = entry.text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if let firstAnswer = lines.first(where: {
                !$0.hasPrefix("✅") && !$0.hasPrefix("⚖️") && !$0.hasPrefix("▸")
            }) {
                return firstAnswer
            }
        }
        return entry.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func whisperDisplayText(for entry: AIAnswerEntry) -> String {
        let lines = entry.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if entry.isConsensus {
            let filtered = lines.filter { !$0.hasPrefix("✅") && !$0.hasPrefix("⚖️") && !$0.hasPrefix("▸") }
            if !filtered.isEmpty {
                return filtered.joined(separator: "\n")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Ultra-Discreet Whisper Answer (Immersive / In-Class)

    private func whisperAnswerView(entry: AIAnswerEntry, in container: CGSize) -> some View {
        let text = whisperDisplayText(for: entry)
        let maxW = min(max(120, container.width - 28), 300)
        let textAlpha = entry.isError ? max(0.10, whisperOpacity * 0.8) : whisperOpacity
        let bgAlpha = min(0.06, whisperOpacity * 0.12)

        return Text(text)
            .font(.system(size: CGFloat(whisperFontSize), weight: .light))
            .foregroundColor(Color.primary.opacity(textAlpha))
            .lineLimit(12)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(uiColor: .systemBackground).opacity(bgAlpha))
            )
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.35) {
                Haptics.selection()
                autoFadeToken = UUID()
                manuallyMinimized = false
                expandedEntryID = entry.id
            }
            .onTapGesture {
                autoFadeToken = UUID()
                if isStreaming {
                    onCancel()
                } else {
                    onClose()
                }
            }
            .highPriorityGesture(dragGesture(in: container))
            .frame(maxWidth: maxW, alignment: .leading)
            .accessibilityLabel("Тиха відповідь (тап — сховати, утримання — розгорнути)")
    }

    private func minimizedPill(entry: AIAnswerEntry, in container: CGSize) -> some View {
        let tint = entryTint(for: entry)
        let preview = pillPreviewText(for: entry)

        return HStack(spacing: compactPillMode ? 5 : 7) {
            Button(action: {
                Haptics.light()
                manuallyMinimized = false
                expandedEntryID = entry.id
            }) {
                HStack(spacing: 4) {
                    Image(systemName: entryIconName(for: entry))
                        .font(.system(size: compactPillMode ? 10.5 : 12, weight: .semibold))
                        .foregroundColor(tint)

                    Text(preview)
                        .font(.system(size: compactPillMode ? 12 : 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if isStreaming {
                        StreamingPulseDot(tint: tint, size: 5, isLowPowerMode: isLowPowerMode)
                    } else if !compactPillMode {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.96))

            Button(action: isStreaming ? onCancel : onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: compactPillMode ? 13.5 : 16))
                    .foregroundColor(.secondary.opacity(0.75))
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel(isStreaming ? "Зупинити" : "Закрити")
        }
        .padding(.horizontal, compactPillMode ? 8 : 11)
        .padding(.vertical, compactPillMode ? 5 : 7)
        .frame(maxWidth: min(container.width - 40, compactPillMode ? 148 : 236))
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .ultraThin))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(glassBorderGradient, lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.12 : (isDragging ? 0.22 : 0.15)),
            radius: isLowPowerMode ? 5 : (isDragging ? 14 : 9),
            x: 0,
            y: isLowPowerMode ? 2 : 4
        )
        .highPriorityGesture(dragGesture(in: container))
    }

    // MARK: - Expanded Resizable Card

    private func expandedCard(entry: AIAnswerEntry, in container: CGSize) -> some View {
        let width = effectiveWidth(in: container)
        let bodyHeight = effectiveBodyHeight(in: container)
        let tint = entryTint(for: entry)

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
                            Image(systemName: entryIconName(for: entry))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(tint)

                            Text(entry.isError ? "Помилка" : (entry.isConsensus ? "2× ШІ" : "ШІ"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary)

                            if width >= 220 {
                                Text(entry.modelBadge)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(entry.isConsensus ? tint : .secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(entry.isConsensus ? tint.opacity(0.14) : Color(uiColor: .secondarySystemFill))
                                    .clipShape(Capsule())
                                    .lineLimit(1)
                            }

                            if isStreaming {
                                StreamingPulseDot(tint: tint, size: 6, isLowPowerMode: isLowPowerMode)
                            }

                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            Haptics.light()
                            manuallyMinimized = true
                            expandedEntryID = nil
                        }

                        if !entry.isError && !isStreaming {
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

                        if !isStreaming {
                            headerIconButton(
                                systemName: "arrow.clockwise",
                                tint: .secondary,
                                label: "Повторити"
                            ) {
                                onRetry()
                            }
                        }

                        headerIconButton(
                            systemName: "minus",
                            tint: .secondary,
                            label: "Згорнути"
                        ) {
                            Haptics.light()
                            manuallyMinimized = true
                            expandedEntryID = nil
                        }

                        headerIconButton(
                            systemName: "xmark",
                            tint: .secondary,
                            label: isStreaming ? "Зупинити" : "Закрити"
                        ) {
                            if isStreaming {
                                onCancel()
                            } else {
                                onClose()
                            }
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

                    HStack(spacing: 5) {
                        if historyCount > 1 {
                            HStack(spacing: 3) {
                                Button(action: {
                                    keepExpandedOnHistoryNav = true
                                    onHistoryPrev()
                                }) {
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

                                Button(action: {
                                    keepExpandedOnHistoryNav = true
                                    onHistoryNext()
                                }) {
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

                        if let verifyLabel = verifyButtonLabel, !entry.isError {
                            Button(action: {
                                Haptics.light()
                                onVerify()
                            }) {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                    if width >= 248 {
                                        Text(verifyLabel)
                                            .font(.system(size: 11, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                }
                                .foregroundColor(.purple)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.purple.opacity(0.14))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                            .accessibilityLabel("Перевірити через \(verifyLabel)")
                        }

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
                            let showFollowUpLabel = verifyButtonLabel == nil
                                ? ((historyCount <= 1 && width >= 250) || entry.isDetailed || width >= 315)
                                : (entry.isDetailed && historyCount <= 1 && width >= 270) || width >= 355
                            HStack(spacing: 3) {
                                Image(systemName: showFollowUpInput ? "bubble.left.fill" : "bubble.left")
                                    .font(.system(size: 10, weight: .semibold))
                                if showFollowUpLabel {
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
                            let showExplainLabel = (verifyButtonLabel == nil && width >= 225)
                                || (historyCount <= 1 && width >= 274)
                                || width >= 335
                            Button(action: {
                                Haptics.light()
                                onExplainMore()
                            }) {
                                HStack(spacing: 3.5) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                    if showExplainLabel {
                                        Text("Детальніше")
                                            .font(.system(size: 11, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                }
                                .foregroundColor(tint)
                                .padding(.horizontal, showExplainLabel ? 8 : 7)
                                .padding(.vertical, 4)
                                .background(tint.opacity(0.14))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                            .accessibilityLabel("Пояснити детальніше")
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
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .ultraThin))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(glassBorderGradient, lineWidth: isResizing ? 1.5 : 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.14 : (isDragging ? 0.24 : 0.16)),
            radius: isLowPowerMode ? 6 : (isDragging ? 18 : 13),
            x: 0,
            y: isLowPowerMode ? 3 : (isDragging ? 9 : 6)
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

private struct StreamingPulseDot: View {
    let tint: Color
    let size: CGFloat
    let isLowPowerMode: Bool

    @State private var isPulsing = false

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: size, height: size)
            .opacity(isPulsing ? 1.0 : 0.25)
            .animation(
                .easeInOut(duration: isLowPowerMode ? 0.9 : 0.65).repeatForever(autoreverses: true),
                value: isPulsing
            )
            .onAppear { isPulsing = true }
            .onDisappear { isPulsing = false }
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
