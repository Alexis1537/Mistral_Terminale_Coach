import Foundation

enum MistralError: LocalizedError {
    case http(Int, String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .http(let code, let body): return "API \(code) — \(body)"
        case .decoding: return "Réponse illisible"
        }
    }
}

struct MistralClient {
    let apiKey: String
    let model: String

    private struct Msg: Encodable {
        let role: String
        let content: String
    }

    private struct ChatRequest: Encodable {
        let model: String
        let temperature: Double
        let messages: [Msg]
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String
            }
            let message: Message
        }
        let choices: [Choice]
    }

    func chat(messages: [ChatMessage]) async throws -> String {
        var all = [Msg(role: "system", content: SYS_PROMPT)]
        all += messages.map { Msg(role: $0.role.rawValue, content: $0.text) }
        let body = ChatRequest(model: model, temperature: 0.7, messages: all)
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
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
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        return decoded.choices.first?.message.content ?? ""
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
            throw MistralError.decoding
        }
        return audio
    }
}
