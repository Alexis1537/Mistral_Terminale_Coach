import Foundation
import AVFoundation
import Speech

// MARK: - Sources d'énoncés (protocole voisin de CoachAPI, pour pouvoir faker en test)

protocol UtteranceSource: AnyObject {
    /// Appelée quand la source ne peut pas démarrer (micro indisponible…).
    var onError: ((String) -> Void)? { get set }
    /// Démarre la source et renvoie le flux des énoncés finals (un par énoncé prononcé).
    func stream() -> AsyncStream<String>
    func stop()
}

/// Source temps réel : micro (PCM 16 kHz mono) envoyé au WebSocket de
/// transcription Voxtral ; les énoncés finals du serveur alimentent le flux.
final class RealtimeUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?

    private let apiKey: String
    private let model: String
    private let micro = MicrophoneCapture()
    private var client: VoxtralRealtimeClient?
    private var detector = EndpointDetector()
    private var enCours = ""

    init(apiKey: String, model: String) {
        self.apiKey = apiKey
        self.model = model
    }

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            let client = VoxtralRealtimeClient(apiKey: self.apiKey, model: self.model)
            self.client = client
            client.onEvent = { [weak self] evenement in
                guard let self else { return }
                switch evenement {
                case .partial(let delta):
                    self.enCours += delta
                case .final(let texte):
                    self.enCours = texte
                    self.rendre(continuation: continuation)
                case .error(let message):
                    Task { @MainActor in self.onError?(message) }
                }
            }
            micro.onChunk = { [weak client] pcm in
                client?.sendAudio(pcm)
            }
            // Endpointing local : ~1,2 s de silence après de la parole → fin d'énoncé,
            // même si le serveur n'a pas encore envoyé d'événement final.
            micro.onLevel = { [weak self] rms, duree in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.detector.feed(rms: rms, duree: duree) {
                        self.rendre(continuation: continuation)
                    }
                }
            }
            do {
                try micro.start()
                client.connect()
            } catch {
                Task { @MainActor in self.onError?(error.localizedDescription) }
                continuation.finish()
            }
        }
    }

    private func rendre(continuation: AsyncStream<String>.Continuation) {
        let texte = enCours.trimmingCharacters(in: .whitespacesAndNewlines)
        enCours = ""
        guard !texte.isEmpty else { return }
        continuation.yield(texte)
    }

    func stop() {
        micro.stop()
        client?.close()
        client = nil
    }
}

/// Source on-device : SFSpeechRecognizer (déjà dans l'app). Un énoncé est rendu
/// dès que la transcription se stabilise (environ 1 s sans changement).
final class OnDeviceUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?

    private let recogniseur = SpeechRecognizerController()
    private var surveillance: Task<Void, Never>?

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            Task { @MainActor in
                await self.recogniseur.start()
                if !self.recogniseur.errorMessage.isEmpty {
                    self.onError?(self.recogniseur.errorMessage)
                }
            }
            surveillance = Task { [weak self] in
                var dernierTranscrit = ""
                var stableDepuis: Date?
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard let self else { return }
                    let texte = await MainActor.run { self.recogniseur.transcript }
                    if texte.isEmpty {
                        dernierTranscrit = ""
                        stableDepuis = nil
                        continue
                    }
                    if texte != dernierTranscrit {
                        dernierTranscrit = texte
                        stableDepuis = Date()
                        continue
                    }
                    if let depuis = stableDepuis, Date().timeIntervalSince(depuis) >= 1.0 {
                        continuation.yield(texte)
                        await MainActor.run { self.recogniseur.transcript = "" }
                        dernierTranscrit = ""
                        stableDepuis = nil
                    }
                }
            }
        }
    }

    func stop() {
        surveillance?.cancel()
        Task { @MainActor in
            self.recogniseur.stop()
        }
    }
}

