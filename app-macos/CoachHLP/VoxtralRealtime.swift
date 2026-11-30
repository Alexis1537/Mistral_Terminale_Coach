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
            if let t = texte, !t.isEmpty { return .final(t) }
            return nil
        }
        return nil
    }
}

// MARK: - Protocole voisin de CoachAPI, pour pouvoir faker la transcription en test

protocol RealtimeTranscribing: AnyObject {
    var onEvent: ((RealtimeEvent) -> Void)? { get set }
    func connect()
    func sendAudio(_ pcm: Data)
    func close()
}

/// Client WebSocket réel de la transcription temps réel Voxtral (audio PCM 16 kHz
/// mono s16le en trames binaires ; événements JSON reçus en retour).
final class VoxtralRealtimeClient: NSObject, RealtimeTranscribing, URLSessionWebSocketDelegate {
    static let endpoint = URL(string: "wss://api.mistral.ai/v1/audio/realtime")!

    var onEvent: ((RealtimeEvent) -> Void)?

    private let apiKey: String
    private let model: String
    private var session: URLSession!
    private var tache: URLSessionWebSocketTask?
    private var fermetureVolontaire = false

    init(apiKey: String, model: String = "voxtral-mini-transcribe-realtime-2602") {
        self.apiKey = apiKey
        self.model = model
        super.init()
        session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }

    func connect() {
        var request = URLRequest(url: Self.endpoint)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        tache = session.webSocketTask(with: request)
        tache?.resume()
        envoyerConfiguration()
        recevoir()
    }

    /// Configuration de session envoyée dès l'ouverture (meilleur effort) : modèle
    /// de transcription et langue fr, avec détection de fin d'énoncé côté serveur.
    /// Si le schéma exact diffère, le serveur répond souvent par une trame `error`,
    /// remontée via onEvent(.error) — le décodage des trames reste tolérant.
    private func envoyerConfiguration() {
        let config: [String: Any] = [
            "type": "session.update",
            "session": [
                "input_audio_transcription": ["model": model, "language": "fr"],
                "turn_detection": ["type": "server_vad", "silence_duration_ms": 800]
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: config) else { return }
        tache?.send(.data(data)) { _ in }
    }

    func sendAudio(_ pcm: Data) {
        tache?.send(.data(pcm)) { _ in }
    }

    func close() {
        fermetureVolontaire = true
        tache?.cancel(with: .goingAway, reason: nil)
        tache = nil
    }

    private func recevoir() {
        tache?.receive { [weak self] resultat in
            guard let self else { return }
            switch resultat {
            case .success(let message):
                if case .string(let texte) = message,
                   let evenement = RealtimeEventDecoder.decode(text: texte) {
                    DispatchQueue.main.async { self.onEvent?(evenement) }
                }
                self.recevoir()
            case .failure(let erreur):
                // Fermeture normale (stop) : rien. Sinon, on remonte l'erreur pour que
                // la boucle vocale sache que la source realtime est morte (et bascule
                // sur le repli) au lieu de rester en « Écoute… » sans rien entendre.
                if !self.fermetureVolontaire {
                    DispatchQueue.main.async {
                        self.onEvent?(.error("Connexion realtime interrompue : \(erreur.localizedDescription)"))
                    }
                }
            }
        }
    }
}

// MARK: - Capture micro (AVAudioEngine → PCM 16 kHz mono)

/// Capte le micro et convertit chaque tampon en PCM 16 kHz mono s16le,
/// prêt à être envoyé sur le WebSocket de transcription.
final class MicrophoneCapture {
    private let engine = AVAudioEngine()
    private var convertisseur: AVAudioConverter?
    private var formatCible: AVAudioFormat?

    var onChunk: ((Data) -> Void)?
    var onLevel: ((Float, TimeInterval) -> Void)?  // RMS du tampon + sa durée, pour l'endpointing

    func start() throws {
        let entree = engine.inputNode
        let formatSource = entree.outputFormat(forBus: 0)
        guard formatSource.sampleRate > 0, formatSource.channelCount > 0 else {
            throw MicrophoneCaptureErreur.formatEntreeIndisponible
        }
        guard let cible = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                        sampleRate: 16000,
                                        channels: 1,
                                        interleaved: false) else {
            throw MicrophoneCaptureErreur.conversionImpossible
        }
        guard let convertisseur = AVAudioConverter(from: formatSource, to: cible) else {
            throw MicrophoneCaptureErreur.conversionImpossible
        }
        self.convertisseur = convertisseur
        entree.installTap(onBus: 0, bufferSize: 4096, format: formatSource) { [weak self] tampon, _ in
            self?.traiter(tampon)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            entree.removeTap(onBus: 0)
            throw MicrophoneCaptureErreur.demarrageImpossible(error.localizedDescription)
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    private static func rms(of tampon: AVAudioPCMBuffer) -> Float {
        guard let canal = tampon.floatChannelData?[0] else { return 0 }
        var somme: Float = 0
        let n = Int(tampon.frameLength)
        for i in 0..<n { somme += canal[i] * canal[i] }
        return (somme / Float(max(n, 1))).squareRoot()
    }

    private func traiter(_ tampon: AVAudioPCMBuffer) {
        let rms = Self.rms(of: tampon)
        onLevel?(rms, Double(tampon.frameLength) / tampon.format.sampleRate)
        guard let convertisseur, let cible = formatCible else { return }
        let ratio = cible.sampleRate / tampon.format.sampleRate
        let capacite = AVAudioFrameCount(Double(tampon.frameLength) * ratio) + 1024
        guard let sortie = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: capacite) else { return }
        var erreur: NSError?
        convertisseur.convert(to: sortie, error: &erreur) { _, statutSortie in
            statutSortie.pointee = .haveData
            return tampon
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
    case formatEntreeIndisponible
    case conversionImpossible
    case demarrageImpossible(String)

    var errorDescription: String? {
        switch self {
        case .formatEntreeIndisponible: return "Format d'entrée du micro indisponible."
        case .conversionImpossible: return "Conversion audio 16 kHz impossible."
        case .demarrageImpossible(let detail): return "Micro indisponible : \(detail)"
        }
    }
}

// MARK: - Endpointing local (détection de silence ~1,2 s)

/// Détecte la fin d'un énoncé : environ 1,2 s de silence après de la parole.
struct EndpointDetector {
    var seuilParole: Float = 0.02        // RMS au-dessus duquel il y a de la parole
    var silenceRequis: TimeInterval = 1.2
    private(set) var paroleEntendue = false
    private var silenceCumule: TimeInterval = 0

    /// À appeler pour chaque tampon capté. Renvoie true une fois par énoncé,
    /// quand le silence requis est atteint après de la parole.
    mutating func feed(rms: Float, duree: TimeInterval) -> Bool {
        if rms > seuilParole {
            paroleEntendue = true
            silenceCumule = 0
            return false
        }
        guard paroleEntendue else { return false }
        silenceCumule += duree
        if silenceCumule >= silenceRequis {
            paroleEntendue = false
            silenceCumule = 0
            return true
        }
        return false
    }
}
