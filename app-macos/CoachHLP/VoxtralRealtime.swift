import Foundation
import AVFoundation

// MARK: - Événements de transcription temps réel (ticket #39, A1)

/// Un événement produit par le serveur de transcription temps réel.
enum RealtimeEvent: Equatable {
    case partial(String)   // transcription provisoire (le locuteur parle encore)
    case final(String)     // énoncé complet
    case error(String)
}

/// Décode une trame JSON du serveur de transcription temps réel.
/// Formes acceptées : delta de texte, texte final, erreur ; toute autre trame est ignorée.
enum RealtimeEventDecoder {
    /// Décode une trame JSON du serveur. Tolérant : reconnaît les deltas et les
    /// énoncés complets quel que soit le nom exact de l'événement (champ `delta`,
    /// `text` ou `transcript`), et les erreurs imbriquées ou non.
    static func decode(text: String) -> RealtimeEvent? {
        guard let data = text.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let type = (json["type"] as? String ?? "").lowercased()
        if type == "error" {
            let message = (json["message"] as? String)
                ?? ((json["error"] as? [String: Any])?["message"] as? String)
                ?? "erreur realtime inconnue"
            return .error(message)
        }
        if type.contains("delta") || type.contains("partial") {
            if let delta = json["delta"] as? String, !delta.isEmpty { return .partial(delta) }
            if let texte = json["text"] as? String, !texte.isEmpty { return .partial(texte) }
            return nil
        }
        if type.contains("done") || type.contains("final") || type.contains("completed") {
            let texte = (json["text"] as? String) ?? (json["transcript"] as? String)
            if type == "transcription.done" { return .final(texte ?? "") }
            if let t = texte, !t.isEmpty { return .final(t) }
            return nil
        }
        return nil
    }
}

// Une connexion de transcription par tour de parole.
final class VoxtralRealtimeClient {
    var onReady: (() -> Void)?
    var onEvent: ((RealtimeEvent) -> Void)?

    private var socket: URLSessionWebSocketTask?
    private var deadline: DispatchWorkItem?
    private var isSendingAudio = false

    func connect(apiKey: String) {
        let endpoint = URL(string: "wss://api.mistral.ai/v1/audio/transcriptions/realtime?model=voxtral-mini-transcribe-realtime-3")!
        var request = URLRequest(url: endpoint)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let socket = URLSession.shared.webSocketTask(with: request)
        self.socket = socket
        socket.resume()
        setDeadline("Voxtral ne répond pas à l’ouverture de la connexion.")
        receive(socket)
    }

    func sendAudio(_ pcm: Data) {
        guard isSendingAudio else { return }
        send(["type": "input_audio.append", "audio": pcm.base64EncodedString()])
    }

    func finishAudio() {
        guard isSendingAudio else { return }
        isSendingAudio = false
        setDeadline("Voxtral n’a pas terminé la transcription.")
        send(["type": "input_audio.end"])
    }

    func close() {
        isSendingAudio = false
        deadline?.cancel()
        deadline = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    private func send(_ payload: [String: Any]) {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        socket.send(.string(String(decoding: data, as: UTF8.self))) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                guard let self, self.socket === socket else { return }
                self.fail(error.localizedDescription)
            }
        }
    }

    private func receive(_ socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.socket === socket else { return }
                switch result {
                case .success(.string(let text)):
                    self.handle(text)
                case .success:
                    break
                case .failure(let error):
                    self.fail(error.localizedDescription)
                }
                if self.socket === socket { self.receive(socket) }
            }
        }
    }

    private func handle(_ text: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return }
        switch type {
        case "session.created":
            send([
                "type": "session.update",
                "session": [
                    "audio_format": ["encoding": "pcm_s16le", "sample_rate": 16000],
                    "language": "fr"
                ]
            ])
        case "session.updated":
            guard let ready = onReady else { return }
            deadline?.cancel()
            deadline = nil
            isSendingAudio = true
            onReady = nil
            ready()
        default:
            if let event = RealtimeEventDecoder.decode(text: text) {
                onEvent?(event)
            }
        }
    }

    private func setDeadline(_ message: String) {
        deadline?.cancel()
        let deadline = DispatchWorkItem { [weak self] in self?.fail(message) }
        self.deadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: deadline)
    }

    private func fail(_ message: String) {
        close()
        onEvent?(.error(message))
    }
}

