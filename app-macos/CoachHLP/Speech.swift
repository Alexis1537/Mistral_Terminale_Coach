import Foundation
import Observation
import AVFoundation
import Speech

@Observable
final class SpeechService {
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    let recognizer = SpeechRecognizerController()

    func frenchVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("fr") }
    }

    func speak(_ text: String, settings: Settings, apiKey: String?) {
        if settings.tts == "voxtral", let key = apiKey, !key.isEmpty {
            Task {
                do {
                    let data = try await MistralClient(apiKey: key, model: settings.model)
                        .voxtralSpeech(text: text, voiceId: settings.voxtralVoice)
                    await MainActor.run {
                        player = try? AVAudioPlayer(data: data)
                        player?.play()
                    }
                } catch {
                    await MainActor.run {
                        speakMac(text, settings: settings)
                    }
                }
            }
        } else {
            speakMac(text, settings: settings)
        }
    }

    func speakMac(_ text: String, settings: Settings) {
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechSynthesisUtterance(string: text)
        let voices = frenchVoices()
        let preferred = voices.first(where: { $0.name == settings.voiceName })
            ?? voices.first(where: { ["amelie", "audrey", "léa", "lea"].contains { $0.name.lowercased().contains($0) } })
            ?? voices.first
        if let voice = preferred {
            utterance.voice = voice
        }
        utterance.language = "fr-FR"
        utterance.rate = Float(max(0.0, min(1.0, settings.rate / 2.0)))
        utterance.pitchMultiplier = 1.0
        synth.speak(utterance)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        player?.stop()
    }
}

@Observable
final class SpeechRecognizerController {
    var transcript: String = ""
    var isRecording = false
    var errorMessage: String = ""

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()

    func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    @MainActor
    func start() async {
        guard !isRecording else { return }
        errorMessage = ""
        let granted = await requestAuthorization()
        guard granted,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR")),
              recognizer.isAvailable else {
            errorMessage = "La reconnaissance vocale n'est pas disponible sur ce Mac (autorisation ou langue fr-FR)."
            return
        }
        self.recognizer = recognizer
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request
        let node = audioEngine.inputNode
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            errorMessage = "Micro indisponible : \(error.localizedDescription)"
            return
        }
        transcript = ""
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                Task { @MainActor in
                    self.transcript = result.bestTranscription.formattedString
                }
            }
            if error != nil || (result?.isFinal ?? false) {
                Task { @MainActor in
                    self.stop()
                }
            }
        }
        isRecording = true
    }

    @MainActor
    func stop() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false
    }
}
