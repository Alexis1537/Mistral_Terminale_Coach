import Foundation

enum MistralError: LocalizedError {
    case http(Int, String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .http(let code, let body): return "API \(code) — \(body)"
        case .decoding(let extrait): return "Réponse illisible — \(extrait)"
        }
    }
}

struct MistralClient {
    let apiKey: String
    let model: String

    struct Msg: Encodable {
        let role: String
        let content: String
    }

    /// Construit la liste des messages envoyés à l'API (brief #44, anti-drift) :
    /// - le prompt système `SYS_PROMPT` est toujours le premier message ;
    /// - seule l'instruction la plus récente (`estInstruction` sur le dernier message)
    ///   part en role "system" ; les anciennes puces redeviennent des messages
    ///   utilisateur pour ne pas ancrer le persona sur un vieux mode (quiz…) ;
    /// - dans les longues sessions (>= 16 messages), `POSTURE_RAPPEL` est réinjecté
    ///   en system juste avant le dernier message.
    static func buildMessages(history: [ChatMessage]) -> [Msg] {
        var all = [Msg(role: "system", content: SYS_PROMPT)]
        let dernierIndex = history.indices.last
        all += history.enumerated().map { index, message in
            let instruction = message.estInstruction && index == dernierIndex
            return Msg(role: instruction ? "system" : message.role.rawValue, content: message.text)
        }
        if history.count >= 16, !all.isEmpty {
            all.insert(Msg(role: "system", content: POSTURE_RAPPEL), at: all.count - 1)
        }
        return all
    }

    private struct ChatRequest: Encodable {
        let model: String
        let temperature: Double
        let messages: [Msg]
        let stream: Bool?
    }

    // Le champ "content" de la réponse peut être une chaîne, une liste de
    // chunks ({"type":"text","text":"…"}) ou null selon le modèle — on accepte les trois.
    enum MessageContent: Decodable {
        case text(String)
        case parts([Part])
        case empty

        struct Part: Decodable {
            let type: String?
            let text: String?
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) {
                self = .text(s)
            } else if let parts = try? c.decode([Part].self) {
                self = .parts(parts)
            } else {
                self = .empty
            }
        }