// MARK: - Capture micro (AVAudioEngine → PCM 16 kHz mono)

/// Capte le micro et convertit chaque tampon en PCM 16 kHz mono s16le,
/// prêt à être envoyé sur le WebSocket de transcription.
final class MicrophoneCapture {
    private let engine = AVAudioEngine()
    private var convertisseur: AVAudioConverter?
    private var formatCible: AVAudioFormat?
    private var isCapturing = false

    var onChunk: ((Data) -> Void)?
    var onLevel: ((Float, TimeInterval) -> Void)?  // RMS du tampon + sa durée, pour l'endpointing

    func start() throws {
        let statut = AVCaptureDevice.authorizationStatus(for: .audio)
        if statut == .denied || statut == .restricted {
            throw MicrophoneCaptureErreur.autorisationRefusee
        }
        let entree = engine.inputNode
        let formatSource = entree.outputFormat(forBus: 0)
        guard formatSource.sampleRate > 0, formatSource.channelCount > 0 else {
            throw MicrophoneCaptureErreur.formatEntreeIndisponible
        }
        try preparerConversion(sampleRate: formatSource.sampleRate)
        entree.installTap(onBus: 0, bufferSize: 1024, format: formatSource) { [weak self] tampon, _ in
            self?.traiter(tampon)
        }
        engine.prepare()
        do {
            try engine.start()
            isCapturing = true
        } catch {
            entree.removeTap(onBus: 0)
            throw MicrophoneCaptureErreur.demarrageImpossible(error.localizedDescription)
        }
    }

    func stop() {
        guard isCapturing else { return }
        isCapturing = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        convertisseur = nil
        formatCible = nil
    }

