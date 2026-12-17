import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = WebViewModel()
    @StateObject private var aiSettings = AISettingsStore()
    @StateObject private var powerMonitor = PowerModeMonitor()

    @Environment(\.scenePhase) private var scenePhase

    private enum ActiveSheet: Identifiable {
        case settings
        case photoLibrary

        var id: Int {
            switch self {
            case .settings: return 1
            case .photoLibrary: return 2
            }
        }
    }

    @State private var activeSheet: ActiveSheet?
    @State private var showCameraPicker = false
    @State private var isTopBarCollapsed = false
    @State private var isImmersiveMode = false
    @State private var immersiveEnteredByStealth = false
    @State private var lastImmersiveToggleAt: TimeInterval = 0
    @State private var isTabStripExpanded = false
    @State private var isEditingURL = false
    @State private var urlInput = ""
    @State private var isCroppingRegion = false
    @State private var showQuickAsk = false
    @State private var quickAskText = ""
    @State private var showFindInPage = false
    @State private var findQuery = ""
    @State private var showNotes = false
    private struct ModeToast: Equatable {
        let icon: String
        let text: String
        let useAccentTint: Bool
    }

    @State private var isStealthActive = false
    @State private var lastStealthToggleAt: TimeInterval = 0
    @State private var isPeekingWhisper = false
    @State private var lastHapticHandledEntryID: UUID?
    @State private var lastAutoSolvedFingerprint: String?
    @State private var pendingAutoSolveFingerprint: String?
    @State private var autoSolveWorkItem: DispatchWorkItem?
    @State private var modeToast: ModeToast?
    @State private var modeToastToken = UUID()

    private var isInClassMode: Bool {
        aiSettings.workMode == .inClass
    }

    private var isDiscreetExperience: Bool {
        isInClassMode || isImmersiveMode
    }

    var body: some View {
        let lowPower = powerMonitor.isLowPowerMode
        let isPrivacyShieldActive = isStealthActive || scenePhase != .active
        let discreetMode = isDiscreetExperience
        let verifyTarget = aiSettings.verificationTarget(for: viewModel.currentEntry)
        let whisperSuppressVisual: Bool = {
            guard discreetMode,
                  aiSettings.whisperHapticCodeEnabled,
                  aiSettings.whisperHapticOnlyMode,
                  let current = viewModel.currentEntry,
                  !current.isError else {
                return false
            }
            return Haptics.detectOptionNumber(from: current.text) != nil
        }()

        VStack(spacing: 0) {
            if !isTopBarCollapsed && !isImmersiveMode {
                TopBrowserBar(
                    viewModel: viewModel,
                    bookmarks: aiSettings.bookmarks,
                    isLowPowerMode: lowPower,
                    isStealthActive: isPrivacyShieldActive || isInClassMode,
                    desktopModeEnabled: aiSettings.desktopModeEnabled,
                    isEditingURL: $isEditingURL,
                    isTabStripExpanded: $isTabStripExpanded,
                    urlInput: $urlInput,
                    onToggleDesktopMode: {
                        Haptics.selection()
                        aiSettings.desktopModeEnabled.toggle()
                    },
                    onOpenFindInPage: {
                        openFindInPage()
                    },
                    onEnterImmersive: {
                        enterImmersiveMode(showHint: true)
                    },
                    onCollapse: {
                        withAnimation(powerMonitor.uiSpring) {
                            isEditingURL = false
                            isTopBarCollapsed = true
                        }
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            PageProgressBar(
                progressModel: viewModel.progressModel,
                accentColor: (isPrivacyShieldActive || isInClassMode) ? .accentColor : aiSettings.selectedProvider.accentColor,
                isLowPowerMode: lowPower
            )

            ZStack(alignment: .topLeading) {
                // Keep all open tabs mounted so switching tabs never unloads or backgrounds the test WKWebView
                ZStack {
                    ForEach(viewModel.tabs) { tab in
                        let isActive = tab.id == viewModel.activeTabID
                        BypassWebView(
                            viewModel: viewModel,
                            tabID: tab.id,
                            initialURL: tab.initialURL,
                            pageZoomPercent: aiSettings.pageZoomPercent,
                            bypassMode: aiSettings.bypassMode,
                            unlockCopySelection: aiSettings.unlockCopySelection,
                            adBlockEnabled: aiSettings.adBlockEnabled,
                            desktopModeEnabled: aiSettings.desktopModeEnabled
                        )
                        .opacity(isActive ? 1 : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : 0)
                    }
                }
                .ignoresSafeArea(.container, edges: isImmersiveMode ? .bottom : [])
                .animation(.easeOut(duration: lowPower ? 0.10 : 0.15), value: viewModel.activeTabID)

                FloatingAIOverlay(
                    isLoading: viewModel.isLoadingAI,
                    loadingStatusText: viewModel.loadingStatusText,
                    loadingProvider: viewModel.loadingProvider,
                    loadingModelBadge: viewModel.loadingModelBadge,
                    entry: viewModel.currentEntry,
                    historyIndex: viewModel.currentHistoryIndex,
                    historyCount: viewModel.answerHistory.count,
                    cardOpacity: aiSettings.cardOpacity,
                    compactPillMode: aiSettings.compactPillMode,
                    isImmersiveMode: discreetMode,
                    whisperOpacity: aiSettings.whisperOpacity,
                    whisperFontSize: aiSettings.whisperFontSize,
                    whisperAutoFadeSeconds: aiSettings.whisperAutoFadeSeconds,
                    whisperHoldToPeek: aiSettings.whisperHoldToPeek,
                    whisperSuppressVisual: whisperSuppressVisual,
                    isPeekingWhisper: isPeekingWhisper,
                    isLowPowerMode: lowPower,
                    verifyButtonLabel: verifyTarget?.label,
                    onCancel: {
                        Haptics.light()
                        viewModel.cancelAIRequest()
                    },
                    onRetry: { triggerAIAnalysis() },
                    onVerify: {
                        if let configs = verifyTarget?.configs {
                            triggerVerify(configs: configs)
                        }
                    },
                    onExplainMore: { triggerExplainMore() },
                    onFollowUp: { question in triggerFollowUp(question) },
                    onHistoryPrev: { viewModel.navigateHistory(delta: -1) },
                    onHistoryNext: { viewModel.navigateHistory(delta: 1) },
                    onCopied: { viewModel.ignoreCurrentClipboard() },
                    onClose: {
                        Haptics.light()
                        viewModel.dismissAnswer()
                    }
                )
                .opacity((isPrivacyShieldActive || isCroppingRegion) ? 0 : 1)
                .allowsHitTesting(!isPrivacyShieldActive && !isCroppingRegion)

                if showNotes {
                    FloatingNotesOverlay(
                        notes: $aiSettings.cheatSheetNotes,
                        cardOpacity: aiSettings.cardOpacity,
                        isLowPowerMode: lowPower,
                        latestAIAnswer: (!viewModel.isLoadingAI && viewModel.currentEntry?.isError == false) ? viewModel.currentEntry?.text : nil,
                        onCopied: { viewModel.ignoreCurrentClipboard() },
                        onClose: {
                            withAnimation(powerMonitor.uiSpring) {
                                showNotes = false
                            }
                        }
                    )
                    .opacity((isPrivacyShieldActive || isCroppingRegion) ? 0 : 1)
                    .allowsHitTesting(!isPrivacyShieldActive && !isCroppingRegion)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
                }

                if isCroppingRegion && !isPrivacyShieldActive {
                    CropSelectionOverlay(
                        provider: aiSettings.selectedProvider,
                        isLowPowerMode: lowPower,
                        onConfirm: { rect in
                            withAnimation(.easeOut(duration: 0.16)) {
                                isCroppingRegion = false
                            }
                            viewModel.analyzeCroppedRegion(
                                rect: rect,
                                configs: aiSettings.requestQueue(detailed: false)
                            )
                        },
                        onCancel: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                isCroppingRegion = false
                            }
                        }
                    )
                    .transition(.opacity)
                }

                if showFindInPage {
                    FindInPageBar(
                        query: $findQuery,
                        matchCount: viewModel.findMatchCount,
                        isLowPowerMode: lowPower,
                        onQueryChange: { newValue in
                            viewModel.findInPage(query: newValue, backwards: false, jumpToMatch: false)
                        },
                        onFindPrev: {
                            Haptics.light()
                            viewModel.findInPage(query: findQuery, backwards: true, jumpToMatch: true)
                        },
                        onFindNext: {
                            Haptics.light()
                            viewModel.findInPage(query: findQuery, backwards: false, jumpToMatch: true)
                        },
                        onClose: {
                            closeFindInPage()
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if showQuickAsk && !isPrivacyShieldActive {
                    QuickAskBar(
                        provider: aiSettings.selectedProvider,
                        modelBadge: aiSettings.activeRequestConfig.badgeText,
                        isLowPowerMode: lowPower,
                        memoryCount: aiSettings.chatMemoryEnabled ? viewModel.chatMemoryTurns.count : 0,
                        question: $quickAskText,
                        onClearMemory: {
                            viewModel.clearChatMemory()
                        },
                        onSubmit: {
                            submitQuickAsk()
                        },
                        onClose: {
                            withAnimation(powerMonitor.snappySpring) {
                                showQuickAsk = false
                            }
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if !isPrivacyShieldActive && !discreetMode && !isCroppingRegion, let suggestion = viewModel.clipboardSuggestion {
                    ClipboardSuggestionBanner(
                        suggestion: suggestion,
                        accentColor: aiSettings.selectedProvider.accentColor,
                        isLowPowerMode: lowPower,
                        onApply: {
                            Haptics.medium()
                            viewModel.applyClipboardSuggestion()
                        },
                        onDismiss: {
                            Haptics.light()
                            withAnimation(powerMonitor.snappySpring) {
                                viewModel.dismissClipboardSuggestion()
                            }
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let toast = modeToast, !isPrivacyShieldActive {
                    Group {
                        if discreetMode {
                            Text(toast.text)
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundColor(Color.primary.opacity(0.42))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(Color(uiColor: .systemBackground).opacity(0.65))
                                )
                        } else {
                            let toastTint: Color = toast.useAccentTint ? aiSettings.selectedProvider.accentColor : .orange
                            HStack(spacing: 6) {
                                Image(systemName: toast.icon)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(toastTint)
                                Text(toast.text)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AdaptiveGlassBackground(isLowPowerMode: lowPower, style: .regular))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(toastTint.opacity(0.35), lineWidth: 1)
                            )
                            .compositingGroup()
                            .shadow(
                                color: Color.black.opacity(lowPower ? 0.12 : 0.18),
                                radius: lowPower ? 4 : 10,
                                x: 0,
                                y: lowPower ? 2 : 4
                            )
                        }
                    }
                    .padding(.bottom, isImmersiveMode ? 30 : 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                    .transition(discreetMode ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }

                if discreetMode && !isPrivacyShieldActive && (aiSettings.whisperHoldToPeek || whisperSuppressVisual) && viewModel.currentEntry != nil {
                    ZStack(alignment: .bottomLeading) {
                        HoldToPeekTouchPad { peeking in
                            if isPeekingWhisper != peeking {
                                isPeekingWhisper = peeking
                            }
                        }
                        .frame(width: 132, height: 96)

                        // Tiny 3.5pt faint dot shows an answer is ready to peek (invisible from behind)
                        Circle()
                            .fill(Color.primary.opacity(isPeekingWhisper ? 0.34 : 0.16))
                            .frame(width: 3.5, height: 3.5)
                            .padding(.leading, 14)
                            .padding(.bottom, isImmersiveMode ? 18 : 10)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }

                if isImmersiveMode {
                    ImmersiveEdgeHandle(
                        isStealthActive: isPrivacyShieldActive,
                        isLoadingAI: viewModel.isLoadingAI,
                        isLowPowerMode: lowPower,
                        onSilentAI: {
                            guard !viewModel.isLoadingAI else { return }
                            triggerAIAnalysis()
                        },
                        onShowMenus: {
                            exitImmersiveMode()
                        },
                        onStepProvider: { delta in
                            guard !viewModel.isLoadingAI else { return }
                            stepSelectedProvider(by: delta)
                        },
                        onStealthSilentAI: {
                            triggerAIOnCleanPage()
                        },
                        onExitStealth: {
                            exitStealthMode()
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
                }
            }
            .animation(powerMonitor.uiSpring, value: viewModel.clipboardSuggestion)
            .animation(powerMonitor.snappySpring, value: showQuickAsk)
            .animation(powerMonitor.snappySpring, value: showFindInPage)
            .animation(powerMonitor.uiSpring, value: showNotes)
            .animation(powerMonitor.snappySpring, value: modeToast)
            .animation(.easeInOut(duration: 0.18), value: isCroppingRegion)
            .animation(.easeInOut(duration: 0.16), value: isStealthActive)
            .fullScreenCover(isPresented: $showCameraPicker) {
                CameraImagePicker { image in
                    triggerExternalPhotoAnalysis(image)
                }
                .ignoresSafeArea()
            }

            if !isImmersiveMode {
                BottomActionBar(
                    viewModel: viewModel,
                    aiSettings: aiSettings,
                    isTopBarCollapsed: isTopBarCollapsed,
                    isInClassMode: isInClassMode,
                    isStealthActive: isPrivacyShieldActive,
                    isNotesVisible: showNotes,
                    isLowPowerMode: lowPower,
                    onExpandTopBar: {
                        withAnimation(powerMonitor.uiSpring) {
                            isTopBarCollapsed = false
                        }
                    },
                    onToggleImmersive: {
                        toggleImmersiveMode(debounce: 0.25, showHint: true)
                    },
                    onToggleExamMode: {
                        if aiSettings.isExamPresetActive {
                            aiSettings.restoreNormalPreset()
                            Haptics.selection()
                            showModeToast(icon: "checkmark.circle", message: "Звичайний режим", useAccentTint: true)
                        } else {
                            aiSettings.applyExamPreset()
                            Haptics.success()
                            showModeToast(icon: "shield.lefthalf.filled", message: "Режим «На уроці» + іспит", useAccentTint: true)
                        }
                    },
                    onStepProvider: { delta in
                        guard !viewModel.isLoadingAI else { return }
                        stepSelectedProvider(by: delta)
                    },
                    onAnalyze: { triggerAIAnalysis() },
                    onConsensus: { triggerConsensus() },
                    onShowModeToast: { icon, message, useAccentTint in
                        showModeToast(icon: icon, message: message, useAccentTint: useAccentTint)
                    },
                    onStartCrop: {
                        Haptics.light()
                        isEditingURL = false
                        showQuickAsk = false
                        closeFindInPage()
                        viewModel.dismissAnswer()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isCroppingRegion = true
                        }
                    },
                    onOpenQuickAsk: {
                        Haptics.light()
                        isEditingURL = false
                        isCroppingRegion = false
                        closeFindInPage()
                        withAnimation(powerMonitor.snappySpring) {
                            showQuickAsk = true
                        }
                    },
                    onOpenCamera: {
                        Haptics.light()
                        isEditingURL = false
                        isCroppingRegion = false
                        showCameraPicker = true
                    },
                    onOpenPhotoLibrary: {
                        Haptics.light()
                        isEditingURL = false
                        isCroppingRegion = false
                        activeSheet = .photoLibrary
                    },
                    onToggleNotes: {
                        Haptics.light()
                        withAnimation(powerMonitor.uiSpring) {
                            showNotes.toggle()
                        }
                    },
                    onOpenFindInPage: {
                        openFindInPage()
                    },
                    onShowLastAnswer: {
                        if !viewModel.answerHistory.isEmpty {
                            Haptics.light()
                            viewModel.showAnswerHistory()
                        }
                    },
                    onEnterStealth: {
                        enterStealthMode()
                    },
                    onExitStealth: {
                        exitStealthMode()
                    },
                    onToggleStealth: {
                        toggleStealthMode(debounce: 0.25)
                    },
                    onOpenSettings: {
                        Haptics.light()
                        activeSheet = .settings
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(powerMonitor.uiSpring, value: isImmersiveMode)
        .animation(powerMonitor.uiSpring, value: isTopBarCollapsed)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .background(
            MultiFingerTapWindowInstaller(
                isTwoFingerEnabled: aiSettings.immersiveTwoFingerTapEnabled,
                isThreeFingerEnabled: aiSettings.stealthThreeFingerTapEnabled,
                onTwoFingerTap: {
                    guard activeSheet == nil,
                          !showCameraPicker,
                          !isEditingURL,
                          !showQuickAsk,
                          !showFindInPage,
                          !isCroppingRegion,
                          !(isStealthActive && immersiveEnteredByStealth) else {
                        return
                    }
                    toggleImmersiveMode(debounce: 0.35, showHint: false)
                },
                onThreeFingerTap: {
                    toggleStealthMode(debounce: 0.35)
                }
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        )
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsSheetView(
                    aiSettings: aiSettings,
                    chatMemoryCount: viewModel.chatMemoryTurns.count,
                    onClearChatMemory: {
                        viewModel.clearChatMemory()
                    },
                    onClearCache: { completion in
                        viewModel.clearWebsiteData(completion: completion)
                    }
                )
            case .photoLibrary:
                PhotoLibraryPicker { image in
                    triggerExternalPhotoAnalysis(image)
                }
            }
        }
        .onAppear {
            aiSettings.applyIdleTimerSetting()
            viewModel.suppressCompletionHaptic = isDiscreetExperience
            if isDiscreetExperience {
                captureAutoSolveBaseline()
                scheduleNextAutoSolvePollIfNeeded()
            } else {
                viewModel.checkClipboardIfNeeded()
            }
        }
        .onChange(of: aiSettings.workMode) { mode in
            viewModel.suppressCompletionHaptic = (mode == .inClass || isImmersiveMode)
            if mode == .inClass {
                isCroppingRegion = false
                showQuickAsk = false
                viewModel.dismissClipboardSuggestion()
                captureAutoSolveBaseline()
                scheduleNextAutoSolvePollIfNeeded()
            } else {
                if !isImmersiveMode {
                    isPeekingWhisper = false
                    lastAutoSolvedFingerprint = nil
                    pendingAutoSolveFingerprint = nil
                    stopAutoSolvePolling()
                    Haptics.cancelAnswerCode()
                    WhisperAudioSpeaker.shared.stop()
                }
            }
        }
        .onChange(of: viewModel.activeTabID) { _ in
            isEditingURL = false
            isCroppingRegion = false
            if showFindInPage {
                viewModel.clearFindInPage()
                if !findQuery.isEmpty {
                    viewModel.findInPage(query: findQuery, backwards: false, jumpToMatch: false)
                }
            }
        }
        .onChange(of: viewModel.tabs.count) { count in
            if count > 1 && !isTabStripExpanded {
                withAnimation(powerMonitor.uiSpring) {
                    isTabStripExpanded = true
                }
            } else if count <= 1 && isTabStripExpanded {
                withAnimation(powerMonitor.uiSpring) {
                    isTabStripExpanded = false
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                aiSettings.applyIdleTimerSetting()
                WhisperAudioSpeaker.shared.refreshAudioRoute()
                if !isStealthActive && !isDiscreetExperience {
                    viewModel.checkClipboardIfNeeded()
                }
                scheduleNextAutoSolvePollIfNeeded()
            } else {
                isPeekingWhisper = false
                stopAutoSolvePolling()
                Haptics.cancelAnswerCode()
                WhisperAudioSpeaker.shared.stop()
            }
        }
        .onChange(of: viewModel.isLoadingAI) { loading in
            if loading {
                isPeekingWhisper = false
                Haptics.cancelAnswerCode()
                WhisperAudioSpeaker.shared.stop()
            } else if isDiscreetExperience && !isStealthActive,
                      let entry = viewModel.currentEntry,
                      !entry.isError,
                      entry.id != lastHapticHandledEntryID {
                lastHapticHandledEntryID = entry.id
                if aiSettings.whisperAudioEnabled {
                    WhisperAudioSpeaker.shared.speak(entry.text, volume: aiSettings.whisperAudioVolume)
                }
                if aiSettings.whisperHapticCodeEnabled,
                   let optionNumber = Haptics.detectOptionNumber(from: entry.text) {
                    Haptics.playAnswerCode(optionNumber)
                } else {
                    Haptics.readyPulse()
                }
            }
        }
        .onChange(of: isStealthActive) { stealth in
            if stealth {
                isPeekingWhisper = false
                stopAutoSolvePolling()
                Haptics.cancelAnswerCode()
                WhisperAudioSpeaker.shared.stop()
            } else {
                scheduleNextAutoSolvePollIfNeeded()
            }
        }
        .onChange(of: isImmersiveMode) { immersive in
            viewModel.suppressCompletionHaptic = (immersive || isInClassMode)
            if immersive || isInClassMode {
                captureAutoSolveBaseline()
                scheduleNextAutoSolvePollIfNeeded()
            } else {
                isPeekingWhisper = false
                lastAutoSolvedFingerprint = nil
                pendingAutoSolveFingerprint = nil
                stopAutoSolvePolling()
                Haptics.cancelAnswerCode()
                WhisperAudioSpeaker.shared.stop()
            }
        }
        .onChange(of: aiSettings.autoSolveOnQuestionChange) { enabled in
            if enabled {
                captureAutoSolveBaseline()
                scheduleNextAutoSolvePollIfNeeded()
            } else {
                lastAutoSolvedFingerprint = nil
                pendingAutoSolveFingerprint = nil
                stopAutoSolvePolling()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
            handleDeviceShake()
        }
    }

    private func handleDeviceShake() {
        guard aiSettings.stealthShakeEnabled else { return }
        toggleStealthMode(debounce: 0.65)
    }

    private func stopAutoSolvePolling() {
        autoSolveWorkItem?.cancel()
        autoSolveWorkItem = nil
    }

    private func scheduleNextAutoSolvePollIfNeeded() {
        stopAutoSolvePolling()
        guard aiSettings.autoSolveOnQuestionChange,
              isDiscreetExperience,
              !isStealthActive,
              scenePhase == .active else {
            return
        }
        let work = DispatchWorkItem {
            pollAutoSolveIfNeeded()
        }
        autoSolveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func captureAutoSolveBaseline() {
        guard aiSettings.autoSolveOnQuestionChange else { return }
        pendingAutoSolveFingerprint = nil
        viewModel.readPageTextFingerprint { fp in
            if let fp = fp {
                lastAutoSolvedFingerprint = fp
            }
        }
    }

    private func pollAutoSolveIfNeeded() {
        guard aiSettings.autoSolveOnQuestionChange,
              isDiscreetExperience,
              !isStealthActive,
              scenePhase == .active else {
            stopAutoSolvePolling()
            return
        }

        guard activeSheet == nil,
              !showCameraPicker,
              !viewModel.isLoadingAI,
              !viewModel.isPageLoading else {
            scheduleNextAutoSolvePollIfNeeded()
            return
        }

        viewModel.readPageTextFingerprint { fp in
            defer { scheduleNextAutoSolvePollIfNeeded() }
            guard let fp = fp,
                  aiSettings.autoSolveOnQuestionChange,
                  isDiscreetExperience,
                  !isStealthActive,
                  !viewModel.isLoadingAI,
                  !viewModel.isPageLoading else {
                return
            }

            if lastAutoSolvedFingerprint == nil {
                lastAutoSolvedFingerprint = fp
                return
            }

            if fp == lastAutoSolvedFingerprint {
                pendingAutoSolveFingerprint = nil
                return
            }

            // Require the changed question text to stay stable across 1 poll tick (~1.8s)
            // so page transitions finish before taking the AI snapshot.
            if pendingAutoSolveFingerprint == fp {
                lastAutoSolvedFingerprint = fp
                pendingAutoSolveFingerprint = nil
                triggerAIAnalysis()
            } else {
                pendingAutoSolveFingerprint = fp
            }
        }
    }

    private func toggleImmersiveMode(debounce: TimeInterval, showHint: Bool) {
        let now = Date().timeIntervalSince1970
        guard now - lastImmersiveToggleAt > debounce else { return }
        lastImmersiveToggleAt = now

        if isImmersiveMode {
            exitImmersiveMode()
        } else {
            enterImmersiveMode(showHint: showHint)
        }
    }

    private func enterImmersiveMode(showHint: Bool) {
        lastImmersiveToggleAt = Date().timeIntervalSince1970
        immersiveEnteredByStealth = false
        isEditingURL = false
        isTabStripExpanded = false
        showQuickAsk = false
        isCroppingRegion = false
        closeFindInPage()
        viewModel.dismissClipboardSuggestion()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(powerMonitor.uiSpring) {
            isImmersiveMode = true
        }
        Haptics.light()
        if showHint && !isStealthActive {
            showModeToast(
                icon: "arrow.up.left.and.arrow.down.right",
                message: "Повний екран · тап знизу — ШІ, 2 пальці — панелі",
                useAccentTint: true
            )
        }
    }

    private func exitImmersiveMode() {
        lastImmersiveToggleAt = Date().timeIntervalSince1970
        immersiveEnteredByStealth = false
        withAnimation(powerMonitor.uiSpring) {
            isImmersiveMode = false
            isTopBarCollapsed = false
        }
        Haptics.selection()
    }

    private func triggerAIOnCleanPage() {
        guard !viewModel.isLoadingAI else { return }
        if isStealthActive {
            lastStealthToggleAt = Date().timeIntervalSince1970
            immersiveEnteredByStealth = false
            withAnimation(.easeInOut(duration: 0.14)) {
                isStealthActive = false
            }
        }
        triggerAIAnalysis()
    }

    private func stepSelectedProvider(by delta: Int) {
        let ordered = aiSettings.orderedProviders
        guard !ordered.isEmpty, let index = ordered.firstIndex(of: aiSettings.selectedProvider) else { return }
        let nextIndex = (index + delta + ordered.count) % ordered.count
        let nextProvider = ordered[nextIndex]
        aiSettings.selectedProvider = nextProvider
        Haptics.selection()
        let badge = aiSettings.requestConfig(for: nextProvider).badgeText
        showModeToast(icon: nextProvider.iconName, message: "\(nextProvider.displayName) · \(badge)", useAccentTint: true)
    }

    private func toggleStealthMode(debounce: TimeInterval) {
        let now = Date().timeIntervalSince1970
        guard now - lastStealthToggleAt > debounce else { return }
        lastStealthToggleAt = now

        if isStealthActive {
            exitStealthMode()
        } else {
            enterStealthMode()
        }
    }

    private func enterStealthMode() {
        lastStealthToggleAt = Date().timeIntervalSince1970
        isEditingURL = false
        isTabStripExpanded = false
        isCroppingRegion = false
        showQuickAsk = false
        modeToast = nil
        activeSheet = nil
        showCameraPicker = false
        viewModel.dismissClipboardSuggestion()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let shouldHideChrome = aiSettings.stealthHideAllChrome && !isImmersiveMode
        withAnimation(.easeInOut(duration: 0.16)) {
            isStealthActive = true
            if shouldHideChrome {
                isImmersiveMode = true
                immersiveEnteredByStealth = true
            }
        }
        Haptics.light()
    }

    private func showModeToast(icon: String, message: String, useAccentTint: Bool) {
        let token = UUID()
        modeToastToken = token
        withAnimation(powerMonitor.snappySpring) {
            modeToast = ModeToast(icon: icon, text: message, useAccentTint: useAccentTint)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.55) {
            guard modeToastToken == token else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                modeToast = nil
            }
        }
    }

    private func exitStealthMode() {
        lastStealthToggleAt = Date().timeIntervalSince1970
        withAnimation(powerMonitor.uiSpring) {
            isStealthActive = false
            if immersiveEnteredByStealth {
                isImmersiveMode = false
                immersiveEnteredByStealth = false
            }
        }
        Haptics.selection()
    }

    private func openFindInPage() {
        Haptics.light()
        isEditingURL = false
        showQuickAsk = false
        isCroppingRegion = false
        withAnimation(powerMonitor.snappySpring) {
            showFindInPage = true
        }
    }

    private func closeFindInPage() {
        if showFindInPage {
            withAnimation(powerMonitor.snappySpring) {
                showFindInPage = false
            }
        }
        findQuery = ""
        viewModel.clearFindInPage()
    }

    private func submitQuickAsk() {
        let trimmed = quickAskText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Haptics.medium()
        quickAskText = ""
        withAnimation(powerMonitor.snappySpring) {
            showQuickAsk = false
        }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        viewModel.askDirectQuestion(trimmed, configs: aiSettings.requestQueue(detailed: false))
    }

    private func triggerExternalPhotoAnalysis(_ image: UIImage) {
        Haptics.medium()
        isEditingURL = false
        isCroppingRegion = false
        showQuickAsk = false
        viewModel.analyzeExternalImage(image, configs: aiSettings.requestQueue(detailed: false))
    }

    private func triggerAIAnalysis() {
        let discreet = isDiscreetExperience
        viewModel.suppressCompletionHaptic = discreet
        if discreet {
            Haptics.light()
            captureAutoSolveBaseline()
        } else {
            Haptics.medium()
        }
        isEditingURL = false
        isCroppingRegion = false
        showQuickAsk = false
        let useMicro = discreet && aiSettings.whisperMicroAnswerEnabled
        viewModel.analyzeScreen(configs: aiSettings.requestQueue(detailed: false, microAnswer: useMicro))
    }

    private func triggerConsensus() {
        Haptics.medium()
        isEditingURL = false
        isCroppingRegion = false
        showQuickAsk = false
        if let pair = aiSettings.consensusPair() {
            viewModel.analyzeConsensus(primary: pair.primary, secondary: pair.secondary)
        } else {
            viewModel.analyzeScreen(configs: aiSettings.requestQueue(detailed: false))
        }
    }

    private func triggerVerify(configs: [AIRequestConfig]) {
        Haptics.medium()
        isEditingURL = false
        isCroppingRegion = false
        viewModel.verifyEntry(
            for: viewModel.currentEntry?.id,
            configs: configs
        )
    }

    private func triggerExplainMore() {
        Haptics.medium()
        viewModel.explainMore(
            for: viewModel.currentEntry?.id,
            configs: aiSettings.requestQueue(detailed: true)
        )
    }

    private func triggerFollowUp(_ question: String) {
        Haptics.medium()
        viewModel.askFollowUp(
            for: viewModel.currentEntry,
            question: question,
            configs: aiSettings.requestQueue(detailed: false)
        )
    }
}

// MARK: - Smart Clipboard Suggestion Banner

private struct ClipboardSuggestionBanner: View {
    let suggestion: ClipboardSuggestion
    let accentColor: Color
    let isLowPowerMode: Bool
    let onApply: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: suggestion.iconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(accentColor)
                .frame(width: 26, height: 26)
                .background(accentColor.opacity(0.15))
                .clipShape(Circle())

            Text(suggestion.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button(action: onApply) {
                Text(suggestion.actionTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(accentColor)
                    .clipShape(Capsule())
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.93))

            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel("Сховати підказку")
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 7)
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(accentColor.opacity(0.32), lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.12 : 0.16),
            radius: isLowPowerMode ? 5 : 12,
            x: 0,
            y: isLowPowerMode ? 2 : 5
        )
    }
}

// MARK: - Native UIKit Hold-to-Peek Touch Pad

/// Native UIView touch interceptor layered over WKWebView so holding the bottom-left
/// corner shows the Whisper answer instantly with ZERO webpage text selection or scroll interference.
private struct HoldToPeekTouchPad: UIViewRepresentable {
    let onPeekingChange: (Bool) -> Void

    func makeUIView(context: Context) -> PeekTouchView {
        let view = PeekTouchView()
        view.onPeekingChange = onPeekingChange
        return view
    }

    func updateUIView(_ uiView: PeekTouchView, context: Context) {
        uiView.onPeekingChange = onPeekingChange
    }

    final class PeekTouchView: UIView {
        var onPeekingChange: ((Bool) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            // Non-zero alpha guarantees UIKit hitTest always claims touches before WKWebView.
            backgroundColor = UIColor(white: 0, alpha: 0.002)
            isUserInteractionEnabled = true
            isExclusiveTouch = true
            isMultipleTouchEnabled = false
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            onPeekingChange?(true)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            onPeekingChange?(false)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            onPeekingChange?(false)
        }
    }
}

// MARK: - Subtle Immersive Bottom Handle

private struct ImmersiveEdgeHandle: View {
    let isStealthActive: Bool
    let isLoadingAI: Bool
    let isLowPowerMode: Bool
    let onSilentAI: () -> Void
    let onShowMenus: () -> Void
    let onStepProvider: (Int) -> Void
    let onStealthSilentAI: () -> Void
    let onExitStealth: () -> Void

    @State private var isPressed = false
    @State private var swipeOffset: CGFloat = 0

    var body: some View {
        if isStealthActive {
            // Completely invisible bottom-center zone in Stealth:
            // double-tap asks selected AI right on the clean page (no menus);
            // long-press exits Stealth.
            Color.black.opacity(0.001)
                .frame(width: 120, height: 34)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.55) {
                    onExitStealth()
                }
                .onTapGesture(count: 2) {
                    onStealthSilentAI()
                }
                .padding(.bottom, 2)
        } else {
            ZStack {
                Capsule()
                    .fill(Color.primary.opacity(isPressed ? 0.36 : (isLoadingAI ? 0.28 : 0.15)))
                    .frame(width: isPressed ? 42 : (isLoadingAI ? 40 : 34), height: 3.5)
                    .overlay(
                        Capsule()
                            .stroke(Color(uiColor: .systemBackground).opacity(0.32), lineWidth: 0.5)
                    )
                    .offset(x: swipeOffset)
                    .animation(
                        isLowPowerMode ? .easeOut(duration: 0.12) : .spring(response: 0.22, dampingFraction: 0.78),
                        value: isPressed
                    )
                    .animation(.easeInOut(duration: 0.18), value: isLoadingAI)
            }
            .frame(width: 112, height: 30)
            .contentShape(Rectangle())
            .onLongPressGesture(
                minimumDuration: 0.42,
                pressing: { pressing in
                    isPressed = pressing
                },
                perform: {
                    onShowMenus()
                }
            )
            .onTapGesture {
                onSilentAI()
            }
            .highPriorityGesture(providerHorizontalSwipe)
            .padding(.bottom, 3)
            .accessibilityLabel("Запитати вибраний ШІ (утримання — показати меню, свайп — змінити ШІ)")
        }
    }

    private var providerHorizontalSwipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy) * 1.25 else { return }
                swipeOffset = min(max(dx * 0.28, -14), 14)
            }
            .onEnded { value in
                defer {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                        swipeOffset = 0
                    }
                }
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy) * 1.25, abs(dx) >= 24 else { return }
                onStepProvider(dx < 0 ? 1 : -1)
            }
    }
}

// MARK: - Top Browser Bar

private struct TopBrowserBar: View {
    @ObservedObject var viewModel: WebViewModel
    let bookmarks: [BookmarkSite]
    let isLowPowerMode: Bool
    let isStealthActive: Bool
    let desktopModeEnabled: Bool
    @Binding var isEditingURL: Bool
    @Binding var isTabStripExpanded: Bool
    @Binding var urlInput: String
    let onToggleDesktopMode: () -> Void
    let onOpenFindInPage: () -> Void
    let onEnterImmersive: () -> Void
    let onCollapse: () -> Void

    @FocusState private var isAddressFieldFocused: Bool
    @Namespace private var siteNamespace
    @Namespace private var tabNamespace

    private var activeBookmark: BookmarkSite? {
        viewModel.activeBookmark(in: bookmarks)
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                addressCapsule

                if isEditingURL {
                    Button("Скасувати") {
                        cancelEditing()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.accentColor)
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.94))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    tabCountButton
                        .transition(.scale(scale: 0.85).combined(with: .opacity))

                    Button(action: {
                        onEnterImmersive()
                    }) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary.opacity(0.78))
                            .frame(width: 36, height: 36)
                            .background(Color(uiColor: .secondarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(LumaGlassRim(cornerRadius: 12))
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
                    .contextMenu {
                        Button(action: onEnterImmersive) {
                            Label("Повний екран (сховати панелі)", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                        Button(action: {
                            Haptics.light()
                            onCollapse()
                        }) {
                            Label("Сховати лише верхню панель", systemImage: "chevron.up")
                        }
                    }
                    .accessibilityLabel("Повний екран без панелей")
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }

            if !isEditingURL {
                quickSitesRow
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))

                if isTabStripExpanded {
                    tabStripRow
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 9)
        .background(
            AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .chromeBar)
                .ignoresSafeArea(edges: .top)
        )
        .overlay(
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.24))
                .frame(height: 0.5),
            alignment: .bottom
        )
        .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.86), value: isEditingURL)
        .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.84), value: isTabStripExpanded)
        .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.24, dampingFraction: 0.84), value: viewModel.tabs.count)
        .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.22, dampingFraction: 0.86), value: viewModel.activeTabID)
        .onChange(of: isAddressFieldFocused) { focused in
            if !focused && isEditingURL {
                isEditingURL = false
            }
        }
    }

    private var tabCountButton: some View {
        let hasMultiple = viewModel.tabs.count > 1
        return Button(action: {
            Haptics.light()
            withAnimation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.84)) {
                isTabStripExpanded.toggle()
            }
        }) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        (hasMultiple || isTabStripExpanded) ? Color.accentColor : Color.primary.opacity(0.65),
                        lineWidth: 1.5
                    )
                    .frame(width: 19, height: 19)

                Text("\(viewModel.tabs.count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor((hasMultiple || isTabStripExpanded) ? .accentColor : .primary)
            }
            .frame(width: 36, height: 36)
            .background(
                (isTabStripExpanded ? Color.accentColor.opacity(0.16) : Color(uiColor: .secondarySystemFill))
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(LumaGlassRim(cornerRadius: 12, accent: isTabStripExpanded ? .accentColor : nil))
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
        .contextMenu {
            Button(action: onOpenFindInPage) {
                Label("Знайти на сторінці", systemImage: "magnifyingglass")
            }

            Button(action: onToggleDesktopMode) {
                Label(
                    desktopModeEnabled ? "Мобільна версія сайту" : "Версія сайту для ПК",
                    systemImage: desktopModeEnabled ? "iphone" : "desktopcomputer"
                )
            }

            Divider()

            if viewModel.canAddTab {
                Button(action: {
                    Haptics.selection()
                    viewModel.addTab(url: URL(string: "https://www.google.com"), title: "Google")
                }) {
                    Label("Нова вкладка (Google)", systemImage: "plus.rectangle.on.rectangle")
                }

                if !isStealthActive {
                    Button(action: {
                        Haptics.selection()
                        viewModel.addTab(url: URL(string: "https://gemini.google.com"), title: "Gemini")
                    }) {
                        Label("Нова вкладка (Gemini)", systemImage: "sparkles")
                    }
                }

                Divider()

                ForEach(bookmarks) { site in
                    Button(action: {
                        Haptics.selection()
                        if let url = URL(string: site.urlString) {
                            viewModel.addTab(url: url, title: site.title)
                        }
                    }) {
                        Label("Відкрити \(site.title)", systemImage: site.iconName)
                    }
                }
            } else {
                Text("Максимум \(WebViewModel.maxTabs) вкладки")
            }
        }
        .accessibilityLabel("Вкладки (\(viewModel.tabs.count))")
    }

    private var tabStripRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(viewModel.tabs) { tab in
                    tabChip(for: tab)
                }

                if viewModel.canAddTab {
                    Button(action: {
                        Haptics.selection()
                        viewModel.addTab(url: URL(string: "https://www.google.com"), title: "Google")
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            if viewModel.tabs.count == 1 {
                                Text("Google")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, viewModel.tabs.count == 1 ? 10 : 8)
                        .frame(height: 27)
                        .background(Color.accentColor.opacity(0.13))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                    .accessibilityLabel("Нова вкладка Google")

                    if viewModel.tabs.count == 1 && !isStealthActive {
                        Button(action: {
                            Haptics.selection()
                            viewModel.addTab(url: URL(string: "https://gemini.google.com"), title: "Gemini")
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("Gemini")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundColor(.purple)
                            .padding(.horizontal, 10)
                            .frame(height: 27)
                            .background(Color.purple.opacity(0.13))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.92))
                        .accessibilityLabel("Нова вкладка Gemini")
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func tabChip(for tab: BrowserTab) -> some View {
        let isSelected = tab.id == viewModel.activeTabID

        return HStack(spacing: 5) {
            Button(action: {
                guard !isSelected else { return }
                Haptics.selection()
                viewModel.selectTab(tab.id)
            }) {
                HStack(spacing: 5) {
                    if tab.isLoading {
                        ProgressView()
                            .scaleEffect(0.58)
                            .frame(width: 11, height: 11)
                    } else {
                        Circle()
                            .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                    }

                    Text(tab.shortLabel)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: 125, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if viewModel.tabs.count > 1 {
                Button(action: {
                    Haptics.light()
                    viewModel.closeTab(tab.id)
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 17, height: 17)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(Circle())
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.82))
                .accessibilityLabel("Закрити вкладку \(tab.shortLabel)")
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, viewModel.tabs.count > 1 ? 5 : 9)
        .frame(height: 27)
        .background(
            ZStack {
                if isSelected {
                    Capsule()
                        .fill(Color(uiColor: .systemBackground))
                        .overlay(
                            Capsule()
                                .stroke(Color.accentColor.opacity(0.52), lineWidth: 1.1)
                        )
                        .shadow(
                            color: Color.accentColor.opacity(isLowPowerMode ? 0.08 : 0.16),
                            radius: isLowPowerMode ? 2 : 4,
                            x: 0,
                            y: 1
                        )
                        .matchedGeometryEffect(id: "activeTabPill", in: tabNamespace)
                } else {
                    Capsule()
                        .fill(Color(uiColor: .secondarySystemFill))
                        .overlay(
                            Capsule()
                                .stroke(Color.primary.opacity(0.05), lineWidth: 0.5)
                        )
                }
            }
        )
    }

    private var addressCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: viewModel.isSecureConnection ? "lock.fill" : "globe")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(viewModel.isSecureConnection ? .green : .secondary)

            if isEditingURL {
                TextField("Посилання або пошук...", text: $urlInput)
                    .font(.system(size: 14))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.go)
                    .focused($isAddressFieldFocused)
                    .onSubmit {
                        submitURL()
                    }

                if !urlInput.isEmpty {
                    Button(action: {
                        Haptics.light()
                        urlInput = ""
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
                }
            } else {
                Button(action: startEditing) {
                    Text(viewModel.displayAddress)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                if desktopModeEnabled {
                    Button(action: onToggleDesktopMode) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Режим для ПК увімкнено")
                }

                Button(action: {
                    Haptics.light()
                    viewModel.reloadOrStop()
                }) {
                    Image(systemName: viewModel.isPageLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.84))
                .accessibilityLabel(viewModel.isPageLoading ? "Зупинити" : "Оновити")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Color(uiColor: .secondarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            LumaGlassRim(
                cornerRadius: 13,
                accent: isEditingURL ? .accentColor : nil
            )
        )
        .contextMenu {
            Button(action: onOpenFindInPage) {
                Label("Знайти на сторінці", systemImage: "magnifyingglass")
            }

            Button(action: onToggleDesktopMode) {
                Label(
                    desktopModeEnabled ? "Мобільна версія сайту" : "Версія сайту для ПК",
                    systemImage: desktopModeEnabled ? "iphone" : "desktopcomputer"
                )
            }

            if let urlString = viewModel.currentURL?.absoluteString, !urlString.isEmpty {
                Divider()
                Button(action: {
                    UIPasteboard.general.string = urlString
                    viewModel.ignoreCurrentClipboard()
                    Haptics.success()
                }) {
                    Label("Копіювати посилання", systemImage: "doc.on.doc")
                }
            }
        }
    }

    @ViewBuilder
    private var quickSitesRow: some View {
        if bookmarks.count <= 2 {
            HStack(spacing: 4) {
                ForEach(bookmarks) { site in
                    bookmarkPill(site: site, fillWidth: true)
                }
            }
            .padding(3)
            .background(Color(uiColor: .secondarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(LumaGlassRim(cornerRadius: 12))
            .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.82), value: activeBookmark?.id)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(bookmarks) { site in
                        bookmarkPill(site: site, fillWidth: false)
                    }
                }
                .padding(.vertical, 1)
            }
            .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.82), value: activeBookmark?.id)
        }
    }

    private func bookmarkPill(site: BookmarkSite, fillWidth: Bool) -> some View {
        let isSelected = activeBookmark?.id == site.id

        return Button(action: {
            Haptics.selection()
            viewModel.load(site: site)
        }) {
            HStack(spacing: 5) {
                Image(systemName: site.iconName)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(site.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(isSelected ? .white : .primary.opacity(0.88))
            .padding(.horizontal, fillWidth ? 8 : 13)
            .frame(maxWidth: fillWidth ? .infinity : nil)
            .frame(height: 30)
            .background(
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [site.accentColor, site.accentColor.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
                            )
                            .shadow(
                                color: site.accentColor.opacity(isLowPowerMode ? 0.14 : 0.30),
                                radius: isLowPowerMode ? 2 : 6,
                                x: 0,
                                y: isLowPowerMode ? 1 : 2
                            )
                            .matchedGeometryEffect(id: "activeSitePill", in: siteNamespace)
                    } else if !fillWidth {
                        RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemFill))
                            .overlay(LumaGlassRim(cornerRadius: 9.5))
                    }
                }
            )
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.96))
    }

    private func startEditing() {
        Haptics.light()
        urlInput = viewModel.currentURL?.absoluteString ?? ""
        isEditingURL = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isAddressFieldFocused = true
        }
    }

    private func cancelEditing() {
        isAddressFieldFocused = false
        isEditingURL = false
    }

    private func submitURL() {
        let target = urlInput
        isAddressFieldFocused = false
        isEditingURL = false
        viewModel.load(urlString: target)
    }
}

