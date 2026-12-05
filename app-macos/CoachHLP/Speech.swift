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
    /// puis découpé en segments : en mode Voxtral, chaque segment est téléchargé en MP3
    /// séquentiel HTTP/2 (~66 Ko, ~1,3 s — ~5× plus rapide que la lecture), décodé hors
    /// MainActor en PCM Float32 24 kHz mono puis enchaîné sans coupure dans AVAudioEngine (#82).
    private enum SegmentAudioResult {
        case pcm([Float])
        case mp3(Data)
        case macFallback(String)
        case cancelled
    }

    func speak(_ text: String, settings: Settings, apiKey: String?, expressiveness: Double? = nil) {
        let segments = texteParlable(text)
        guard !segments.isEmpty else { return }
        arreterLaParole()
        let expr = min(1.55, max(0.85, expressiveness ?? settings.voxtralExpressiveness))
        if settings.tts == "voxtral", let key = apiKey, !key.isEmpty {
            speechTask = Task { @MainActor in
                defer {
                    if !Task.isCancelled { speechTask = nil }
                }
                let client = APIMode.client(apiKey: key, model: settings.model)
                await self.executerFileVoxtralSequentielle(
                    segments: segments,
                    client: client,
                    settings: settings,
                    expressiveness: expr
                )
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
    /// téléchargement MP3 séquentiel HTTP/2 (~66 Ko, ~1,3 s/segment, zéro contention parallèle
    /// et zéro gel SSE PCM côté Mistral), décodé hors `@MainActor` en PCM Float32 24 kHz mono
    /// puis empilé dans la file `AVAudioEngine` pendant que les segments précédents jouent (#82).
    @MainActor
    func beginStreamingSpeak(settings: Settings, apiKey: String?, expressiveness: Double? = nil) {
        arreterLaParole()
        var continuation: AsyncStream<String>.Continuation?
        let flux = AsyncStream<String> { continuation = $0 }
        self.streamContinuation = continuation
        let useVoxtral = settings.tts == "voxtral" && !(apiKey ?? "").isEmpty
        let expr = min(1.55, max(0.85, expressiveness ?? settings.voxtralExpressiveness))
        speechTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    speechTask = nil
                    streamContinuation = nil
                }
            }
            let client = useVoxtral ? APIMode.client(apiKey: apiKey, model: settings.model) : nil
            if let client {
                let voiceId = settings.voxtralVoice
                for await rawSegment in flux {
                    guard !Task.isCancelled else { return }
                    guard let segment = preparerSegmentPourTTS(rawSegment) else { continue }
                    let result = await Task.detached(priority: .userInitiated) {
                        await Self.telechargerSegmentMP3(
                            segment,
                            client: client,
                            voiceId: voiceId,
                            expressiveness: expr
                        )
                    }.value
                    guard !Task.isCancelled else { return }
                    await self.jouerResultatSegment(result, settings: settings)
                }
            } else {
                for await rawSegment in flux {
                    guard !Task.isCancelled else { return }
                    guard let segment = preparerSegmentPourTTS(rawSegment) else { continue }
                    while synth.isSpeaking && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                    guard !Task.isCancelled else { return }
                    speakMac(segment, settings: settings)
                }
            }
        }
    }

    /// Exécute une liste connue de segments (`speak()`) en préchargement séquentiel HTTP/2 MP3 :
    /// chaque segment est téléchargé (~1,3 s), décodé en PCM Float32 hors `@MainActor` et empilé
    /// immédiatement dans `AVAudioEngine` sans bloquer sur la lecture du segment précédent (#82).
    @MainActor
    private func executerFileVoxtralSequentielle(
        segments: [String],
        client: CoachAPI,
        settings: Settings,
        expressiveness: Double
    ) async {
        let voiceId = settings.voxtralVoice
        for segment in segments {
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated) {
                await Self.telechargerSegmentMP3(
                    segment,
                    client: client,
                    voiceId: voiceId,
                    expressiveness: expressiveness
                )
            }.value
            guard !Task.isCancelled else { return }
            await jouerResultatSegment(result, settings: settings)
        }
    }

    /// Télécharge un segment ENTIER en MP3 (HTTP/2 non-streaming, ~14× plus léger et sans gels SSE
    /// ni coupures `-1017` — #82), le décode hors `@MainActor` en PCM Float32 24 kHz mono pour
    /// un enchaînement sans aucune coupure dans `AVAudioEngine` (repli `AVAudioPlayer` puis voix Mac).
    private static func telechargerSegmentMP3(
        _ segment: String,
        client: CoachAPI,
        voiceId: String,
        expressiveness: Double
    ) async -> SegmentAudioResult {
        let delaisRetryNs: [UInt64] = [0, 350_000_000, 900_000_000]
        for (tentative, delai) in delaisRetryNs.enumerated() {
            if delai > 0 { try? await Task.sleep(nanoseconds: delai) }
            guard !Task.isCancelled else { return .cancelled }
            do {
                let data = try await client.voxtralSpeech(
                    text: segment,
                    voiceId: voiceId,
                    expressiveness: expressiveness
                )
                guard !Task.isCancelled else { return .cancelled }
                if !data.isEmpty {
                    if let samples = LecteurPCMStream.decoderAudioEnPCM24kMono(data), !samples.isEmpty {
                        return .pcm(samples)
                    }
                    return .mp3(data)
                }
            } catch {
                guard !Task.isCancelled else { return .cancelled }
                if tentative == delaisRetryNs.count - 1 {
                    return .macFallback(segment)
                }
            }
        }
        return .macFallback(segment)
    }

    @MainActor
    private func jouerResultatSegment(_ result: SegmentAudioResult, settings: Settings) async {
        switch result {
        case .cancelled:
            return
        case .pcm(let samples):
            lecteurPCM.ajouterSegmentComplet(samples)
        case .mp3(let data):
            while lecteurPCM.enCours && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            guard !Task.isCancelled else { return }
            fileLecture.ajouter(data)
        case .macFallback(let text):
            while (lecteurPCM.enCours || fileLecture.enCours || synth.isSpeaking) && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            guard !Task.isCancelled else { return }
            speakMac(text, settings: settings)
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

    /// Exposé pour les tests unitaires (#82) : décode un conteneur MP3/WAV en Float32 24 kHz mono.
    static func decodeAudioToPCM24kMono(_ data: Data) -> [Float]? {
        LecteurPCMStream.decoderAudioEnPCM24kMono(data)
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
    /// ne bascule vers Int16 LE que si de vrais échantillons hors plage Float32 (`> 2.0` ou NaN/Inf)
    /// sont observés — un silence initial Float32 subnormal ne peut plus jamais corrompre un segment (#81).
    static func detectEncoding(_ data: Data) -> VoxtralPCMEncoding {
        let frameCount = min(data.count / 4, 128)
        guard frameCount >= 4 else { return .float32LE }
        var invalidFloatCount = 0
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
                }
            }
        }
        return invalidFloatCount > 0 ? .int16LE : .float32LE
    }
}

