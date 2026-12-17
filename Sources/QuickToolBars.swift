import SwiftUI

struct QuickAskBar: View {
    let provider: AIProvider
    let modelBadge: String
    let isLowPowerMode: Bool
    let memoryCount: Int
    @Binding var question: String
    let onClearMemory: () -> Void
    let onSubmit: () -> Void
    let onClose: () -> Void

    @FocusState private var isFieldFocused: Bool

    private var canSend: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: provider.iconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(provider.accentColor)
                .frame(width: 26, height: 26)
                .background(provider.accentColor.opacity(0.15))
                .clipShape(Circle())

            TextField("Запитати \(modelBadge) (формула, правило)...", text: $question)
                .font(.system(size: 14))
                .submitLabel(.send)
                .focused($isFieldFocused)
                .onSubmit {
                    if canSend {
                        onSubmit()
                    }
                }

            if memoryCount > 0 {
                Button(action: onClearMemory) {
                    HStack(spacing: 3) {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("\(memoryCount)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(provider.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(provider.accentColor.opacity(0.14))
                    .clipShape(Capsule())
                }
                .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
                .accessibilityLabel("Очистити пам'ять чату (\(memoryCount))")
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }

            Button(action: onSubmit) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(canSend ? provider.accentColor : .secondary.opacity(0.38))
                    .scaleEffect(canSend ? 1.0 : 0.90)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.88))
            .disabled(!canSend)
            .animation(.easeOut(duration: 0.16), value: canSend)
            .accessibilityLabel("Надіслати запитання")

            Button(action: {
                isFieldFocused = false
                onClose()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel("Закрити")
        }
        .animation(.easeOut(duration: 0.16), value: memoryCount)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 7)
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(provider.accentColor.opacity(0.36), lineWidth: 1)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.12 : 0.18),
            radius: isLowPowerMode ? 5 : 12,
            x: 0,
            y: isLowPowerMode ? 2 : 5
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isFieldFocused = true
            }
        }
    }
}

struct FindInPageBar: View {
    @Binding var query: String
    let matchCount: Int
    let isLowPowerMode: Bool
    let onQueryChange: (String) -> Void
    let onFindPrev: () -> Void
    let onFindNext: () -> Void
    let onClose: () -> Void

    @FocusState private var isFieldFocused: Bool

    private var hasQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(hasQuery ? .accentColor : .secondary)
                .padding(.leading, 4)

            TextField("Знайти на сторінці...", text: $query)
                .font(.system(size: 14))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.search)
                .focused($isFieldFocused)
                .onSubmit {
                    if hasQuery {
                        onFindNext()
                    }
                }
                .onChange(of: query) { newValue in
                    onQueryChange(newValue)
                }

            if hasQuery {
                Text(matchCount > 0 ? "\(matchCount)" : "0")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(matchCount > 0 ? .accentColor : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Capsule())
                    .transition(.scale(scale: 0.82).combined(with: .opacity))
            }

            Button(action: onFindPrev) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(hasQuery ? .primary : .secondary.opacity(0.35))
                    .frame(width: 26, height: 26)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .disabled(!hasQuery)
            .accessibilityLabel("Попередній збіг")

            Button(action: onFindNext) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(hasQuery ? .primary : .secondary.opacity(0.35))
                    .frame(width: 26, height: 26)
                    .background(Color(uiColor: .secondarySystemFill))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .disabled(!hasQuery)
            .accessibilityLabel("Наступний збіг")

            Button(action: {
                isFieldFocused = false
                onClose()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PressableScaleButtonStyle(pressedScale: 0.86))
            .accessibilityLabel("Закрити пошук")
        }
        .animation(.easeOut(duration: 0.16), value: hasQuery)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(AdaptiveGlassBackground(isLowPowerMode: isLowPowerMode, style: .regular))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .compositingGroup()
        .shadow(
            color: Color.black.opacity(isLowPowerMode ? 0.12 : 0.16),
            radius: isLowPowerMode ? 5 : 10,
            x: 0,
            y: isLowPowerMode ? 2 : 4
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isFieldFocused = true
            }
        }
    }
}