// MARK: - Isolated Progress Bar

private struct PageProgressBar: View {
    @ObservedObject var progressModel: WebProgressModel
    let accentColor: Color
    let isLowPowerMode: Bool

    var body: some View {
        GeometryReader { geometry in
            let clamped = min(max(progressModel.progress, 0.04), 1.0)
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color.cyan.opacity(0.85), accentColor],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: geometry.size.width * CGFloat(clamped), height: 2.5)
                .shadow(color: isLowPowerMode ? .clear : accentColor.opacity(0.45), radius: isLowPowerMode ? 0 : 4, x: 0, y: 0)
                .animation(.easeOut(duration: isLowPowerMode ? 0.14 : 0.20), value: clamped)
        }
        .frame(height: progressModel.isVisible ? 2.5 : 0)
        .opacity(progressModel.isVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.18), value: progressModel.isVisible)
    }
}

// MARK: - Bottom Action Bar

private struct BottomActionBar: View {
    @ObservedObject var viewModel: WebViewModel
    @ObservedObject var aiSettings: AISettingsStore
    let isTopBarCollapsed: Bool
    let isInClassMode: Bool
    let isStealthActive: Bool
    let isNotesVisible: Bool
    let isLowPowerMode: Bool
    let onExpandTopBar: () -> Void
    let onToggleImmersive: () -> Void
    let onToggleExamMode: () -> Void
    let onStepProvider: (Int) -> Void
    let onAnalyze: () -> Void
    let onConsensus: () -> Void
    let onShowModeToast: (String, String, Bool) -> Void
    let onStartCrop: () -> Void
    let onOpenQuickAsk: () -> Void
    let onOpenCamera: () -> Void
    let onOpenPhotoLibrary: () -> Void
    let onToggleNotes: () -> Void
    let onOpenFindInPage: () -> Void
    let onShowLastAnswer: () -> Void
    let onEnterStealth: () -> Void
    let onExitStealth: () -> Void
    let onToggleStealth: () -> Void
    let onOpenSettings: () -> Void