    /// Prépare la conversion mono (sampleRate source) → mono 16 kHz Float32.
    /// Toujours initialisée en mono afin de rester compatible avec les interfaces
    /// audio multicanales (2, 4, 8+ entrées).
    func preparerConversion(sampleRate: Double) throws {
        guard sampleRate > 0,
              let formatMonoSource = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                                   sampleRate: sampleRate,
                                                   channels: 1,
                                                   interleaved: false),
              let cible = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                        sampleRate: 16000,
                                        channels: 1,
                                        interleaved: false),
              let convertisseur = AVAudioConverter(from: formatMonoSource, to: cible) else {
            throw MicrophoneCaptureErreur.conversionImpossible
        }
        self.convertisseur = convertisseur
        self.formatCible = cible
    }

    /// Somme tous les canaux d'un tampon en mono Float32 (écrêté dans [-1, 1])
    /// afin que le micro soit capté quelle que soit l'entrée active d'une interface audio.
    static func downmixMono(_ tampon: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let n = Int(tampon.frameLength)
        let nbCanaux = Int(tampon.format.channelCount)
        guard n > 0, nbCanaux > 0 else { return nil }
        if nbCanaux == 1,
           tampon.format.commonFormat == .pcmFormatFloat32,
           !tampon.format.isInterleaved {
            return tampon
        }
        guard let canaux = tampon.floatChannelData,
              let formatMono = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: tampon.format.sampleRate,
                                             channels: 1,
                                             interleaved: false),
              let sortie = AVAudioPCMBuffer(pcmFormat: formatMono, frameCapacity: tampon.frameLength),
              let dest = sortie.floatChannelData?[0] else {
            return nil
        }
        sortie.frameLength = tampon.frameLength
        for i in 0..<n {
            var somme: Float = 0
            for c in 0..<nbCanaux { somme += canaux[c][i] }
            dest[i] = max(-1, min(1, somme))
        }
        return sortie
    }

    /// RMS maximal parmi tous les canaux (détecte la parole sur n'importe quelle entrée
    /// sans cumuler le bruit de fond des entrées inutilisées).
    static func rms(of tampon: AVAudioPCMBuffer) -> Float {
        guard let canaux = tampon.floatChannelData else { return 0 }
        let n = Int(tampon.frameLength)
        let nbCanaux = Int(tampon.format.channelCount)
        guard n > 0, nbCanaux > 0 else { return 0 }
        var maxRMS: Float = 0
        for c in 0..<nbCanaux {
            let canal = canaux[c]
            var somme: Float = 0
            for i in 0..<n { somme += canal[i] * canal[i] }
            let r = (somme / Float(n)).squareRoot()
            if r > maxRMS { maxRMS = r }
        }
        return maxRMS
    }

    func traiter(_ tampon: AVAudioPCMBuffer) {
        let rms = Self.rms(of: tampon)
        defer { onLevel?(rms, Double(tampon.frameLength) / tampon.format.sampleRate) }
        guard let convertisseur, let cible = formatCible,
              let mono = Self.downmixMono(tampon) else { return }
        let ratio = cible.sampleRate / mono.format.sampleRate
        let capacite = AVAudioFrameCount(Double(mono.frameLength) * ratio) + 1024
        guard let sortie = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: capacite) else { return }
        var erreur: NSError?
        var fourni = false
        convertisseur.convert(to: sortie, error: &erreur) { _, statutSortie in
            guard !fourni else {
                statutSortie.pointee = .noDataNow
                return nil
            }
            fourni = true
            statutSortie.pointee = .haveData
            return mono
        }
        guard erreur == nil, sortie.frameLength > 0,
              let flottants = sortie.floatChannelData?[0] else { return }
        // Float32 → Int16 little-endian (le format attendu sur le fil).
        var donnees = Data(capacity: Int(sortie.frameLength) * 2)
        for i in 0..<Int(sortie.frameLength) {
            var echantillon = Int16(max(-1, min(1, flottants[i])) * Float(Int16.max))
            withUnsafeBytes(of: &echantillon) { donnees.append(contentsOf: $0) }
        }
        onChunk?(donnees)
    }
}

enum MicrophoneCaptureErreur: LocalizedError {
    case autorisationRefusee
    case formatEntreeIndisponible
    case conversionImpossible
    case demarrageImpossible(String)

    var errorDescription: String? {
        switch self {
        case .autorisationRefusee: return "Accès au micro refusé — autorise Coach HLP dans Réglages Système > Confidentialité > Micro."
        case .formatEntreeIndisponible: return "Format d'entrée du micro indisponible."
        case .conversionImpossible: return "Conversion audio 16 kHz impossible."
        case .demarrageImpossible(let detail): return "Micro indisponible : \(detail)"
        }
    }
}

// MARK: - Endpointing adaptatif (acoustique + complétude linguistique)

/// Détecte la fin d'un tour de parole en combinant le niveau sonore (plancher de
/// bruit adaptatif) et la complétude de la transcription en cours :
/// - laisse le temps de réfléchir au milieu d'une phrase (hésitation, conjonction,
///   préposition, virgule, fragment court → ~2,8 s de silence) ;
/// - conclut plus vite quand la phrase paraît terminée (ponctuation finale ou
///   réponse courte autonome comme « oui » / « d'accord » → ~1,0 à 1,2 s) ;
/// - attend ~1,8 s pour un énoncé neutre sans ponctuation finale.
struct EndpointDetector {
    var seuilParole: Float = 0.02        // RMS minimal au-dessus duquel il y a de la parole
    var silenceRequis: TimeInterval = 1.2
    private(set) var paroleEntendue = false
    private var silenceCumule: TimeInterval = 0
    private var bruitDeFond: Float = 0.005

    private static let reponsesCourtesAutonomes: Set<String> = [
        "oui", "non", "ok", "okay", "d'accord", "merci", "bonjour", "salut",
        "stop", "arrête", "continue", "suivant", "suivante", "répète",
        "détaille", "approfondis", "vas-y", "oui merci", "non merci",
        "oui vas-y", "oui s'il te plaît", "non ça va", "c'est bon"
    ]

