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
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(OCRRequest(model: MISTRAL_OCR_MODEL, document: document))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            let text = String(data: data, encoding: .utf8) ?? ""
            throw MistralError.http(code, String(text.prefix(120)))
        }
        let decoded = try JSONDecoder().decode(OCRResponse.self, from: data)
        return decoded.pages.map { $0.markdown }.joined(separator: "\n\n---\n\n")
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

    private struct TTSRequest: Encodable {
        let model: String
        let input: String
        let voice_id: String
        let response_format: String
    }

    private struct TTSResponse: Decodable {
        let audio_data: String
    }

    func voxtralSpeech(text: String, voiceId: String) async throws -> Data {
        let body = TTSRequest(
            model: VOXTRAL_TTS_MODEL,
            input: text,
            voice_id: voiceId,
            response_format: "mp3"
        )
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/audio/speech")!)
        request.httpMethod = "POST"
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
}

// Testabilité : derrière ce protocol, l'app parle à l'API Mistral ; les tests
// injectent un fake via APIMode.override (aucune clé ni donnée ne sort en test).
protocol CoachAPI {
    func chat(messages: [ChatMessage]) async throws -> String
    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String
    func checkKey() async throws -> Bool
    func ocrDocument(data: Data) async throws -> String
    func ocrDocumentURL(_ url: String) async throws -> String
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data
}

extension CoachAPI {
    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let reply = try await chat(messages: messages)
        if !reply.isEmpty { await onDelta(reply) }
        return reply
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
    var failChat = false
    var failOCR = false
    var speechResponse: (() async -> Data)?
    var derniersMessages: [ChatMessage]?

    func chat(messages: [ChatMessage]) async throws -> String {
        derniersMessages = messages
        if failChat { throw MistralError.http(500, "{\"detail\":\"échec simulé\"}") }
        return chatReply
    }
    func checkKey() async throws -> Bool { true }
    func ocrDocument(data: Data) async throws -> String {
        if failOCR { throw MistralError.http(500, "{\"detail\":\"OCR simulé en échec\"}") }
        return "Texte extrait fictif (test OCR)."
    }
    func ocrDocumentURL(_ url: String) async throws -> String {
        try await ocrDocument(data: Data())
    }
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data {
        await speechResponse?() ?? Data()
    }
}
#endif
