import Foundation
import Observation
import AVFAudio
import Speech
#if canImport(AppKit)
import AppKit
#else
import AVFoundation
#endif

struct VoiceInfo: Identifiable {
    let id: String
    let name: String
    let language: String
}

@Observable
final class SpeechService {
    #if canImport(AppKit)
    private let synth = NSSpeechSynthesizer()
    #else
    private let synth = AVSpeechSynthesizer()
    #endif
    private let fileLecture = FileLectureAudio()
    private var speechTask: Task<Void, Never>?
    private var streamContinuation: AsyncStream<String>.Continuation?
    let recognizer = SpeechRecognizerController()

    /// Vrai tant que la synthèse (voix du Mac ou audio TTS) joue — la boucle
    /// vocale attend la fin avant de réécouter, pour ne pas capter sa propre voix.
    var isSpeaking: Bool {
        synth.isSpeaking || speechTask != nil || fileLecture.enCours
    }

    func frenchVoices() -> [VoiceInfo] {
        #if canImport(AppKit)
        return NSSpeechSynthesizer.availableVoices.compactMap { identifier -> VoiceInfo? in
            let attrs = NSSpeechSynthesizer.attributes(forVoice: identifier)
            let locale = (attrs[.localeIdentifier] as? String ?? "")
            guard locale.lowercased().hasPrefix("fr") else { return nil }
            let name = (attrs[.name] as? String ?? identifier.rawValue)
            return VoiceInfo(id: identifier.rawValue, name: name, language: locale)
        }
        #else
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("fr") }
            .map { VoiceInfo(id: $0.identifier, name: $0.name, language: $0.language) }
        #endif
    }

    /// Lit un texte à voix haute. Le texte (markdown du modèle) est d'abord nettoyé
    /// puis découpé en segments : la lecture démarre dès le premier segment (Voxtral)
    /// au lieu d'attendre toute la réponse, avec des pauses entre les phrases, et
    /// peut être interrompue à tout moment via stop().
    func speak(_ text: String, settings: Settings, apiKey: String?) {
        let segments = texteParlable(text)
        guard !segments.isEmpty else { return }
        arreterLaParole()
        if settings.tts == "voxtral", let key = apiKey, !key.isEmpty {
            speechTask = Task { @MainActor in
                defer {
                    if !Task.isCancelled { speechTask = nil }
                }
                do {
                    for segment in segments {
                        let data = try await APIMode.client(apiKey: key, model: settings.model)
                            .voxtralSpeech(text: segment, voiceId: settings.voxtralVoice)
                        guard !Task.isCancelled else { return }
                        fileLecture.ajouter(data)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    if fileLecture.enCours {
                        fileLecture.arreter()
                    } else {
                        speakMac(segments.joined(separator: " "), settings: settings)
                    }
                }
            }
        } else {
            speakMac(segments.joined(separator: " "), settings: settings)
        }
    }

    func speakMac(_ text: String, settings: Settings) {
        #if canImport(AppKit)
        synth.stopSpeaking()
        let voices = frenchVoices()
        let preferred = voices.first(where: { $0.name == settings.voiceName })
            ?? voices.first(where: { v in ["amelie", "audrey", "léa", "lea"].contains { v.name.lowercased().contains($0) } })
            ?? voices.first
        if let voice = preferred {
            _ = synth.setVoice(NSSpeechSynthesizer.VoiceName(rawValue: voice.id))
        }
        synth.rate = Float(175.0 * settings.rate)
        synth.startSpeaking(text)
        #else
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let avVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("fr") }
        let preferred = avVoices.first(where: { $0.name == settings.voiceName })
            ?? avVoices.first(where: { v in ["amelie", "audrey", "léa", "lea"].contains { v.name.lowercased().contains($0) } })
            ?? avVoices.first
        if let voice = preferred {
            utterance.voice = voice
        }
        utterance.rate = Float(max(0.0, min(1.0, settings.rate / 2.0)))
        utterance.pitchMultiplier = 1.0
        synth.speak(utterance)
        #endif
    }

    /// Démarre une file de synthèse progressive alimentée au fil du streaming LLM :
    /// la première phrase part en TTS dès qu'elle est reçue, sans attendre la fin du texte.
    @MainActor
    func beginStreamingSpeak(settings: Settings, apiKey: String?) {
        arreterLaParole()
        var continuation: AsyncStream<String>.Continuation?
        let flux = AsyncStream<String> { continuation = $0 }
        self.streamContinuation = continuation
        let useVoxtral = settings.tts == "voxtral" && !(apiKey ?? "").isEmpty
        speechTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    speechTask = nil
                    streamContinuation = nil
                }
            }
            for await segment in flux {
                guard !Task.isCancelled else { return }
                if useVoxtral, let key = apiKey {
                    do {
                        let data = try await APIMode.client(apiKey: key, model: settings.model)
                            .voxtralSpeech(text: segment, voiceId: settings.voxtralVoice)
                        guard !Task.isCancelled else { return }
                        fileLecture.ajouter(data)
                    } catch {
                        guard !Task.isCancelled else { return }
                        if fileLecture.enCours {
                            fileLecture.arreter()
                        } else {
                            speakMac(segment, settings: settings)
                        }
                    }
                } else {
                    while synth.isSpeaking && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                    guard !Task.isCancelled else { return }
                    speakMac(segment, settings: settings)
                }
            }
        }
    }

    @MainActor
    func enqueueStreamingSegment(_ segment: String) {
        let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        streamContinuation?.yield(trimmed)
    }

    @MainActor
    func finishStreamingSpeak() {
        streamContinuation?.finish()
        streamContinuation = nil
    }

    func stop() {
        arreterLaParole()
    }

    private func arreterLaParole() {
        streamContinuation?.finish()
        streamContinuation = nil
        speechTask?.cancel()
        speechTask = nil
        #if canImport(AppKit)
        synth.stopSpeaking()
        #else
        synth.stopSpeaking(at: .immediate)
        #endif
        fileLecture.arreter()
    }
}