    private static let motsEnSuspens: Set<String> = [
        // Hésitations et connecteurs d'oral
        "euh", "heu", "hum", "hmm", "ben", "bah", "enfin", "voilà", "donc", "alors",
        // Conjonctions, prépositions, relatifs, déterminants, pronoms, auxiliaires
        "et", "ou", "mais", "que", "qui", "quoi", "dont", "où", "si", "quand",
        "parce", "car", "comme", "pour", "dans", "sur", "sous", "avec", "sans",
        "vers", "chez", "entre", "par", "de", "du", "des", "le", "la", "les",
        "un", "une", "à", "au", "aux", "en", "ce", "cet", "cette", "ces",
        "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses",
        "notre", "nos", "votre", "vos", "leur", "leurs",
        "je", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles",
        "ne", "pas", "très", "plus", "est", "sont", "suis", "es", "a", "ont",
        "fait", "faire", "peut", "peux", "veux", "veut", "dois", "doit", "faut"
    ]

    private var seuilEffectif: Float {
        max(seuilParole, min(0.08, bruitDeFond * 2.5))
    }

    /// Calcule la durée de silence requise avant de conclure l'énoncé, en fonction
    /// de la transcription provisoire déjà reçue.
    static func silenceRequis(pour transcript: String?, defaut: TimeInterval = 1.2) -> TimeInterval {
        guard let brut = transcript?.trimmingCharacters(in: .whitespacesAndNewlines),
              !brut.isEmpty else {
            return defaut
        }
        let normalise = brut
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Réponse courte autonome (« oui », « d'accord », « merci »…).
        let sansPonctuation = normalise.trimmingCharacters(in: CharacterSet(charactersIn: ".!?…,:; "))
        if reponsesCourtesAutonomes.contains(sansPonctuation) {
            return 0.75
        }

        // Points de suspension ou ponctuation suspensive → l'élève réfléchit encore.
        if normalise.hasSuffix("...") || normalise.hasSuffix("…")
            || normalise.hasSuffix(",") || normalise.hasSuffix(":")
            || normalise.hasSuffix(";") || normalise.hasSuffix("-") {
            return 2.8
        }

        // Élision en fin de fragment (« d' », « l' », « qu' »…) → clairement incomplet.
        if normalise.hasSuffix("'") {
            return 2.8
        }

        let mots = sansPonctuation
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        if let dernierMot = mots.last, motsEnSuspens.contains(dernierMot) {
            return 2.8
        }

        // Ponctuation finale claire (., ?, !) sur une phrase complète.
        if let dernier = normalise.last, ".!?".contains(dernier) {
            return 0.95
        }

        // Fragment très court (1 ou 2 mots) non autonome sans ponctuation finale → attendre.
        if mots.count <= 2 {
            return 2.6
        }

        // Énoncé neutre sans ponctuation finale (ex. reconnaissance locale) → pause naturelle.
        return 1.35
    }

    /// À appeler quand le serveur de transcription produit encore du texte provisoire :
    /// remet à zéro le compteur de silence pour ne jamais couper une phrase en cours.
    mutating func noterActiviteTranscription() {
        paroleEntendue = true
        silenceCumule = 0
    }

    /// À appeler pour chaque tampon capté. Renvoie true une fois par énoncé,
    /// quand le silence requis (adapté à la complétude de la phrase) est atteint.
    mutating func feed(rms: Float, duree: TimeInterval, transcript: String? = nil) -> Bool {
        if rms > seuilEffectif {
            paroleEntendue = true
            silenceCumule = 0
            return false
        }
        // Adapte doucement le bruit ambiant hors parole.
        bruitDeFond = bruitDeFond * 0.9 + rms * 0.1
        guard paroleEntendue else { return false }
        silenceCumule += duree
        let requis = Self.silenceRequis(pour: transcript, defaut: silenceRequis)
        if silenceCumule >= requis {
            paroleEntendue = false
            silenceCumule = 0
            return true
        }
        return false
    }
}
