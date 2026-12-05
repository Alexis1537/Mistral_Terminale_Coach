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
        let expr = min(1.55, max(0.85, expressiveness ?? settings.voxtralExpressiveness))
        if settings.tts == "voxtral", let key = apiKey, !key.isEmpty {
            let usePCMStream = APIMode.override == nil
            speechTask = Task { @MainActor in
                defer {
                    if !Task.isCancelled { speechTask = nil }
                }
                let client = APIMode.client(apiKey: key, model: settings.model)
                for segment in segments {
                    guard !Task.isCancelled else { return }
                    await self.jouerUnSegmentVoxtral(
                        segment,
                        client: client,
                        settings: settings,
                        expressiveness: expr,
                        usePCMStream: usePCMStream
                    )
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
    /// Résilient aux erreurs transitoires (retry + backoff + repli par segment sans jamais couper l'audio déjà en cours — #79).
    @MainActor
    func beginStreamingSpeak(settings: Settings, apiKey: String?, expressiveness: Double? = nil) {
        arreterLaParole()
        var continuation: AsyncStream<String>.Continuation?
        let flux = AsyncStream<String> { continuation = $0 }
        self.streamContinuation = continuation
        let useVoxtral = settings.tts == "voxtral" && !(apiKey ?? "").isEmpty
        let usePCMStream = useVoxtral && APIMode.override == nil
        let expr = min(1.55, max(0.85, expressiveness ?? settings.voxtralExpressiveness))
        speechTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    speechTask = nil
                    streamContinuation = nil
                }
            }
            let client = useVoxtral ? APIMode.client(apiKey: apiKey, model: settings.model) : nil
            for await rawSegment in flux {
                guard !Task.isCancelled else { return }
                guard let segment = preparerSegmentPourTTS(rawSegment) else { continue }
                if let client {
                    await self.jouerUnSegmentVoxtral(
                        segment,
                        client: client,
                        settings: settings,
                        expressiveness: expr,
                        usePCMStream: usePCMStream
                    )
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

    /// Joue un segment via Voxtral PCM stream avec retry doux (429 / coupure réseau) puis repli MP3 / voix Mac
    /// uniquement pour CE segment — sans JAMAIS couper les segments précédents déjà en lecture (#79).
    @MainActor
    private func jouerUnSegmentVoxtral(
        _ segment: String,
        client: CoachAPI,
        settings: Settings,
        expressiveness: Double,
        usePCMStream: Bool
    ) async {
        // Régulation douce : évite d'empiler 6 requêtes TTS simultanées si l'audio a déjà une large avance.
        while lecteurPCM.buffersEnAttente >= 12 && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        guard !Task.isCancelled else { return }

        if usePCMStream {
            let delaisRetryNs: [UInt64] = [0, 450_000_000, 1_100_000_000]
            for (tentative, delai) in delaisRetryNs.enumerated() {
                if delai > 0 {
                    try? await Task.sleep(nanoseconds: delai)
                }
                guard !Task.isCancelled else { return }
                var recuPourCeSegment = false
                do {
                    lecteurPCM.debuterFlux()
                    try await client.voxtralSpeechStream(
                        text: segment,
                        voiceId: settings.voxtralVoice,
                        expressiveness: expressiveness
                    ) { chunk in
                        await MainActor.run {
                            guard !Task.isCancelled else { return }
                            recuPourCeSegment = true
                            self.lecteurPCM.ajouterPCM(chunk)
                        }
                    }
                    if recuPourCeSegment { return }
                } catch {
                    guard !Task.isCancelled else { return }
                    // Si ce segment a déjà envoyé une partie de son audio avant une coupure réseau,
                    // on ne tue SURTOUT PAS le tampon déjà en lecture et on passe proprement au segment suivant.
                    if recuPourCeSegment { return }
                    if tentative == delaisRetryNs.count - 1 { break }
                }
            }
        }

        // Repli MP3 pour ce segment (avec 1 retry sur erreur transitoire, après fin d'un éventuel PCM en cours).
        while lecteurPCM.enCours && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        guard !Task.isCancelled else { return }

        let delaisMP3Ns: [UInt64] = [0, 500_000_000]
        for (tentative, delai) in delaisMP3Ns.enumerated() {
            if delai > 0 {
                try? await Task.sleep(nanoseconds: delai)
            }
            guard !Task.isCancelled else { return }
            do {
                let data = try await client.voxtralSpeech(
                    text: segment,
                    voiceId: settings.voxtralVoice,
                    expressiveness: expressiveness
                )
                guard !Task.isCancelled else { return }
                fileLecture.ajouter(data)
                return
            } catch {
                guard !Task.isCancelled else { return }
                if tentative == delaisMP3Ns.count - 1 {
                    // Repli ultime voix Mac uniquement après la fin de l'audio déjà en cours (pas de superposition).
                    while fileLecture.enCours && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 60_000_000)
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

/// Format détecté pour le flux PCM brut renvoyé par `/v1/audio/speech` (`response_format: "pcm"`).
/// Voxtral TTS 3 émet du **Float32 little-endian 24 kHz mono** (4 octets/échantillon).
/// Le décodeur gère aussi Int16 little-endian et un éventuel en-tête RIFF/WAVE par sécurité.
enum VoxtralPCMEncoding: Equatable {
    case float32LE
    case int16LE
}

struct VoxtralPCMDecoder {
    private(set) var detectedEncoding: VoxtralPCMEncoding?
    private var carry = Data()
    private var inspectedHeader = false

    mutating func reset() {
        carry.removeAll(keepingCapacity: true)
        detectedEncoding = nil
        inspectedHeader = false
    }

    /// Décode un morceau brut PCM en échantillons Float32 [-1, 1] alignés sans risque
    /// d'erreur de découpage aux frontières des paquets SSE.
    mutating func decode(_ rawChunk: Data) -> [Float] {
        guard !rawChunk.isEmpty || !carry.isEmpty else { return [] }
        var bytes = carry
        bytes.append(rawChunk)
        carry.removeAll(keepingCapacity: true)

        if !inspectedHeader {
            // Attend au moins 44 octets si un en-tête RIFF/WAVE arrive fragmenté,
            // ou 16 octets pour détecter de façon fiable Float32 vs Int16.
            if bytes.count >= 4, bytes[bytes.startIndex] == 0x52, bytes[bytes.index(bytes.startIndex, offsetBy: 1)] == 0x49 {
                guard bytes.count >= 44 else {
                    carry = bytes
                    return []
                }
                if Self.isWaveHeader(bytes) {
                    let audioFormat = UInt16(bytes[20]) | (UInt16(bytes[21]) << 8)
                    detectedEncoding = (audioFormat == 1) ? .int16LE : .float32LE
                    bytes = Data(bytes.dropFirst(44))
                }
                inspectedHeader = true
            } else if bytes.count >= 16 {
                detectedEncoding = Self.detectEncoding(bytes)
                inspectedHeader = true
            } else {
                carry = bytes
                return []
            }
        }

        let encoding = detectedEncoding ?? .float32LE
        switch encoding {
        case .float32LE:
            let remainder = bytes.count % 4
            let usableCount = bytes.count - remainder
            if remainder > 0 {
                carry = Data(bytes.suffix(remainder))
            }
            let sampleCount = usableCount / 4
            guard sampleCount > 0 else { return [] }
            var samples = [Float]()
            samples.reserveCapacity(sampleCount)
            bytes.withUnsafeBytes { raw in
                for i in 0..<sampleCount {
                    let o = i * 4
                    let bits = UInt32(raw[o])
                        | (UInt32(raw[o + 1]) << 8)
                        | (UInt32(raw[o + 2]) << 16)
                        | (UInt32(raw[o + 3]) << 24)
                    let value = Float(bitPattern: bits)
                    if value.isFinite {
                        samples.append(max(-1.0, min(1.0, value)))
                    } else {
                        samples.append(0)
                    }
                }
            }
            return samples

        case .int16LE:
            let remainder = bytes.count % 2
            let usableCount = bytes.count - remainder
            if remainder > 0 {
                carry = Data(bytes.suffix(remainder))
            }
            let sampleCount = usableCount / 2
            guard sampleCount > 0 else { return [] }
            var samples = [Float]()
            samples.reserveCapacity(sampleCount)
            bytes.withUnsafeBytes { raw in
                for i in 0..<sampleCount {
                    let o = i * 2
                    let bits = UInt16(raw[o]) | (UInt16(raw[o + 1]) << 8)
                    let signed = Int16(bitPattern: bits)
                    samples.append(max(-1.0, min(1.0, Float(signed) / 32768.0)))
                }
            }
            return samples
        }
    }

    private static func isWaveHeader(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let riff = data[0] == 0x52 && data[1] == 0x49 && data[2] == 0x46 && data[3] == 0x46
        let wave = data[8] == 0x57 && data[9] == 0x41 && data[10] == 0x56 && data[11] == 0x45
        return riff && wave
    }

    /// Détecte si un flux PCM brut est en Float32 LE (standard Voxtral TTS 3) ou Int16 LE :
    /// en Float32 speech, tous les échantillons sont finis dans [-2.0, 2.0] et non-subnormaux ;
    /// un flux Int16 interprété comme Float32 produit immédiatement des valeurs hors plage, NaN ou subnormales.
    static func detectEncoding(_ data: Data) -> VoxtralPCMEncoding {
        let frameCount = min(data.count / 4, 128)
        guard frameCount >= 4 else { return .float32LE }
        var invalidFloatCount = 0
        var subnormalNonZeroCount = 0
        var normalFloatCount = 0
        data.withUnsafeBytes { raw in
            for i in 0..<frameCount {
                let o = i * 4
                let bits = UInt32(raw[o])
                    | (UInt32(raw[o + 1]) << 8)
                    | (UInt32(raw[o + 2]) << 16)
                    | (UInt32(raw[o + 3]) << 24)
                let v = Float(bitPattern: bits)
                if !v.isFinite || abs(v) > 2.0 {
                    invalidFloatCount += 1
                } else if v != 0 && v.isSubnormal {
                    subnormalNonZeroCount += 1
                } else if v != 0 {
                    normalFloatCount += 1
                }
            }
        }
        if invalidFloatCount > 0 || (subnormalNonZeroCount > normalFloatCount && subnormalNonZeroCount > 0) {
            return .int16LE
        }
        return .float32LE
    }
}

/// Lecteur PCM 24 kHz mono en streaming continu via AVAudioEngine + AVAudioPlayerNode :
/// démarre dès le premier paquet SSE Voxtral (Float32 LE 24 kHz), attend la lecture réelle
/// (`.dataPlayedBack`), survit aux changements de périphérique CoreAudio (`AVAudioEngineConfigurationChange`),
/// et s'arrête instantanément sans jamais désynchroniser le compteur de buffers (#79).
private final class LecteurPCMStream {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private var estConnecte = false
    private var pendingBuffers = 0
    private var generation = 0
    private var decoder = VoxtralPCMDecoder()
    private var configObserver: NSObjectProtocol?

    init() {
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.estConnecte, self.pendingBuffers > 0 else { return }
            self.redemarrerMoteurSiBesoin()
        }
    }

    deinit {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
    }

    var enCours: Bool {
        pendingBuffers > 0
    }

    var buffersEnAttente: Int {
        pendingBuffers
    }

    func debuterFlux() {
        decoder.reset()
    }

    private func redemarrerMoteurSiBesoin() {
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                engine.stop()
                engine.reset()
                engine.connect(playerNode, to: engine.mainMixerNode, format: format)
                try? engine.start()
            }
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    func ajouterPCM(_ rawChunk: Data) {
        let samples = decoder.decode(rawChunk)
        let sampleCount = samples.count
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)),
              let dest = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)

        samples.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            dest.update(from: base, count: sampleCount)
        }

        if !estConnecte {
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            estConnecte = true
        }
        redemarrerMoteurSiBesoin()

        let currentGen = generation
        pendingBuffers += 1
        // `.dataPlayedBack` garantit que `isSpeaking` ne retombe à false qu'une fois les derniers
        // mots effectivement sortis des haut-parleurs (évite la coupure de fin de phrase — #79).
        playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == currentGen else { return }
                self.pendingBuffers = max(0, self.pendingBuffers - 1)
            }
        }
    }

    func arreter() {
        generation &+= 1
        decoder.reset()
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
