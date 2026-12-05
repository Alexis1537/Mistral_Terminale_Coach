import Foundation
import AVFoundation
import Observation
import Speech

// MARK: - Sources d'énoncés (protocole voisin de CoachAPI, pour pouvoir faker en test)

protocol UtteranceSource: AnyObject {
    /// Appelée quand la source ne peut pas démarrer (micro indisponible…).
    var onError: ((String) -> Void)? { get set }
    /// Transcription provisoire en direct pendant que l'utilisateur parle.
    var onPartial: ((String) -> Void)? { get set }
    /// Démarre la source et renvoie le flux des énoncés finals (un par énoncé prononcé).
    func stream() -> AsyncStream<String>
    func stop()
    func suspendre()
    func prechauffer()
    func reprendre()
    func forcerFinEnonce()
}

extension UtteranceSource {
    var onPartial: ((String) -> Void)? {
        get { nil }
        set {}
    }
    /// Suspend la capture pendant que le coach parle (anti-écho). No-op par défaut.
    func suspendre() {}
    /// Pré-ouvre la connexion du prochain tour pendant que le coach parle. No-op par défaut.
    func prechauffer() {}
    /// Reprend la capture après la parole du coach.
    func reprendre() {}
    /// Permet à l'utilisateur de valider immédiatement sa phrase en cours sans attendre la fin du silence.
    func forcerFinEnonce() {}
}

/// Source temps réel : micro (PCM 16 kHz mono) envoyé au WebSocket de
/// transcription Voxtral ; les énoncés finals du serveur alimentent le flux.
final class RealtimeUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?
    var onPartial: ((String) -> Void)?

    private let apiKey: String
    private let micro = MicrophoneCapture()
    private var client: VoxtralRealtimeClient?
    private var standbyClient: VoxtralRealtimeClient?
    private var standbyReady = false
    private var detector = EndpointDetector()
    private var continuation: AsyncStream<String>.Continuation?
    private var partialBuffer = ""
    private var fastCommitWorkItem: DispatchWorkItem?

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            self.continuation = continuation
            reprendre()
        }
    }

    func suspendre() {
        fastCommitWorkItem?.cancel()
        fastCommitWorkItem = nil
        partialBuffer = ""
        onPartial?("")
        micro.stop()
        client?.close()
        client = nil
    }

    /// Ouvre le WebSocket du tour suivant en arrière-plan pendant que le coach parle,
    /// sans démarrer le micro, pour supprimer le délai de handshake au retour à l'écoute.
    func prechauffer() {
        guard continuation != nil, standbyClient == nil else { return }
        let next = VoxtralRealtimeClient()
        standbyClient = next
        standbyReady = false
        next.onReady = { [weak self, weak next] in
            guard let self, let next, self.standbyClient === next else { return }
            self.standbyReady = true
        }
        next.onEvent = { [weak self, weak next] event in
            guard let self, let next, self.standbyClient === next else { return }
            if case .error = event {
                self.standbyClient = nil
                self.standbyReady = false
            }
        }
        next.connect(apiKey: apiKey)
    }

    func reprendre() {
        guard continuation != nil, client == nil else { return }
        fastCommitWorkItem?.cancel()
        fastCommitWorkItem = nil
        partialBuffer = ""
        detector = EndpointDetector()

        let activeClient: VoxtralRealtimeClient
        let alreadyReady: Bool
        let needsConnect: Bool
        if let warm = standbyClient {
            activeClient = warm
            alreadyReady = standbyReady
            needsConnect = false
            standbyClient = nil
            standbyReady = false
        } else {
            activeClient = VoxtralRealtimeClient()
            alreadyReady = false
            needsConnect = true
        }
        self.client = activeClient

        let demarrerMicro: () -> Void = { [weak self] in
            guard let self else { return }
            do {
                try self.micro.start()
            } catch {
                self.onError?(error.localizedDescription)
                self.stop()
            }
        }
        activeClient.onEvent = { [weak self, weak activeClient] event in
            guard let self, let activeClient, self.client === activeClient else { return }
            switch event {
            case .partial(let delta):
                if !self.partialBuffer.isEmpty && delta.hasPrefix(self.partialBuffer) {
                    self.partialBuffer = delta
                } else {
                    self.partialBuffer += delta
                }
                self.detector.noterActiviteTranscription()
                self.onPartial?(self.partialBuffer.trimmingCharacters(in: .whitespacesAndNewlines))
            case .final(let text):
                let fallback = self.partialBuffer
                self.suspendre()
                let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let utterance = raw.isEmpty ? fallback.trimmingCharacters(in: .whitespacesAndNewlines) : raw
                if utterance.isEmpty {
                    self.reprendre()
                } else {
                    self.continuation?.yield(utterance)
                }
            case .error(let message):
                self.onError?(message)
                self.stop()
            }
        }
        micro.onChunk = { [weak activeClient] pcm in
            DispatchQueue.main.async { activeClient?.sendAudio(pcm) }
        }
        micro.onLevel = { [weak self, weak activeClient] rms, duration in
            DispatchQueue.main.async {
                guard let self, let activeClient, self.client === activeClient else { return }
                if self.detector.feed(rms: rms, duree: duration, transcript: self.partialBuffer) {
                    self.conclureEnonce(client: activeClient)
                }
            }
        }
        if alreadyReady {
            demarrerMicro()
        } else {
            activeClient.onReady = demarrerMicro
            if needsConnect {
                activeClient.connect(apiKey: apiKey)
            }
        }
    }

    private func conclureEnonce(client activeClient: VoxtralRealtimeClient) {
        micro.stop()
        activeClient.finishAudio()
        // Si le serveur met > 600 ms à renvoyer transcription.done alors qu'on a déjà
        // reçu la transcription partielle, on valide immédiatement pour rester réactif.
        fastCommitWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self, weak activeClient] in
            guard let self, let activeClient, self.client === activeClient else { return }
            let utterance = self.partialBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !utterance.isEmpty else { return }
            self.suspendre()
            self.continuation?.yield(utterance)
        }
        fastCommitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func forcerFinEnonce() {
        guard let activeClient = client else { return }
        let utterance = partialBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !utterance.isEmpty else { return }
        conclureEnonce(client: activeClient)
    }

    func stop() {
        suspendre()
        standbyClient?.close()
        standbyClient = nil
        standbyReady = false
        continuation?.finish()
        continuation = nil
    }
}