        var text: String {
            switch self {
            case .text(let s): return s
            case .parts(let parts): return parts.compactMap(\.text).joined()
            case .empty: return ""
            }
        }
    }

    struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: MessageContent
            }
            let message: Message
        }
        let choices: [Choice]
    }

    struct ChatStreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: MessageContent?
            }
            let delta: Delta
        }
        let choices: [Choice]
    }

    static func parseReply(data: Data) throws -> String {
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        return decoded.choices.first?.message.content.text ?? ""
    }

    static func parseStreamDelta(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]",
              let data = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ChatStreamChunk.self, from: data) else {
            return nil
        }
        let text = decoded.choices.first?.delta.content?.text ?? ""
        return text.isEmpty ? nil : text
    }

    func chat(messages: [ChatMessage]) async throws -> String {
        let all = Self.buildMessages(history: messages)
        let body = ChatRequest(model: model, temperature: 0.7, messages: all, stream: nil)
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MistralError.http(-1, "réponse invalide")
        }
        guard http.statusCode == 200 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw MistralError.http(http.statusCode, String(text.prefix(180)))
        }
        do {
            return try Self.parseReply(data: data)
        } catch {
            let extrait = String(data: data, encoding: .utf8) ?? "<\(data.count) octets non UTF-8>"
            throw MistralError.decoding(String(extrait.prefix(200)))
        }
    }

    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let all = Self.buildMessages(history: messages)
        let body = ChatRequest(model: model, temperature: 0.7, messages: all, stream: true)
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MistralError.http(-1, "réponse invalide")
        }
        guard http.statusCode == 200 else {
            var errorData = Data()
            for try await byte in bytes {
                errorData.append(byte)
                if errorData.count >= 180 { break }
            }
            let text = String(data: errorData, encoding: .utf8) ?? ""
            throw MistralError.http(http.statusCode, text)
        }
        var full = ""
        for try await line in bytes.lines {
            if let delta = Self.parseStreamDelta(line: line) {
                full += delta
                await onDelta(delta)
            }
        }
        return full
    }

    func checkKey() async throws -> Bool {
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/models")!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    func ocrDocumentURL(_ url: String) async throws -> String {
        try await ocr(document: ["type": "document_url", "document_url": url])
    }

    private func ocr(document: [String: String]) async throws -> String {
        struct OCRRequest: Encodable {
            let model: String
            let document: [String: String]
            let include_image_base64: Bool = false
        }
        struct OCRResponse: Decodable {
            struct Page: Decodable { let markdown: String }
            let pages: [Page]
        }
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/ocr")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(OCRRequest(model: MISTRAL_OCR_MODEL, document: document))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            let text = String(data: data, encoding: .utf8) ?? ""
            throw MistralError.http(code, String(text.prefix(180)))
        }
        let decoded = try JSONDecoder().decode(OCRResponse.self, from: data)
        if decoded.pages.count <= 1 {
            return decoded.pages.first?.markdown ?? ""
        }
        return decoded.pages.enumerated().map { idx, page in
            "### Page \(idx + 1)\n\(page.markdown)"
        }.joined(separator: "\n\n---\n\n")
    }

    func ocrDocument(data: Data) async throws -> String {
        let mime = OCRService.mimeTypeOf(data)
        let b64 = data.base64EncodedString()
        let isPdf = mime == "application/pdf"
        let document: [String: String] = isPdf
            ? ["type": "document_url", "document_url": "data:\(mime);base64,\(b64)"]
            : ["type": "image_url", "image_url": "data:\(mime);base64,\(b64)"]
        return try await ocr(document: document)
    }

    /// Passe multimodale (Vision) pour déchiffrer l'écriture manuscrite du professeur
    /// dans les marges et interlignes et relier chaque remarque au passage exact de la copie.
    /// Réessaie automatiquement sur les modèles Vision Mistral en cas d'erreur sur le modèle configuré.
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int = 1) async throws -> String {
        guard !pageJPEGs.isEmpty else { return "" }
        let primary = model.lowercased().contains("magistral") ? "mistral-large-4-0" : model
        var candidates: [String] = [primary]
        for fallback in ["mistral-large-latest", "mistral-medium-latest"] where !candidates.contains(fallback) {
            candidates.append(fallback)
        }

        var lastError: Error?
        for candidate in candidates {
            do {
                let res = try await callVisionDecipher(
                    modelName: candidate,
                    pageJPEGs: pageJPEGs,
                    ocrDraft: ocrDraft,
                    startingPage: startingPage
                )
                if !res.isEmpty {
                    return res
                }
            } catch {
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return ""
    }

    private func callVisionDecipher(
        modelName: String,
        pageJPEGs: [Data],
        ocrDraft: String,
        startingPage: Int
    ) async throws -> String {
        let draftExcerpt = ocrDraft.count > 12_000 ? String(ocrDraft.prefix(12_000)) + "\n[…]" : ocrDraft

        let instruction = """
        Tu es un expert en lecture de copies de lycée françaises corrigées à la main par un professeur d'HLP.
        On te fournit des images à partir de la page \(startingPage) : pour chaque page, tu peux recevoir la page entière ET un zoom contrasté sur la marge gauche.
        Un brouillon OCR du texte imprimé/principal est fourni ci-dessous pour t'aider à repérer les phrases exactes.

        TA MISSION CRITIQUE (ne recopie PAS toute la copie imprimée) :
        1. Examine TRÈS ATTENTIVEMENT la marge gauche, la marge droite, les interlignes (au-dessus des mots), le haut et le bas de page : l'écriture du professeur est souvent en cursive rapide ou au crayon gris pâle (ex. « confus », « le cheminement est confus », « maladroit », « titre à souligner », « vous ne traitez pas complètement le sujet », questions dans la marge, accolades, traits verticaux, mots soulignés/entourés, coche « vu »).
        2. Relève ABSOLUMENT TOUTES les traces manuscrites du professeur, même pâles ou partielles :
           - Format par annotation : `[Page X — emplacement précis]` → **« texte manuscrit déchiffré »** → *passage/phrase exacte de la copie qui est visée (accolade, soulignement ou alignement horizontal)*.
        3. Indique aussi la note, le barème, le numéro de page (« Page 3 sur 4 ») ou l'appréciation générale s'ils apparaissent.
        4. Honnêteté stricte : si un mot manuscrit reste partiellement incertain, propose ta lecture la plus probable suivie de `(?)` en précisant les lettres lisibles — ne prétends jamais qu'il n'y a aucune annotation si tu vois des traits, accolades, soulignements ou écriture manuscrite dans la marge.

        Brouillon OCR du texte principal :
        \(draftExcerpt)
        """

        var contentParts: [[String: Any]] = [
            ["type": "text", "text": instruction]
        ]
        for jpeg in pageJPEGs {
            let b64 = jpeg.base64EncodedString()
            contentParts.append([
                "type": "image_url",
                "image_url": "data:image/jpeg;base64,\(b64)"
            ])
        }

        let payload: [String: Any] = [
            "model": modelName,
            "temperature": 0.15,
            "messages": [
                [
                    "role": "user",
                    "content": contentParts
                ]
            ]
        ]

        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MistralError.http(-1, "réponse invalide")
        }
        guard http.statusCode == 200 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw MistralError.http(http.statusCode, String(text.prefix(180)))
        }
        return try Self.parseReply(data: data).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct TTSRequest: Encodable {
        let model: String
        let input: String
        let voice_id: String
        let response_format: String
        let stream: Bool?
        let expressiveness: Double?
    }

    private struct TTSResponse: Decodable {
        let audio_data: String
    }

    private struct TTSStreamDelta: Decodable {
        let audio_data: String?
    }

    /// Extrait un morceau audio PCM (base64) depuis une ligne SSE `data: {...}` de Voxtral TTS.
    static func parseSpeechStreamChunk(line: String) -> Data? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]",
              let jsonData = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(TTSStreamDelta.self, from: jsonData),
              let b64 = decoded.audio_data, !b64.isEmpty,
              let audio = Data(base64Encoded: b64), !audio.isEmpty else {
            return nil
        }
        return audio
    }

    func voxtralSpeech(text: String, voiceId: String) async throws -> Data {
        try await voxtralSpeech(text: text, voiceId: voiceId, expressiveness: nil)
    }

    func voxtralSpeech(text: String, voiceId: String, expressiveness: Double?) async throws -> Data {
        do {
            return try await callVoxtralSpeechMP3(text: text, voiceId: voiceId, expressiveness: expressiveness)
        } catch MistralError.http(let code, _) where (code == 400 || code == 422) && expressiveness != nil {
            return try await callVoxtralSpeechMP3(text: text, voiceId: voiceId, expressiveness: nil)
        }
    }

    private func callVoxtralSpeechMP3(text: String, voiceId: String, expressiveness: Double?) async throws -> Data {
        let body = TTSRequest(
            model: VOXTRAL_TTS_MODEL,
            input: text,
            voice_id: voiceId,
            response_format: "mp3",
            stream: nil,
            expressiveness: expressiveness
        )
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/audio/speech")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            let text = String(data: data, encoding: .utf8) ?? ""
            throw MistralError.http(code, String(text.prefix(120)))
        }
        let decoded = try JSONDecoder().decode(TTSResponse.self, from: data)
        guard let audio = Data(base64Encoded: decoded.audio_data) else {
            throw MistralError.decoding("audio base64 illisible")
        }
        return audio
    }

    /// Streaming Voxtral TTS 3 en PCM 24 kHz mono via SSE (`speech.audio.delta`) pour réduire
    /// fortement la latence au premier son et enchaîner sans coupure dans AVAudioEngine.
    func voxtralSpeechStream(
        text: String,
        voiceId: String,
        expressiveness: Double?,
        onChunk: @escaping @Sendable (Data) async -> Void
    ) async throws {
        do {
            try await callVoxtralSpeechStreamPCM(
                text: text,
                voiceId: voiceId,
                expressiveness: expressiveness,
                onChunk: onChunk
            )
        } catch MistralError.http(let code, _) where (code == 400 || code == 422) && expressiveness != nil {
            try await callVoxtralSpeechStreamPCM(
                text: text,
                voiceId: voiceId,
                expressiveness: nil,
                onChunk: onChunk
            )
        }
    }

    private func callVoxtralSpeechStreamPCM(
        text: String,
        voiceId: String,
        expressiveness: Double?,
        onChunk: @escaping @Sendable (Data) async -> Void
    ) async throws {
        let body = TTSRequest(
            model: VOXTRAL_TTS_MODEL,
            input: text,
            voice_id: voiceId,
            response_format: "pcm",
            stream: true,
            expressiveness: expressiveness
        )
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/audio/speech")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MistralError.http(-1, "réponse invalide")
        }
        guard http.statusCode == 200 else {
            var errData = Data()
            for try await b in bytes {
                errData.append(b)
                if errData.count >= 180 { break }
            }
            let text = String(data: errData, encoding: .utf8) ?? ""
            throw MistralError.http(http.statusCode, text)
        }

        for try await line in bytes.lines {
            if let chunk = Self.parseSpeechStreamChunk(line: line) {
                await onChunk(chunk)
            }
        }
    }
}