/// File de lecture des segments audio Voxtral : le segment courant est joué et
/// le suivant démarre dès la fin du précédent (lecture progressive, interruptible
/// entre deux segments via arreter()).
private final class FileLectureAudio: NSObject, AVAudioPlayerDelegate {
    private var file: [Data] = []
    private var lecteur: AVAudioPlayer?

    var enCours: Bool {
        (lecteur?.isPlaying ?? false) || !file.isEmpty
    }

    func ajouter(_ data: Data) {
        file.append(data)
        lancerSiBesoin()
    }

    func arreter() {
        file = []
        lecteur?.stop()
        lecteur = nil
    }

    private func lancerSiBesoin() {
        guard !(lecteur?.isPlaying ?? false), let data = file.first else { return }
        file.removeFirst()
        lecteur = try? AVAudioPlayer(data: data)
        lecteur?.delegate = self
        lecteur?.play()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.lancerSiBesoin() }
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
    func start(requiresLocalRecognition: Bool = false) async {
        guard !isRecording else { return }
        errorMessage = ""
        let granted = await requestAuthorization()
        guard !Task.isCancelled, !isRecording else { return }
        guard granted,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR")),
              recognizer.isAvailable else {
            errorMessage = "La reconnaissance vocale n'est pas disponible sur ce Mac (autorisation ou langue fr-FR)."
            return
        }
        guard !requiresLocalRecognition || recognizer.supportsOnDeviceRecognition else {
            errorMessage = "La reconnaissance vocale française hors ligne n’est pas disponible sur cet appareil."
            return
        }
        self.recognizer = recognizer
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = requiresLocalRecognition
        self.request = request
        let node = audioEngine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            self.request = nil
            errorMessage = "Format d'entrée du micro indisponible."
            return
        }
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            if let mono = MicrophoneCapture.downmixMono(buffer) {
                request.append(mono)
            } else {
                request.append(buffer)
            }
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            node.removeTap(onBus: 0)
            self.request = nil
            errorMessage = "Micro indisponible : \(error.localizedDescription)"
            return
        }
        transcript = ""
        task = recognizer.recognitionTask(with: request) { [weak self, weak request] result, error in
            Task { @MainActor in
                // Une réponse tardive peut arriver après l'arrêt de ce tour.
                guard let self, let request, self.request === request else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.stop()
                }
            }
        }
        isRecording = true
    }

    @MainActor
    func stop() {
        guard isRecording else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false
    }
}