/// Source on-device : SFSpeechRecognizer (déjà dans l'app). Un énoncé est rendu
/// dès que la transcription se stabilise selon la complétude de la phrase.
final class OnDeviceUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?
    var onPartial: ((String) -> Void)?

    private let recogniseur = SpeechRecognizerController()
    private var surveillance: Task<Void, Never>?
    private var demarrage: Task<Void, Never>?
    private var continuation: AsyncStream<String>.Continuation?

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            self.continuation = continuation
            reprendre()
        }
    }

    private func surveiller() {
        surveillance?.cancel()
        surveillance = Task { [weak self] in
            var dernierTranscrit = ""
            var stableDepuis: Date?
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, let continuation = self.continuation else { return }
                let texte = await MainActor.run { self.recogniseur.transcript }
                if texte.isEmpty {
                    dernierTranscrit = ""
                    stableDepuis = nil
                    continue
                }
                if texte != dernierTranscrit {
                    dernierTranscrit = texte
                    stableDepuis = Date()
                    self.onPartial?(texte.trimmingCharacters(in: .whitespacesAndNewlines))
                    continue
                }
                let silenceRequis = EndpointDetector.silenceRequis(pour: texte)
                if let depuis = stableDepuis, Date().timeIntervalSince(depuis) >= silenceRequis {
                    continuation.yield(texte)
                    await MainActor.run { self.recogniseur.transcript = "" }
                    dernierTranscrit = ""
                    stableDepuis = nil
                }
            }
        }
    }

    func forcerFinEnonce() {
        Task { @MainActor [weak self] in
            guard let self, let continuation = self.continuation else { return }
            let texte = self.recogniseur.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texte.isEmpty else { return }
            self.recogniseur.transcript = ""
            continuation.yield(texte)
        }
    }

    func suspendre() {
        surveillance?.cancel()
        demarrage?.cancel()
        Task { @MainActor in
            self.recogniseur.stop()
        }
    }

    func reprendre() {
        demarrage = Task { @MainActor in
            await self.recogniseur.start(requiresLocalRecognition: true)
            guard !Task.isCancelled else { return }
            if self.recogniseur.errorMessage.isEmpty {
                self.surveiller()
            } else {
                self.onError?(self.recogniseur.errorMessage)
                self.continuation?.finish()
            }
        }
    }

    func stop() {
        suspendre()
        continuation?.finish()
        continuation = nil
    }
}

#if DEBUG
/// Source fictive : rend des énoncés simulés (tests unitaires et UI). Le flux
/// reste ouvert après les lignes : la boucle continue d'écouter jusqu'à l'arrêt.
final class FakeUtteranceSource: UtteranceSource {
    var onError: ((String) -> Void)?
    /// true : le flux se termine après les lignes (simule une source morte, ex. WebSocket HS).
    var seTermine = false