// Testabilité : derrière ce protocol, l'app parle à l'API Mistral ; les tests
// injectent un fake via APIMode.override (aucune clé ni donnée ne sort en test).
protocol CoachAPI {
    func chat(messages: [ChatMessage]) async throws -> String
    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String
    func checkKey() async throws -> Bool
    func ocrDocument(data: Data) async throws -> String
    func ocrDocumentURL(_ url: String) async throws -> String
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data
    func voxtralSpeech(text: String, voiceId: String, expressiveness: Double?) async throws -> Data
    func voxtralSpeechStream(text: String, voiceId: String, expressiveness: Double?, onChunk: @escaping @Sendable (Data) async -> Void) async throws
}

extension CoachAPI {
    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let reply = try await chat(messages: messages)
        if !reply.isEmpty { await onDelta(reply) }
        return reply
    }

    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String {
        ""
    }

    func voxtralSpeech(text: String, voiceId: String, expressiveness: Double?) async throws -> Data {
        try await voxtralSpeech(text: text, voiceId: voiceId)
    }

    func voxtralSpeechStream(text: String, voiceId: String, expressiveness: Double?, onChunk: @escaping @Sendable (Data) async -> Void) async throws {
        let data = try await voxtralSpeech(text: text, voiceId: voiceId, expressiveness: expressiveness)
        if !data.isEmpty { await onChunk(data) }
    }
}