/// Lecteur PCM 24 kHz mono avec tampon anti-gigue (pré-remplissage 320 ms + blocs lisses 160 ms),
/// décodage MP3/WAV contigu hors `@MainActor`, `.dataPlayedBack` et reprise CoreAudio (`AVAudioEngineConfigurationChange`) (#79 / #81 / #82).
private final class LecteurPCMStream {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private var estConnecte = false
    private var pendingBuffers = 0
    private var generation = 0
    private var configObserver: NSObjectProtocol?

    /// Pré-tampon anti-gigue (320 ms à 24 kHz) avant de lancer `playerNode.play()`,
    /// puis envoi par blocs lisses de 160 ms pour absorber le jitter SSE sans sous-alimentation (#81).
    private let preRollSamples = 7_680
    private let chunkSamples = 3_840
    private var stagingSamples: [Float] = []
    private var playbackStartedForTurn = false

    init() {
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.estConnecte, self.pendingBuffers > 0 else { return }
            self.redemarrerMoteurSiBesoin(demarrerLecture: self.playbackStartedForTurn)
        }
    }

    deinit {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
    }

    var enCours: Bool {
        pendingBuffers > 0 || !stagingSamples.isEmpty
    }

    var buffersEnAttente: Int {
        pendingBuffers
    }

    private func redemarrerMoteurSiBesoin(demarrerLecture: Bool) {
        if !estConnecte {
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            estConnecte = true
        }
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
        if demarrerLecture && !playerNode.isPlaying {
            playerNode.play()
        }
    }

    /// Reçoit des échantillons Float32 du 1er segment en streaming : accumule 320 ms avant de
    /// démarrer la lecture, puis planifie par blocs réguliers de 160 ms (#81).
    func ajouterEchantillons(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        stagingSamples.append(contentsOf: samples)

        if !playbackStartedForTurn {
            guard stagingSamples.count >= preRollSamples else { return }
            let toSchedule = stagingSamples
            stagingSamples.removeAll(keepingCapacity: true)
            playbackStartedForTurn = true
            planifierBloc(toSchedule, demarrerLecture: true)
        } else if stagingSamples.count >= chunkSamples {
            let toSchedule = stagingSamples
            stagingSamples.removeAll(keepingCapacity: true)
            planifierBloc(toSchedule, demarrerLecture: true)
        }
    }

    /// Vide le reste du pré-tampon en fin de 1er segment (assure la lecture même sur une phrase très courte).
    func terminerSegment() {
        guard !stagingSamples.isEmpty else { return }
        let toSchedule = stagingSamples
        stagingSamples.removeAll(keepingCapacity: true)
        playbackStartedForTurn = true
        planifierBloc(toSchedule, demarrerLecture: true)
    }

    /// Planifie un segment préchargé ENTIER en un seul bloc PCM contigu : aucune micro-coupure possible (#81).
    func ajouterSegmentComplet(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        if !stagingSamples.isEmpty {
            let residual = stagingSamples
            stagingSamples.removeAll(keepingCapacity: true)
            playbackStartedForTurn = true
            planifierBloc(residual, demarrerLecture: true)
        }
        playbackStartedForTurn = true
        planifierBloc(samples, demarrerLecture: true)
    }

    /// Décode un conteneur audio (MP3/WAV/M4A renvoyé par Voxtral) hors `@MainActor` en
    /// échantillons PCM Float32 24 kHz mono prêts pour un enchaînement sans coupure dans `AVAudioEngine` (#82).
    static func decoderAudioEnPCM24kMono(_ data: Data) -> [Float]? {
        guard data.count >= 64 else { return nil }
        let isWav = data.count >= 12
            && data[data.startIndex] == 0x52
            && data[data.index(data.startIndex, offsetBy: 1)] == 0x49
            && data[data.index(data.startIndex, offsetBy: 2)] == 0x46
            && data[data.index(data.startIndex, offsetBy: 3)] == 0x46
        let ext = isWav ? "wav" : "mp3"
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("coachhlp-tts-\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: tempURL, options: .atomic)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let file = try? AVAudioFile(forReading: tempURL),
              let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false) else {
            return nil
        }

        let srcFormat = file.processingFormat
        let isAlreadyTarget = abs(srcFormat.sampleRate - 24_000) < 1.0
            && srcFormat.channelCount == 1
            && srcFormat.commonFormat == .pcmFormatFloat32
            && !srcFormat.isInterleaved

        let readChunkFrames: AVAudioFrameCount = 16_384
        var output: [Float] = []
        if file.length > 0 {
            let estimated = Int(Double(file.length) * (24_000.0 / max(1.0, srcFormat.sampleRate)))
            output.reserveCapacity(max(estimated, 4_096))
        }

        if isAlreadyTarget {
            guard let buf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: readChunkFrames) else { return nil }
            while true {
                do {
                    try file.read(into: buf, frameCount: readChunkFrames)
                } catch {
                    break
                }
                let n = Int(buf.frameLength)
                if n == 0 { break }
                if let ptr = buf.floatChannelData?[0] {
                    for i in 0..<n {
                        let v = ptr[i]
                        output.append(v.isFinite ? max(-1.0, min(1.0, v)) : 0)
                    }
                }
            }
            return output.isEmpty ? nil : output
        }

        guard let converter = AVAudioConverter(from: srcFormat, to: targetFormat),
              let srcBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: readChunkFrames),
              let dstBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: readChunkFrames) else {
            return nil
        }

        var reachedEOF = false
        while true {
            var convError: NSError?
            let status = converter.convert(to: dstBuf, error: &convError) { _, outStatus in
                if reachedEOF {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try file.read(into: srcBuf, frameCount: readChunkFrames)
                    if srcBuf.frameLength == 0 {
                        reachedEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return srcBuf
                } catch {
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            let n = Int(dstBuf.frameLength)
            if n > 0, let ptr = dstBuf.floatChannelData?[0] {
                for i in 0..<n {
                    let v = ptr[i]
                    output.append(v.isFinite ? max(-1.0, min(1.0, v)) : 0)
                }
            }
            if status == .endOfStream || status == .error || (reachedEOF && n == 0) {
                break
            }
        }
        return output.isEmpty ? nil : output
    }

    private func planifierBloc(_ samples: [Float], demarrerLecture: Bool) {
        let sampleCount = samples.count
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)),
              let dest = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)

        samples.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            dest.update(from: base, count: sampleCount)
        }

        // Démarre d'abord le moteur, planifie le buffer, puis lance playerNode.play() afin que
        // le tout premier cycle CoreAudio dispose déjà d'échantillons valides (zéro clic/trou initial — #82).
        redemarrerMoteurSiBesoin(demarrerLecture: false)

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
        if demarrerLecture && !playerNode.isPlaying {
            playerNode.play()
        }
    }

    func arreter() {
        generation &+= 1
        stagingSamples.removeAll(keepingCapacity: true)
        playbackStartedForTurn = false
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
