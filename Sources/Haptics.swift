import UIKit
import SwiftUI

enum Haptics {
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func light() {
        lightGenerator.impactOccurred()
        lightGenerator.prepare()
    }

    static func medium() {
        mediumGenerator.impactOccurred()
        mediumGenerator.prepare()
    }

    static func selection() {
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    static func success() {
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }

    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static var answerCodeToken = UUID()

    static func error() {
        notificationGenerator.notificationOccurred(.error)
        notificationGenerator.prepare()
    }

    /// Single ultra-gentle tap felt only in hand when an answer is ready in Hold-to-Peek mode.
    static func readyPulse() {
        softGenerator.prepare()
        softGenerator.impactOccurred(intensity: 0.55)
    }

    static func cancelAnswerCode() {
        answerCodeToken = UUID()
    }

    /// Plays `count` (1...5) silent Taptic Engine pulses spaced 0.22s apart so the user
    /// can feel option А/Б/В/Г/Д (1/2/3/4/5) without looking at or showing anything on screen.
    static func playAnswerCode(_ count: Int) {
        let clamped = min(max(count, 1), 5)
        let token = UUID()
        answerCodeToken = token

        DispatchQueue.main.async {
            lightGenerator.prepare()
            for index in 0..<clamped {
                let delay = 0.08 + Double(index) * 0.22
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard answerCodeToken == token else { return }
                    lightGenerator.impactOccurred(intensity: 0.72)
                    lightGenerator.prepare()
                }
            }
        }
    }

    /// Extracts option index (1...5) for Ukrainian/Latin choice letters (А/Б/В/Г/Д, A/B/C/D/E)
    /// or standalone option numbers (1...5). Rejects multi-digit numbers, matching pairs (1-А 2-Б),
    /// and Ukrainian prose starting with prepositions like "В Україні" or "А також".
    static func detectOptionNumber(from rawAnswer: String) -> Int? {
        let trimmed = rawAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Reject matching-pair answers like "1-А 2-Б" or "1 — А, 2 — Б"
        let matchingPairPattern = #"(?:1[\s\-—–:\)]+[А-ЯA-Z].*2[\s\-—–:\)]+[А-ЯA-Z])"#
        if let pairRegex = try? NSRegularExpression(pattern: matchingPairPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
           pairRegex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil {
            return nil
        }

        // Strip common prefixes like "Відповідь:", "Варіант:", markdown stars/quotes
        var candidate = trimmed
        let prefixPattern = #"(?i)^(?:[\*\s«"'•\-]*(?:правильна\s+)?(?:відповідь|варіант|option|answer)[\*\s:\-—»"']*)"#
        if let regex = try? NSRegularExpression(pattern: prefixPattern) {
            let range = NSRange(candidate.startIndex..., in: candidate)
            candidate = regex.stringByReplacingMatches(in: candidate, range: range, withTemplate: "")
        }
        candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: " *•—–-:«»\"'()[]\n\t"))
        guard !candidate.isEmpty else { return nil }

        let firstLine = candidate.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? candidate
        let upper = firstLine.uppercased()

        // 1. Exact single choice letter ("Б") OR letter followed by explicit option punctuation ("Б)", "Б.", "Б — 42")
        //    Does NOT match bare prepositions followed by words like "В Україні" or "А також".
        let letterPattern = #"^([АБВГДABCDE])(?:\s*[\)\.\:\-—–]|$)"#
        if let regex = try? NSRegularExpression(pattern: letterPattern),
           let match = regex.firstMatch(in: upper, range: NSRange(upper.startIndex..., in: upper)),
           let groupRange = Range(match.range(at: 1), in: upper) {
            switch upper[groupRange] {
            case "А", "A": return 1
            case "Б", "B": return 2
            case "В", "C": return 3
            case "Г", "D": return 4
            case "Д", "E": return 5
            default: break
            }
        }

        // 2. Standalone option digit 1...5 (never matches multi-digit numbers like 42 or 1991)
        let digitPattern = #"^([1-5])(?:\s*[\)\.\:\-—–]|$)"#
        if let regex = try? NSRegularExpression(pattern: digitPattern),
           let match = regex.firstMatch(in: upper, range: NSRange(upper.startIndex..., in: upper)),
           let groupRange = Range(match.range(at: 1), in: upper),
           let digit = Int(upper[groupRange]) {
            return digit
        }

        return nil
    }
}

struct PressableScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.94
    var pressedOpacity: Double = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? pressedOpacity : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.76), value: configuration.isPressed)
    }
}
