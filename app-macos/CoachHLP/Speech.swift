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
    private let lecteurPCM = LecteurPCMStream()
    private var speechTask: Task<Void, Never>?
    private var streamContinuation: AsyncStream<String>.Continuation?
    let recognizer = SpeechRecognizerController()

    /// Vrai tant que la synthèse (voix du Mac ou audio TTS) joue — la boucle
    /// vocale attend la fin avant de réécouter, pour ne pas capter sa propre voix.
    var isSpeaking: Bool {
        synth.isSpeaking || speechTask != nil || fileLecture.enCours || lecteurPCM.enCours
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
    /// puis découpé en segments : en mode Voxtral réel, le flux PCM 24 kHz démarre
    /// dès le premier chunk SSE (latence minimale, sans coupure), avec expressivité calibrée
    /// et repli automatique sur MP3 / voix du Mac en cas d'erreur.
    func speak(_ text: String, settings: Settings, apiKey: String?, expressiveness: Double? = nil) {
        let segments = texteParlable(text)
        guard !segments.isEmpty else { return }
        arreterLaParole()
        let expr = expressiveness ?? settings.voxtralExpressiveness
        if settings.tts == "voxtral", let key = apiKey, !key.isEmpty {
            let usePCMStream = APIMode.override == nil
            speechTask = Task { @MainActor in
                defer {
                    if !Task.isCancelled { speechTask = nil }
                }
                let client = APIMode.client(apiKey: key, model: settings.model)
                if usePCMStream {
                    var recuAudio = false
                    do {
                        for segment in segments {
                            guard !Task.isCancelled else { return }
                            try await client.voxtralSpeechStream(
                                text: segment,
                                voiceId: settings.voxtralVoice,
                                expressiveness: expr
                            ) { chunk in
                                await MainActor.run {
                                    guard !Task.isCancelled else { return }
                                    recuAudio = true
                                    self.lecteurPCM.ajouterPCM(chunk)
                                }
                            }
                        }
                        if recuAudio { return }
                    } catch {
                        guard !Task.isCancelled else { return }
                        if recuAudio {
                            lecteurPCM.arreter()
                            return
                        }
                        // Repli silencieux sur l'endpoint MP3 puis voix Mac si le streaming échoue avant tout son.
                    }
                }
                do {
                    // Télécharge le segment 0 d'abord (évite tout appel inutile si stop() arrive pendant le 1er segment),
                    // puis précharge N+1 en parallèle pendant que N joue.
                    var nextTask: Task<Data, Error>?
                    for idx in segments.indices {
                        guard !Task.isCancelled else {
                            nextTask?.cancel()
                            return
                        }
                        let data: Data
                        if let prefetched = nextTask {
                            nextTask = nil
                            data = try await prefetched.value
                        } else {
                            data = try await client.voxtralSpeech(text: segments[idx], voiceId: settings.voxtralVoice, expressiveness: expr)
                        }
                        guard !Task.isCancelled else { return }
                        fileLecture.ajouter(data)
                        if idx + 1 < segments.count {
                            let segSuivant = segments[idx + 1]
                            nextTask = Task {
                                try await client.voxtralSpeech(text: segSuivant, voiceId: settings.voxtralVoice, expressiveness: expr)
                            }
                        }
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
    func beginStreamingSpeak(settings: Settings, apiKey: String?, expressiveness: Double? = nil) {
        arreterLaParole()
        var continuation: AsyncStream<String>.Continuation?
        let flux = AsyncStream<String> { continuation = $0 }
        self.streamContinuation = continuation
        let useVoxtral = settings.tts == "voxtral" && !(apiKey ?? "").isEmpty
        let usePCMStream = useVoxtral && APIMode.override == nil
        let expr = expressiveness ?? settings.voxtralExpressiveness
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
                    let client = APIMode.client(apiKey: key, model: settings.model)
                    if usePCMStream {
                        var recuAudio = false
                        do {
                            try await client.voxtralSpeechStream(
                                text: segment,
                                voiceId: settings.voxtralVoice,
                                expressiveness: expr
                            ) { chunk in
                                await MainActor.run {
                                    guard !Task.isCancelled else { return }
                                    recuAudio = true
                                    self.lecteurPCM.ajouterPCM(chunk)
                                }
                            }
                            if recuAudio { continue }
                        } catch {
                            guard !Task.isCancelled else { return }
                            if recuAudio {
                                lecteurPCM.arreter()
                                return
                            }
                        }
                    }
                    do {
                        let data = try await client.voxtralSpeech(
                            text: segment,
                            voiceId: settings.voxtralVoice,
                            expressiveness: expr
                        )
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
        lecteurPCM.arreter()
    }
}

/// Lecteur PCM 24 kHz mono en streaming continu via AVAudioEngine + AVAudioPlayerNode :
/// démarre dès le premier paquet SSE Voxtral, enchaîne sans coupure et s'arrête instantanément.
private final class LecteurPCMStream {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private var estConnecte = false
    private var pendingBuffers = 0
    private var octetEnAttente: UInt8?

    var enCours: Bool {
        pendingBuffers > 0
    }

    func ajouterPCM(_ rawChunk: Data) {
        var bytes = rawChunk
        if let carry = octetEnAttente {
            var combined = Data([carry])
            combined.append(bytes)
            bytes = combined
            octetEnAttente = nil
        }
        if bytes.count % 2 == 1 {
            octetEnAttente = bytes.removeLast()
        }
        let sampleCount = bytes.count / 2
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)),
              let dest = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)

        bytes.withUnsafeBytes { ptr in
            let int16Ptr = ptr.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                dest[i] = Float(Int16(littleEndian: int16Ptr[i])) / 32768.0
            }
        }

        if !estConnecte {
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            estConnecte = true
        }
        if !engine.isRunning {
            try? engine.start()
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }

        pendingBuffers += 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingBuffers = max(0, self.pendingBuffers - 1)
            }
        }
    }

    func arreter() {
        octetEnAttente = nil
        pendingBuffers = 0
        playerNode.stop()
        if engine.isRunning {
            engine.stop()
        }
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
