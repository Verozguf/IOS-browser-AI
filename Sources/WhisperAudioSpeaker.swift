import AVFoundation
import Foundation

/// Ultra-safe TTS speaker that ONLY speaks when headphones / AirPods / Bluetooth audio
/// are actively connected. Strictly refuses built-in phone speakers and stops immediately
/// if headphones disconnect mid-sentence.
final class WhisperAudioSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = WhisperAudioSpeaker()

    @Published private(set) var isHeadphonesConnected: Bool = false

    private let synthesizer = AVSpeechSynthesizer()
    private static let allowedHeadphonePorts: Set<AVAudioSession.Port> = [
        .bluetoothA2DP,
        .bluetoothHFP,
        .bluetoothLE,
        .headphones,
        .usbAudio
    ]

    private override init() {
        super.init()
        synthesizer.delegate = self
        refreshAudioRoute()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func refreshAudioRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let connected = !outputs.isEmpty && outputs.allSatisfy { Self.allowedHeadphonePorts.contains($0.portType) }
        DispatchQueue.main.async {
            self.isHeadphonesConnected = connected
            if !connected && self.synthesizer.isSpeaking {
                self.synthesizer.stopSpeaking(at: .immediate)
                self.deactivateSessionQuietly()
            }
        }
    }

    /// Returns true if speech started in headphones; false if blocked (no headphones connected).
    @discardableResult
    func speak(_ rawText: String, volume: Double) -> Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let safeRoute = !outputs.isEmpty && outputs.allSatisfy { Self.allowedHeadphonePorts.contains($0.portType) }
        DispatchQueue.main.async {
            self.isHeadphonesConnected = safeRoute
        }
        guard safeRoute else {
            stop()
            return false
        }

        let cleaned = Self.sanitizeForSpeech(rawText)
        guard !cleaned.isEmpty else { return false }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers, .duckOthers])
            try session.setActive(true, options: [])
        } catch {
            return false
        }

        // Re-verify output route after activating audio session (never leak to speaker)
        let activeOutputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard !activeOutputs.isEmpty && activeOutputs.allSatisfy({ Self.allowedHeadphonePorts.contains($0.portType) }) else {
            stop()
            return false
        }

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = AVSpeechSynthesisVoice(language: "uk-UA") ?? AVSpeechSynthesisVoice(language: "ru-RU")
        utterance.rate = 0.50
        utterance.volume = Float(min(max(volume, 0.10), 1.0))
        utterance.preUtteranceDelay = 0.05

        DispatchQueue.main.async {
            if self.synthesizer.isSpeaking {
                self.synthesizer.stopSpeaking(at: .immediate)
            }
            self.synthesizer.speak(utterance)
        }
        return true
    }

    func stop() {
        DispatchQueue.main.async {
            if self.synthesizer.isSpeaking {
                self.synthesizer.stopSpeaking(at: .immediate)
            }
            self.deactivateSessionQuietly()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        deactivateSessionQuietly()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        deactivateSessionQuietly()
    }

    private func deactivateSessionQuietly() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        refreshAudioRoute()
    }

    private static func sanitizeForSpeech(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "\n", with: ". ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard stripped.count > 140 else { return stripped }
        return String(stripped.prefix(140))
    }
}