    private let lignes: [String]
    private var continuation: AsyncStream<String>.Continuation?

    init(lignes: [String]) {
        self.lignes = lignes
    }

    func stream() -> AsyncStream<String> {
        AsyncStream { continuation in
            self.continuation = continuation
            let lignes = self.lignes
            let seTermine = self.seTermine
            // Tâche détachée : les énoncés simulés ne dépendent pas du main actor.
            Task.detached {
                for ligne in lignes {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    continuation.yield(ligne)
                }
                if seTermine { continuation.finish() }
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
    var liveTranscript = ""

    /// Usine à sources injectable pour les tests (défaut : temps réel si clé, sinon on-device).
    var fabriqueSource: ((AppStore) -> UtteranceSource)?

    /// Usine du repli injectable pour les tests (défaut : reconnaissance on-device).
    var fabriqueRepli: (() -> UtteranceSource)?

    private var tache: Task<Void, Never>?
    private var tacheTourExterne: Task<Void, Never>?
    private var conversationID: UUID?
    @ObservationIgnored private weak var speech: SpeechService?
    @ObservationIgnored private var activeSource: UtteranceSource?

    @MainActor
    func toggle(_ store: AppStore) {
        if state == .off { start(store) } else { stop() }
    }

    @MainActor
    func start(_ store: AppStore) {
        guard state == .off else { return }
        if store.speech.recognizer.isRecording {
            store.speech.recognizer.stop()
        }
        let id = UUID()
        conversationID = id
        speech = store.speech
        voiceError = ""
        liveTranscript = ""
        let initialSource = fabriqueSource?(store) ?? fabriqueParDefaut(store)
        activeSource = initialSource
        state = .listening
        tache = Task { [weak self] in
            await self?.boucle(store, id: id, initialSource: initialSource)
        }
    }

    @MainActor
    func stop() {
        conversationID = nil
        tacheTourExterne?.cancel()
        tacheTourExterne = nil
        tache?.cancel()
        tache = nil
        activeSource?.stop()
        activeSource = nil
        speech?.stop()
        liveTranscript = ""
        state = .off
    }

    /// Envoie immédiatement ce que l'élève vient de dire sans attendre la fin de la pause.
    @MainActor
    func commitCurrentUtterance() {
        guard state == .listening else { return }
        activeSource?.forcerFinEnonce()
    }

    /// Suspend immédiatement le micro lorsqu'un envoi externe (ex. puce Quiz, Plan,
    /// message tapé ou bouton « Plus de détails ») est déclenché pendant que la
    /// conversation vocale est active — évite tout conflit ou boucle d'écho.
    func suspendForExternalSend() {
        guard state != .off else { return }
        tacheTourExterne?.cancel()
        tacheTourExterne = nil
        activeSource?.suspendre()
        liveTranscript = ""
        state = .thinking
    }

    /// Reprend l'écoute si l'envoi externe n'a pas déclenché d'appel API (ex. pas de clé).
    func resumeAfterExternalSend() {
        guard state != .off, conversationID != nil else { return }
        state = .listening
        activeSource?.reprendre()
    }

    /// Suit un tour déclenché depuis l'interface (puce Quiz, message tapé…) pendant
    /// que la couche vocale est active : attend la réponse, laisse le coach parler,
    /// puis réactive l'écoute pour que l'élève puisse répondre à l'oral.
    func trackExternalTurn(_ store: AppStore) {
        guard let id = conversationID else { return }
        tacheTourExterne?.cancel()
        tacheTourExterne = Task { @MainActor [weak self] in
            guard let self else { return }
            let debut = Date()
            while store.chatSending && !Task.isCancelled && self.conversationID == id && Date().timeIntervalSince(debut) < 120 {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !Task.isCancelled, self.conversationID == id else { return }
            if !store.chatError.isEmpty {
                self.stop()
                return
            }
            self.state = .speaking
            self.activeSource?.prechauffer()
            await self.attendreFinDeParole(store)
            guard !Task.isCancelled, self.conversationID == id else { return }
            self.state = .listening
            self.activeSource?.reprendre()
        }
    }

    private func fabriqueParDefaut(_ store: AppStore) -> UtteranceSource {
        #if DEBUG
        // Tests unitaires et UI : COACHHLP_FAKE_API=1 → source fictive (aucun micro, aucun réseau).
        if ProcessInfo.processInfo.environment["COACHHLP_FAKE_API"] == "1" {
            return FakeUtteranceSource(lignes: ["Bonjour coach"])
        }
        #endif
        if let cle = KeychainHelper.load(), !cle.isEmpty {
            return RealtimeUtteranceSource(apiKey: cle)
        }
        return OnDeviceUtteranceSource()
    }

    @MainActor
    private func boucle(_ store: AppStore, id: UUID, initialSource: UtteranceSource) async {
        var source = initialSource
        activeSource = source
        var aDejaBascule = false
        defer {
            source.stop()
            if activeSource === source { activeSource = nil }
            if conversationID == id {
                conversationID = nil
                state = .off
            }
        }
        while !Task.isCancelled {
            activeSource = source
            source.onError = { [weak self] message in
                guard let self, self.conversationID == id else { return }
                self.voiceError = message
            }
            source.onPartial = { [weak self] texte in
                DispatchQueue.main.async {
                    guard let self, self.conversationID == id, self.state == .listening else { return }
                    self.liveTranscript = texte
                }
            }
            for await enonce in source.stream() {
                if Task.isCancelled { return }
                // Si un tour externe (puce Quiz, message tapé…) vient de prendre le relais,
                // ignore tout énoncé résiduel qui aurait été tamponné juste avant la suspension.
                guard state == .listening else { continue }
                let texte = enonce.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !texte.isEmpty else { continue }
                liveTranscript = ""
                source.suspendre()
                state = .thinking
                if !store.pendingHomeworkPages.isEmpty {
                    let ok = await store.submitPendingHomework(
                        userNote: texte,
                        fromVoiceLoop: true,
                        shouldSpeak: { [weak self] in self?.conversationID == id }
                    )
                    if !ok {
                        if state != .off {
                            state = .listening
                            source.reprendre()
                        }
                        continue
                    }
                } else {
                    store.sendChat(texte, fromVoiceLoop: true, shouldSpeak: { [weak self] in self?.conversationID == id })
                }
                if !store.chatSending {
                    // Pas de clé API : sendChat est parti en mode « prompt à copier »,
                    // inutile en conversation vocale — on le signale clairement.
                    if store.chatError.isEmpty {
                        voiceError = "Aucune clé API Mistral dans le trousseau : enregistre-la dans Réglages pour que je te réponde."
                        if store.settings.mode == "vocal" {
                            state = .speaking
                            store.speech.speak("Enregistre ta clé API Mistral dans Réglages pour que je puisse te répondre à voix haute.", settings: store.settings, apiKey: nil)
                            await attendreFinDeParole(store)
                        }
                    }
                    if Task.isCancelled { return }
                    state = .listening
                    source.reprendre()
                    continue
                }
                // Un appel est en cours : attendre la réponse (chatSending retombe) ou une erreur.
                let debut = Date()
                while store.chatSending && !Task.isCancelled && Date().timeIntervalSince(debut) < 120 {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                if Task.isCancelled { return }
                if store.chatSending {
                    voiceError = "Le coach met trop de temps à répondre. Réessaie dans un instant."
                    return
                }
                if !store.chatError.isEmpty { return }
                state = .speaking
                source.prechauffer()
                await attendreFinDeParole(store)
                if Task.isCancelled { return }
                state = .listening
                source.reprendre()
            }
            // Si le flux se coupe, on essaie une autre source :
            // on bascule une fois sur la reconnaissance on-device avant d'abandonner,
            // pour ne jamais rester en « Écoute… » sans rien entendre.
            if !aDejaBascule && !Task.isCancelled {
                aDejaBascule = true
                voiceError = ""
                source.stop()
                source = fabriqueRepli?() ?? OnDeviceUtteranceSource()
                continue
            }
            if voiceError.isEmpty && !Task.isCancelled {
                voiceError = "Aucune parole reconnue — vérifie le micro et l'autorisation de reconnaissance vocale (Réglages du Mac)."
            }
            break
        }
    }

    /// Laisse la synthèse finir avant de réécouter (sinon le micro capte la voix de l'app).
    @MainActor
    private func attendreFinDeParole(_ store: AppStore) async {
        guard store.settings.mode == "vocal" else {
            try? await Task.sleep(nanoseconds: 100_000_000)
            return
        }
        let limite = Date().addingTimeInterval(300)
        while store.speech.isSpeaking && Date() < limite && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        if !Task.isCancelled && store.speech.isSpeaking {
            store.speech.stop()
        }
        try? await Task.sleep(nanoseconds: 100_000_000) // courte pause anti-écho avant de réécouter
    }
}