    private enum SwipeAxis {
        case none
        case horizontal
        case vertical
    }

    @State private var isHaloPulsing = false
    @State private var swipeOffset: CGFloat = 0
    @State private var verticalSwipeOffset: CGFloat = 0
    @State private var stealthExitOffset: CGFloat = 0
    @State private var swipeAxis: SwipeAxis = .none
    @State private var didCrossThreshold = false
    @State private var didCrossStealthThreshold = false
    @State private var swipeDirection: Edge = .trailing
    @State private var isReloadPressed = false

    private let swipeCommitThreshold: CGFloat = 26
    private let stealthSwipeThreshold: CGFloat = 22

    private var activeProvider: AIProvider {
        aiSettings.selectedProvider
    }

    private var shouldDisguiseCenter: Bool {
        isInClassMode || (isStealthActive && aiSettings.stealthHideAIButton)
    }

    var body: some View {
        HStack(spacing: 2) {
            navButton(
                systemName: "chevron.left",
                enabled: viewModel.canGoBack,
                label: "Назад"
            ) {
                viewModel.goBack()
            }

            navButton(
                systemName: "chevron.right",
                enabled: viewModel.canGoForward,
                label: "Вперед"
            ) {
                viewModel.goForward()
            }

            if isTopBarCollapsed {
                navButton(
                    systemName: "chevron.down",
                    enabled: true,
                    label: "Показати панель адреси"
                ) {
                    onExpandTopBar()
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            if shouldDisguiseCenter {
                // Neutral Safari-style address pill (zero AI buttons or indicators)
                HStack(spacing: 5) {
                    Image(systemName: viewModel.isSecureConnection ? "lock.fill" : "globe")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(viewModel.displayAddress)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 12)
                .frame(minWidth: 96, maxWidth: 170, minHeight: 34, maxHeight: 34)
                .background(Color(uiColor: .secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(LumaGlassRim(cornerRadius: 13))
                .opacity(isInClassMode && !isStealthActive && viewModel.isLoadingAI ? 0.72 : 1.0)
                .offset(x: isStealthActive ? 0 : swipeOffset * 0.6, y: isStealthActive ? stealthExitOffset : verticalSwipeOffset)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.55) {
                    if isStealthActive {
                        onExitStealth()
                    }
                }
                .onTapGesture {
                    if isStealthActive {
                        Haptics.light()
                        viewModel.reloadOrStop()
                    } else if !viewModel.isLoadingAI {
                        onAnalyze()
                    }
                }
                .highPriorityGesture(disguisedCenterSwipeGesture)
                .transition(.opacity)
            } else {
                // Center swipeable AI switcher + downward stealth hide trigger («Вдома» mode)
                VStack(spacing: 4) {
                    aiTriggerButton
                        .offset(x: swipeOffset, y: verticalSwipeOffset)

                    providerDotsRow
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(providerSwipeGesture)
                .transition(.opacity)
            }

            if !isStealthActive && !isInClassMode {
                quickModeButton
                    .transition(.scale(scale: 0.82).combined(with: .opacity))
            }

            reloadStealthButton

            Button(action: onOpenSettings) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17.5, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 36, height: 36)

                    if !aiSettings.isActiveProviderConfigured && !isStealthActive && !isInClassMode {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .offset(x: -5, y: 5)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
            .accessibilityLabel("Налаштування")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .chromeBar)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(LumaGlassRim(cornerRadius: 22))
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0 : 0.14),
            radius: isLowPowerMode ? 0 : 12,
            x: 0,
            y: isLowPowerMode ? 0 : 4
        )
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(
            Color(uiColor: .systemBackground)
                .opacity(isLowPowerMode ? 1.0 : 0.92)
                .ignoresSafeArea(edges: .bottom)
        )
        .animation(isLowPowerMode ? .easeOut(duration: 0.16) : .spring(response: 0.26, dampingFraction: 0.84), value: isTopBarCollapsed)
        .animation(.easeInOut(duration: 0.16), value: shouldDisguiseCenter)
        .animation(.easeInOut(duration: 0.16), value: isStealthActive)
        .animation(.easeInOut(duration: 0.16), value: isInClassMode)
    }

    /// Unified drag gesture for the neutral center address pill:
    /// - In Stealth: swipe up to exit Stealth.
    /// - In «На уроці»: swipe left/right to switch AI silently, swipe down to enter Stealth.
    private var disguisedCenterSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if isStealthActive {
                    guard dy < 0, abs(dy) > abs(dx) * 1.15 else { return }
                    stealthExitOffset = max(dy * 0.35, -10)
                    if dy <= -stealthSwipeThreshold && !didCrossStealthThreshold {
                        didCrossStealthThreshold = true
                        Haptics.selection()
                    } else if dy > -14 {
                        didCrossStealthThreshold = false
                    }
                    return
                }

                if swipeAxis == .none {
                    if abs(dy) > abs(dx) * 1.2 {
                        swipeAxis = .vertical
                    } else if abs(dx) >= abs(dy) * 1.2 {
                        swipeAxis = .horizontal
                    } else {
                        return
                    }
                }
                switch swipeAxis {
                case .horizontal:
                    swipeOffset = min(max(dx * 0.30, -14), 14)
                case .vertical:
                    if dy > 0 {
                        verticalSwipeOffset = min(dy * 0.35, 11)
                    }
                case .none:
                    break
                }
            }
            .onEnded { value in
                if isStealthActive {
                    defer {
                        didCrossStealthThreshold = false
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                            stealthExitOffset = 0
                        }
                    }
                    let dy = value.translation.height
                    let dx = value.translation.width
                    let predictedY = value.predictedEndTranslation.height
                    guard abs(dy) > abs(dx) * 1.1 else { return }
                    if dy <= -stealthSwipeThreshold || predictedY <= -44 {
                        onExitStealth()
                    }
                    return
                }

                let finishedAxis = swipeAxis
                defer {
                    swipeAxis = .none
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                        swipeOffset = 0
                        verticalSwipeOffset = 0
                    }
                }
                switch finishedAxis {
                case .horizontal:
                    let dx = value.translation.width
                    if dx <= -24 {
                        onStepProvider(1)
                    } else if dx >= 24 {
                        onStepProvider(-1)
                    }
                case .vertical:
                    if value.translation.height >= stealthSwipeThreshold || value.predictedEndTranslation.height >= 46 {
                        onEnterStealth()
                    }
                case .none:
                    break
                }
            }
    }

    private var quickModeButton: some View {
        let isPrecision = aiSettings.isPrecisionMode
        let tint: Color = isPrecision ? activeProvider.accentColor : .orange

        return Button(action: {
            Haptics.selection()
            let label = aiSettings.togglePrecisionMode()
            let nowPrecision = aiSettings.isPrecisionMode
            onShowModeToast(nowPrecision ? "brain" : "bolt.fill", label, nowPrecision)
        }) {
            Image(systemName: isPrecision ? "brain" : "bolt.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.14))
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(tint.opacity(0.32), lineWidth: 0.9)
                )
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
        .animation(isLowPowerMode ? .easeOut(duration: 0.14) : .spring(response: 0.24, dampingFraction: 0.78), value: isPrecision)
        .contextMenu {
            Button(action: {
                Haptics.selection()
                let label = aiSettings.togglePrecisionMode()
                let nowPrecision = aiSettings.isPrecisionMode
                onShowModeToast(nowPrecision ? "brain" : "bolt.fill", label, nowPrecision)
            }) {
                Label(
                    isPrecision ? "Перемкнути на Швидко" : "Перемкнути на Макс. точність",
                    systemImage: isPrecision ? "bolt.fill" : "brain"
                )
            }

            Divider()

            Menu {
                ForEach(AIPromptProfile.allCases) { profile in
                    Button(action: {
                        Haptics.selection()
                        aiSettings.promptProfile = profile
                        onShowModeToast(profile.iconName, "Профіль · \(profile.shortTitle)", true)
                    }) {
                        Label(
                            profile.title,
                            systemImage: aiSettings.promptProfile == profile ? "checkmark.circle.fill" : profile.iconName
                        )
                    }
                }
            } label: {
                Label("Профіль: \(aiSettings.promptProfile.shortTitle)", systemImage: aiSettings.promptProfile.iconName)
            }

            Menu {
                ForEach(CaptureMode.allCases) { mode in
                    Button(action: {
                        Haptics.selection()
                        aiSettings.captureMode = mode
                        onShowModeToast(mode.iconName, "Захоплення · \(mode.title)", true)
                    }) {
                        Label(
                            mode.menuTitle,
                            systemImage: aiSettings.captureMode == mode ? "checkmark.circle.fill" : mode.iconName
                        )
                    }
                }
            } label: {
                Label("Захоплення: \(aiSettings.captureMode.title)", systemImage: aiSettings.captureMode.iconName)
            }

            if activeProvider == .gemini {
                Menu {
                    ForEach(GeminiThinkingLevel.allCases) { level in
                        Button(action: {
                            Haptics.selection()
                            aiSettings.geminiThinkingLevel = level
                            onShowModeToast("brain", "Мислення · \(level.title)", true)
                        }) {
                            Label(
                                level.title,
                                systemImage: aiSettings.geminiThinkingLevel == level ? "checkmark.circle.fill" : "brain"
                            )
                        }
                    }
                } label: {
                    Label("Мислення: \(aiSettings.geminiThinkingLevel.title)", systemImage: "brain")
                }
            }
        }
        .accessibilityLabel(isPrecision ? "Режим точності (натисніть для швидкого режиму)" : "Швидкий режим (натисніть для режиму точності)")
    }

    private var reloadStealthButton: some View {
        Image(systemName: viewModel.isPageLoading ? "xmark" : "arrow.clockwise")
            .font(.system(size: 17, weight: .medium))
            .foregroundColor(.primary)
            .frame(width: 36, height: 38)
            .scaleEffect(isReloadPressed ? 0.86 : 1.0)
            .opacity(isReloadPressed ? 0.72 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isReloadPressed)
            .contentShape(Rectangle())
            .onLongPressGesture(
                minimumDuration: 0.45,
                pressing: { pressing in
                    isReloadPressed = pressing
                },
                perform: {
                    onToggleStealth()
                }
            )
            .onTapGesture {
                Haptics.light()
                viewModel.reloadOrStop()
            }
            .accessibilityLabel(viewModel.isPageLoading ? "Зупинити" : "Оновити (утримання — Стелс)")
    }

    private var providerSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if swipeAxis == .none {
                    if abs(dy) > abs(dx) * 1.2 {
                        swipeAxis = .vertical
                    } else if abs(dx) >= abs(dy) * 1.1 {
                        guard !viewModel.isLoadingAI else { return }
                        swipeAxis = .horizontal
                    } else {
                        return
                    }
                }

                switch swipeAxis {
                case .horizontal:
                    guard !viewModel.isLoadingAI else { return }
                    let newDirection: Edge = dx < 0 ? .trailing : .leading
                    if swipeDirection != newDirection {
                        swipeDirection = newDirection
                    }

                    let damped = dx * 0.38
                    swipeOffset = min(max(damped, -18), 18)

                    let crossed = abs(dx) >= swipeCommitThreshold
                    if crossed && !didCrossThreshold {
                        didCrossThreshold = true
                        Haptics.selection()
                    } else if !crossed && abs(dx) < 16 {
                        didCrossThreshold = false
                    }

                case .vertical:
                    if !isStealthActive && dy > 0 {
                        verticalSwipeOffset = min(dy * 0.35, 11)
                        if dy >= stealthSwipeThreshold && !didCrossStealthThreshold {
                            didCrossStealthThreshold = true
                            Haptics.selection()
                        } else if dy < 14 {
                            didCrossStealthThreshold = false
                        }
                    } else if isStealthActive && dy < 0 {
                        verticalSwipeOffset = max(dy * 0.35, -11)
                        if dy <= -stealthSwipeThreshold && !didCrossStealthThreshold {
                            didCrossStealthThreshold = true
                            Haptics.selection()
                        } else if dy > -14 {
                            didCrossStealthThreshold = false
                        }
                    }

                case .none:
                    break
                }
            }
            .onEnded { value in
                let finishedAxis = swipeAxis
                defer {
                    swipeAxis = .none
                    didCrossThreshold = false
                    didCrossStealthThreshold = false
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                        swipeOffset = 0
                        verticalSwipeOffset = 0
                    }
                }

                switch finishedAxis {
                case .horizontal:
                    guard !viewModel.isLoadingAI else { return }
                    let dx = value.translation.width
                    let predicted = value.predictedEndTranslation.width

                    if dx <= -swipeCommitThreshold || predicted <= -60 {
                        if !didCrossThreshold { Haptics.selection() }
                        stepProvider(by: 1)
                    } else if dx >= swipeCommitThreshold || predicted >= 60 {
                        if !didCrossThreshold { Haptics.selection() }
                        stepProvider(by: -1)
                    }

                case .vertical:
                    let dy = value.translation.height
                    let predictedY = value.predictedEndTranslation.height
                    if !isStealthActive && (dy >= stealthSwipeThreshold || predictedY >= 46) {
                        onEnterStealth()
                    } else if isStealthActive && (dy <= -stealthSwipeThreshold || predictedY <= -46) {
                        onExitStealth()
                    }

                case .none:
                    break
                }
            }
    }

    private func stepProvider(by delta: Int) {
        let all = aiSettings.orderedProviders
        guard !all.isEmpty, let index = all.firstIndex(of: activeProvider) else { return }
        let nextIndex = (index + delta + all.count) % all.count
        swipeDirection = delta > 0 ? .trailing : .leading
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            aiSettings.selectedProvider = all[nextIndex]
        }
    }

    private func navButton(
        systemName: String,
        enabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: {
            Haptics.light()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(enabled ? .primary : .secondary.opacity(0.32))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var aiButtonGradient: [Color] {
        switch activeProvider {
        case .gemini: return [Color.indigo, Color.purple]
        case .deepseek: return [Color(red: 0.18, green: 0.36, blue: 0.94), Color(red: 0.30, green: 0.56, blue: 0.98)]
        case .openrouter: return [Color.blue, Color.indigo]
        case .groq: return [Color.orange, Color.red.opacity(0.85)]
        case .openai: return [Color.green, Color.teal]
        case .anthropic: return [Color(red: 0.85, green: 0.45, blue: 0.25), Color(red: 0.72, green: 0.34, blue: 0.20)]
        case .custom: return [Color.blue, Color.cyan]
        }
    }

    private var providerDotsRow: some View {
        HStack(spacing: 4) {
            ForEach(aiSettings.orderedProviders) { item in
                let isSelected = item == activeProvider
                let isReady = aiSettings.isConfigured(provider: item)

                Capsule()
                    .fill(
                        isSelected
                            ? item.accentColor
                            : (isReady ? Color.secondary.opacity(0.6) : Color.secondary.opacity(0.24))
                    )
                    .frame(width: isSelected ? 12 : 4, height: 3.5)
            }
        }
        .animation(
            isLowPowerMode ? .easeOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.80),
            value: activeProvider
        )
    }

    private var aiTriggerButton: some View {
        let insertionEdge = swipeDirection
        let removalEdge: Edge = swipeDirection == .trailing ? .leading : .trailing

        return Button(action: onAnalyze) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(swipeOffset > 6 ? 0.95 : 0.45))

                ZStack {
                    HStack(spacing: 5) {
                        if viewModel.isLoadingAI {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.78)
                        } else {
                            Image(systemName: activeProvider.iconName)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text(viewModel.isLoadingAI ? "Аналіз..." : activeProvider.shortButtonTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .id(activeProvider)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: insertionEdge).combined(with: .opacity),
                            removal: .move(edge: removalEdge).combined(with: .opacity)
                        )
                    )
                }
                .frame(maxWidth: .infinity)
                .clipped()

                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(swipeOffset < -6 ? 0.95 : 0.45))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .frame(minWidth: 96, maxWidth: 156, minHeight: 36, maxHeight: 36)
            .background(
                LinearGradient(
                    colors: aiButtonGradient,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.46), Color.white.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
            )
            .compositingGroup()
            .background(
                Group {
                    if viewModel.isLoadingAI {
                        Capsule()
                            .stroke(activeProvider.accentColor.opacity(0.75), lineWidth: 2)
                            .scaleEffect(isHaloPulsing ? 1.14 : 1.0)
                            .opacity(isHaloPulsing ? 0.0 : 0.72)
                            .animation(
                                .easeOut(duration: isLowPowerMode ? 1.15 : 0.92).repeatForever(autoreverses: false),
                                value: isHaloPulsing
                            )
                            .onAppear { isHaloPulsing = true }
                            .onDisappear { isHaloPulsing = false }
                    }
                }
            )
            .shadow(
                color: activeProvider.accentColor.opacity(isLowPowerMode ? 0 : 0.34),
                radius: isLowPowerMode ? 0 : 8,
                x: 0,
                y: isLowPowerMode ? 0 : 3
            )
            .animation(.easeInOut(duration: isLowPowerMode ? 0.16 : 0.24), value: activeProvider)
        }
        .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.93))
        .disabled(viewModel.isLoadingAI)
        .contentShape(Capsule())
        .contextMenu {
            if let pair = aiSettings.consensusPair() {
                Button(action: onConsensus) {
                    Label(
                        "Консенсус 2× ШІ (\(pair.primary.badgeText) + \(pair.secondary.badgeText))",
                        systemImage: "square.split.2x1.fill"
                    )
                }
            }

            Button(action: onOpenQuickAsk) {
                Label("Запитати текстом (без фото)", systemImage: "text.bubble.fill")
            }

            Button(action: onStartCrop) {
                Label("Виділити область екрана", systemImage: "crop")
            }

            Menu {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(action: onOpenCamera) {
                        Label("Зробити фото (Камера)", systemImage: "camera.fill")
                    }
                }
                Button(action: onOpenPhotoLibrary) {
                    Label("Вибрати з галереї", systemImage: "photo.on.rectangle")
                }
            } label: {
                Label("Фото із зошита / галереї", systemImage: "camera")
            }

            Button(action: onToggleNotes) {
                Label(
                    isNotesVisible ? "Сховати шпаргалку" : "Блокнот-шпаргалка",
                    systemImage: isNotesVisible ? "checkmark.circle.fill" : "note.text"
                )
            }

            Button(action: {
                Haptics.selection()
                aiSettings.compactPillMode.toggle()
            }) {
                Label(
                    aiSettings.compactPillMode ? "Міні-пілюля: Увімк." : "Режим міні-пілюлі",
                    systemImage: aiSettings.compactPillMode ? "checkmark.circle.fill" : "capsule"
                )
            }

            Button(action: {
                Haptics.selection()
                aiSettings.chatMemoryEnabled.toggle()
            }) {
                let countSuffix = viewModel.chatMemoryTurns.isEmpty ? "" : " (\(viewModel.chatMemoryTurns.count))"
                Label(
                    aiSettings.chatMemoryEnabled ? "Пам'ять чату: Увімк.\(countSuffix)" : "Пам'ять чату: Вимк.",
                    systemImage: aiSettings.chatMemoryEnabled ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right"
                )
            }

            if !viewModel.chatMemoryTurns.isEmpty {
                Button(action: {
                    viewModel.clearChatMemory()
                }) {
                    Label("Новий чат (очистити пам'ять)", systemImage: "arrow.counterclockwise.circle")
                }
            }

            Button(action: onOpenFindInPage) {
                Label("Знайти на сторінці", systemImage: "magnifyingglass")
            }

            Button(action: onToggleImmersive) {
                Label("Режим «На уроці» (лише полоска)", systemImage: "eye.slash.fill")
            }

            Button(action: onToggleExamMode) {
                Label(
                    aiSettings.isExamPresetActive ? "Вимкнути режим іспиту" : "Режим іспиту (все одразу)",
                    systemImage: aiSettings.isExamPresetActive ? "checkmark.shield.fill" : "shield.lefthalf.filled"
                )
            }

            Button(action: onToggleStealth) {
                Label(
                    isStealthActive ? "Вийти зі стелсу" : "Сховати ШІ (Стелс)",
                    systemImage: isStealthActive ? "eye.fill" : "eye.slash.fill"
                )
            }

            Divider()

            Menu {
                ForEach(CaptureMode.allCases) { mode in
                    Button(action: {
                        Haptics.selection()
                        aiSettings.captureMode = mode
                    }) {
                        Label(
                            mode.menuTitle,
                            systemImage: aiSettings.captureMode == mode ? "checkmark.circle.fill" : mode.iconName
                        )
                    }
                }
            } label: {
                Label("Режим: \(aiSettings.captureMode.title)", systemImage: aiSettings.captureMode.iconName)
            }

            if !activeProvider.presets.isEmpty {
                let currentConfig = aiSettings.activeRequestConfig
                Menu {
                    ForEach(activeProvider.presets) { preset in
                        Button(action: {
                            Haptics.selection()
                            aiSettings.setModelID(preset.id, for: activeProvider)
                        }) {
                            Label(
                                preset.displayName,
                                systemImage: currentConfig.modelID == preset.id ? "checkmark.circle.fill" : "cpu"
                            )
                        }
                    }
                } label: {
                    Label("Модель: \(currentConfig.badgeText)", systemImage: "cpu")
                }
            }

            if activeProvider == .gemini {
                Menu {
                    ForEach(GeminiThinkingLevel.allCases) { level in
                        Button(action: {
                            Haptics.selection()
                            aiSettings.geminiThinkingLevel = level
                        }) {
                            Label(
                                level.title,
                                systemImage: aiSettings.geminiThinkingLevel == level ? "checkmark.circle.fill" : "brain"
                            )
                        }
                    }
                } label: {
                    Label("Мислення: \(aiSettings.geminiThinkingLevel.title)", systemImage: "brain")
                }
            }

            Menu {
                ForEach(AIPromptProfile.allCases) { profile in
                    Button(action: {
                        Haptics.selection()
                        aiSettings.promptProfile = profile
                    }) {
                        Label(
                            profile.title,
                            systemImage: aiSettings.promptProfile == profile ? "checkmark.circle.fill" : profile.iconName
                        )
                    }
                }
            } label: {
                Label("Профіль: \(aiSettings.promptProfile.shortTitle)", systemImage: aiSettings.promptProfile.iconName)
            }

            Divider()

            ForEach(aiSettings.orderedProviders) { provider in
                Button(action: {
                    Haptics.selection()
                    aiSettings.selectedProvider = provider
                }) {
                    let configuredMark = aiSettings.isConfigured(provider: provider) ? " ✓" : ""
                    Label(
                        "\(provider.displayName)\(configuredMark)",
                        systemImage: provider == activeProvider ? "checkmark.circle.fill" : provider.iconName
                    )
                }
            }

            if !viewModel.answerHistory.isEmpty && !viewModel.isOverlayVisible {
                Divider()
                Button(action: onShowLastAnswer) {
                    Label("Показати історію відповідей (\(viewModel.answerHistory.count))", systemImage: "clock.arrow.circlepath")
                }
            }

            Divider()

            Button(action: onOpenSettings) {
                Label("Налаштування ШІ...", systemImage: "gearshape")
            }
        }
        .accessibilityLabel("Запитати ШІ (\(activeProvider.displayName)). Свайпніть вліво або вправо для зміни провайдера.")
    }
}