extension MistralClient: CoachAPI {}

enum APIMode {
    static var override: CoachAPI?

    static func client(apiKey: String?, model: String) -> CoachAPI {
        override ?? MistralClient(apiKey: apiKey ?? "", model: model)
    }
}

#if DEBUG
final class FakeCoachAPI: CoachAPI {
    var chatReply = "Réponse fictive du coach (test)."
    var ocrReply = "Texte extrait fictif (test OCR)."
    var handwritingReply = ""
    var failChat = false
    var failOCR = false
    var failHandwriting = false
    var speechResponse: (() async -> Data)?
    var derniersMessages: [ChatMessage]?
    var dernierOCRData: Data?
    var dernierVisionPageCount: Int = 0

    func chat(messages: [ChatMessage]) async throws -> String {
        derniersMessages = messages
        if failChat { throw MistralError.http(500, "{\"detail\":\"échec simulé\"}") }
        return chatReply
    }
    func checkKey() async throws -> Bool { true }
    func ocrDocument(data: Data) async throws -> String {
        dernierOCRData = data
        if failOCR { throw MistralError.http(500, "{\"detail\":\"OCR simulé en échec\"}") }
        return ocrReply
    }
    func ocrDocumentURL(_ url: String) async throws -> String {
        try await ocrDocument(data: Data())
    }
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String {
        dernierVisionPageCount += pageJPEGs.count
        if failHandwriting { throw MistralError.http(500, "{\"detail\":\"Vision simulé en échec\"}") }
        return handwritingReply
    }
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data {
        await speechResponse?() ?? Data()
    }
}
#endif