#if DEBUG
/// Source fictive : rend des énoncés simulés (tests unitaires et UI). Le flux
/// reste ouvert après les lignes : la boucle continue d'écouter jusqu'à l'arrêt.
final class FakeUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?

    private let lignes: [String]
    private var continuation: AsyncStream<String>.Continuation?

    init(lignes: [String]) {
        self.lignes = lignes
    }

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            self.continuation = continuation
            let lignes = self.lignes
            // Tâche détachée : les énoncés simulés ne dépendent pas du main actor.
            Task.detached {
                for ligne in lignes {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    continuation.yield(ligne)
                }
            }
        }
    }

    func stop() {
        continuation?.finish()
    }
}
#endif

// MARK: - Boucle de conversation vocale libre (ticket #40, A2)

enum VoiceConversationState {
    case off, listening, thinking, speaking

    var label: String {
        switch self {
        case .off: return "—"
        case .listening: return "Écoute…"
        case .thinking: return "Réfléchit…"
        case .speaking: return "Parle…"
        }
    }
}

/// Un tap sur le toggle démarre : l'app écoute en continu, endpoint chaque
/// énoncé, l'envoie via le pipeline chat existant (message et réponse dans le
/// log), dit la réponse à voix haute, puis réécoute. Second tap : s'arrête.
@Observable
final class VoiceConversationController {
    var state: VoiceConversationState = .off
    var voiceError = ""

    /// Usine à sources injectable pour les tests (défaut : temps réel si clé, sinon on-device).
    var fabriqueSource: ((AppStore) -> UtteranceSource)?

    private var tache: Task<Void, Never>?

    @MainActor
    func toggle(_ store: AppStore) {
        if state == .off { start(store) } else { stop() }
    }

    @MainActor
    func start(_ store: AppStore) {
        guard state == .off else { return }
        state = .listening
        tache = Task { [weak self] in
            await self?.boucle(store)
        }
    }

    @MainActor
    func stop() {
        tache?.cancel()
        tache = nil
        state = .off
    }

    private func fabriqueParDefaut(_ store: AppStore) -> UtteranceSource {
        #if DEBUG
        // Tests unitaires et UI : COACHHLP_FAKE_API=1 → source fictive (aucun micro, aucun réseau).
        if ProcessInfo.processInfo.environment["COACHHLP_FAKE_API"] == "1" {
            return FakeUtteranceSource(lignes: ["Bonjour coach"])
        }
        #endif
        if let cle = KeychainHelper.load(), !cle.isEmpty {
            return RealtimeUtteranceSource(apiKey: cle, model: store.settings.model)
        }
        return OnDeviceUtteranceSource()
    }

    @MainActor
    private func boucle(_ store: AppStore) async {
        let source = fabriqueSource?(store) ?? fabriqueParDefaut(store)
        source.onError = { [weak self] message in
            Task { @MainActor in self?.voiceError = message }
        }
        defer {
            source.stop()
            state = .off
        }
        for await enonce in source.stream() {
            let texte = enonce.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texte.isEmpty else { continue }
            state = .thinking
            store.sendChat(texte)
            if store.chatSending {
                // Un appel est en cours : attendre la réponse (chatSending retombe) ou une erreur.
                let debut = Date()
                while store.chatSending && !Task.isCancelled && Date().timeIntervalSince(debut) < 120 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                if Task.isCancelled { return }
                if !store.chatError.isEmpty {
                    // L'erreur est déjà affichée dans le chat : on arrête la boucle proprement.
                    return
                }
                state = .speaking
                await attendreFinDeParole(store)
                if Task.isCancelled { return }
            }
            state = .listening
        }
    }

    /// Laisse la synthèse finir avant de réécouter (sinon le micro capte la voix de l'app).
    @MainActor
    private func attendreFinDeParole(_ store: AppStore) async {
        guard store.settings.mode == "vocal" else {
            try? await Task.sleep(nanoseconds: 300_000_000)
            return
        }
        let debut = Date()
        // Attendre le début de parole (6 s max : synthèse locale ou téléchargement TTS).
        while !store.speech.isSpeaking && Date().timeIntervalSince(debut) < 6 && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        // Puis attendre la fin (90 s max, garde-fou).
        while store.speech.isSpeaking && Date().timeIntervalSince(debut) < 96 && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        try? await Task.sleep(nanoseconds: 300_000_000) // petite pause avant de réécouter
    }
}
