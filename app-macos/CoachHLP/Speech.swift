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
    private enum SegmentAudioResult {
        case pcm([Float])
        case mp3(Data)
        case macFallback(String)
        case alreadyStreamed
    }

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
                await self.executerFileVoxtralPipelined(
                    segments: segments,
                    client: client,
                    settings: settings,
                    expressiveness: expr,
                    usePCMStream: usePCMStream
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
    /// - Segment 1 : streaming PCM avec tampon anti-gigue (320 ms) pour démarrer vite sans micro-coupure ;
    /// - Segments suivants : préchargés EN PARALLÈLE (max 2 en vol) en blocs PCM contigus complets
    ///   pendant que le segment courant joue — impossible de couper en plein milieu d'une phrase même si Mistral ralentit (#81).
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
            if let client {
                var aDejaDemarre = false
                var prefetchQueue: [Task<SegmentAudioResult, Never>] = []

                // Tâche de lecture ordonnée qui consomme les segments préchargés dès qu'ils sont prêts.
                var playContinuation: AsyncStream<Task<SegmentAudioResult, Never>>.Continuation?
                let playFlux = AsyncStream<Task<SegmentAudioResult, Never>> { playContinuation = $0 }

                let playerTask = Task { @MainActor in
                    for await fetchTask in playFlux {
                        guard !Task.isCancelled else {
                            fetchTask.cancel()
                            return
                        }
                        let result = await fetchTask.value
                        guard !Task.isCancelled else { return }
                        await self.jouerResultatSegment(result, settings: settings)
                    }
                }
                defer {
                    playContinuation?.finish()
                    for t in prefetchQueue { t.cancel() }
                    playerTask.cancel()
                }

                for await rawSegment in flux {
                    guard !Task.isCancelled else { return }
                    guard let segment = preparerSegmentPourTTS(rawSegment) else { continue }
                    if !aDejaDemarre {
                        aDejaDemarre = true
                        // 1er segment : streaming PCM direct avec pré-tampon anti-gigue 320 ms (latence minimale).
                        let firstTask = Task { @MainActor in
                            await self.streamerPremierSegmentVoxtral(
                                segment,
                                client: client,
                                settings: settings,
                                expressiveness: expr,
                                usePCMStream: usePCMStream
                            )
                        }
                        playContinuation?.yield(firstTask)
                        _ = await firstTask.value
                    } else {
                        // Limite douce à 2 requêtes TTS en parallèle pour ne pas saturer Mistral (HTTP 429).
                        while prefetchQueue.count >= 2 && !Task.isCancelled {
                            let oldest = prefetchQueue.removeFirst()
                            _ = await oldest.value
                        }
                        guard !Task.isCancelled else { return }
                        let voiceId = settings.voxtralVoice
                        let fetchTask = Task.detached(priority: .userInitiated) {
                            await Self.telechargerSegmentComplet(
                                segment,
                                client: client,
                                voiceId: voiceId,
                                expressiveness: expr,
                                usePCMStream: usePCMStream
                            )
                        }
                        prefetchQueue.append(fetchTask)
                        playContinuation?.yield(fetchTask)
                    }
                }
                playContinuation?.finish()
                await playerTask.value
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

    /// Exécute une liste connue de segments (`speak()`) avec streaming anti-gigue sur le 1er
    /// et préchargement en parallèle (fenêtre de 2) en blocs PCM contigus sur les suivants (#81).
    @MainActor
    private func executerFileVoxtralPipelined(
        segments: [String],
        client: CoachAPI,
        settings: Settings,
        expressiveness: Double,
        usePCMStream: Bool
    ) async {
        guard let first = segments.first else { return }
        let voiceId = settings.voxtralVoice

        // Lance le préchargement du segment 2 pendant que le segment 1 démarre !
        var pending: [(Int, Task<SegmentAudioResult, Never>)] = []
        var nextToStart = 1
        func topUpPrefetch() {
            while pending.count < 2 && nextToStart < segments.count && !Task.isCancelled {
                let idx = nextToStart
                let seg = segments[idx]
                nextToStart += 1
                let task = Task.detached(priority: .userInitiated) {
                    await Self.telechargerSegmentComplet(
                        seg,
                        client: client,
                        voiceId: voiceId,
                        expressiveness: expressiveness,
                        usePCMStream: usePCMStream
                    )
                }
                pending.append((idx, task))
            }
        }
        defer {
            for (_, t) in pending { t.cancel() }
        }

        // Segment 0 d'abord (évite tout appel inutile si stop() arrive pendant le 1er segment),
        // puis préchargement en parallèle (fenêtre de 2) pendant que le segment 0 joue ses 3–5 secondes !
        let firstRes = await streamerPremierSegmentVoxtral(
            first,
            client: client,
            settings: settings,
            expressiveness: expressiveness,
            usePCMStream: usePCMStream
        )
        guard !Task.isCancelled else { return }
        await jouerResultatSegment(firstRes, settings: settings)
        guard !Task.isCancelled else { return }
        topUpPrefetch()

        while !pending.isEmpty && !Task.isCancelled {
            let (_, task) = pending.removeFirst()
            topUpPrefetch()
            let res = await task.value
            guard !Task.isCancelled else { return }
            await jouerResultatSegment(res, settings: settings)
        }
    }

    /// 1er segment : streaming SSE PCM décodé hors `@MainActor` + pré-tampon anti-gigue 320 ms
    /// dans `LecteurPCMStream` (démarre vite tout en absorbant le jitter réseau — #81).
    @MainActor
    private func streamerPremierSegmentVoxtral(
        _ segment: String,
        client: CoachAPI,
        settings: Settings,
        expressiveness: Double,
        usePCMStream: Bool
    ) async -> SegmentAudioResult {
        if usePCMStream {
            let delaisRetryNs: [UInt64] = [0, 450_000_000, 1_100_000_000]
            for (tentative, delai) in delaisRetryNs.enumerated() {
                if delai > 0 { try? await Task.sleep(nanoseconds: delai) }
                guard !Task.isCancelled else { return .alreadyStreamed }
                let box = PCMDecodeBox()
                do {
                    try await client.voxtralSpeechStream(
                        text: segment,
                        voiceId: settings.voxtralVoice,
                        expressiveness: expressiveness
                    ) { chunk in
                        // Décodage PCM hors `@MainActor` : SwiftUI ne peut pas bloquer le flux audio.
                        let samples = box.decode(chunk)
                        guard !samples.isEmpty else { return }
                        await MainActor.run {
                            guard !Task.isCancelled else { return }
                            self.lecteurPCM.ajouterEchantillons(samples)
                        }
                    }
                    if box.hasProducedAudio {
                        self.lecteurPCM.terminerSegment()
                        return .alreadyStreamed
                    }
                } catch {
                    guard !Task.isCancelled else { return .alreadyStreamed }
                    if box.hasProducedAudio {
                        self.lecteurPCM.terminerSegment()
                        return .alreadyStreamed
                    }
                    if tentative == delaisRetryNs.count - 1 { break }
                }
            }
        }
        return await Self.telechargerSegmentComplet(
            segment,
            client: client,
            voiceId: settings.voxtralVoice,
            expressiveness: expressiveness,
            usePCMStream: false
        )
    }

    /// Télécharge un segment ENTIER hors `@MainActor` (PCM complet en un bloc contigu, sinon MP3, sinon voix Mac) :
    /// une fois en mémoire, le segment ne peut JAMAIS subir de micro-coupure réseau en cours de lecture (#81).
    private static func telechargerSegmentComplet(
        _ segment: String,
        client: CoachAPI,
        voiceId: String,
        expressiveness: Double,
        usePCMStream: Bool
    ) async -> SegmentAudioResult {
        if usePCMStream {
            let delaisRetryNs: [UInt64] = [0, 450_000_000, 1_100_000_000]
            for (tentative, delai) in delaisRetryNs.enumerated() {
                if delai > 0 { try? await Task.sleep(nanoseconds: delai) }
                guard !Task.isCancelled else { return .alreadyStreamed }
                let box = PCMDecodeBox()
                do {
                    try await client.voxtralSpeechStream(
                        text: segment,
                        voiceId: voiceId,
                        expressiveness: expressiveness
                    ) { chunk in
                        box.collect(chunk)
                    }
                    let allSamples = box.drainCollected()
                    if !allSamples.isEmpty {
                        return .pcm(allSamples)
                    }
                } catch {
                    guard !Task.isCancelled else { return .alreadyStreamed }
                    let partial = box.drainCollected()
                    if partial.count >= 4800 {
                        // Au moins 200 ms reçues avant coupure : joue ce qui est déjà propre plutôt que silence.
                        return .pcm(partial)
                    }
                    if tentative == delaisRetryNs.count - 1 { break }
                }
            }
        }

        let delaisMP3Ns: [UInt64] = [0, 500_000_000]
        for (tentative, delai) in delaisMP3Ns.enumerated() {
            if delai > 0 { try? await Task.sleep(nanoseconds: delai) }
            guard !Task.isCancelled else { return .alreadyStreamed }
            do {
                let data = try await client.voxtralSpeech(
                    text: segment,
                    voiceId: voiceId,
                    expressiveness: expressiveness
                )
                if !data.isEmpty { return .mp3(data) }
            } catch {
                guard !Task.isCancelled else { return .alreadyStreamed }
                if tentative == delaisMP3Ns.count - 1 {
                    return .macFallback(segment)
                }
            }
        }
        return .macFallback(segment)
    }

    @MainActor
    private func jouerResultatSegment(_ result: SegmentAudioResult, settings: Settings) async {
        switch result {
        case .alreadyStreamed:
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

/// Boîte thread-safe pour décoder le flux SSE PCM hors `@MainActor` (#81).
private final class PCMDecodeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var decoder = VoxtralPCMDecoder()
    private var collected: [Float] = []
    private var produced = false

    var hasProducedAudio: Bool {
        lock.withLock { produced }
    }

    func decode(_ raw: Data) -> [Float] {
        lock.withLock {
            let s = decoder.decode(raw)
            if !s.isEmpty { produced = true }
            return s
        }
    }

    func collect(_ raw: Data) {
        lock.withLock {
            let s = decoder.decode(raw)
            if !s.isEmpty {
                produced = true
                collected.append(contentsOf: s)
            }
        }
    }

    func drainCollected() -> [Float] {
        lock.withLock {
            let out = collected
            collected.removeAll(keepingCapacity: false)
            return out
        }
    }
}

/// Lecteur PCM 24 kHz mono avec tampon anti-gigue (pré-remplissage 320 ms + blocs lisses 160 ms),
/// support des segments contigus préchargés, `.dataPlayedBack` et reprise CoreAudio (`AVAudioEngineConfigurationChange`) (#79 / #81).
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

        redemarrerMoteurSiBesoin(demarrerLecture: demarrerLecture)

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
