import Foundation
import OSLog

private let visionDiagLog = Logger(subsystem: "com.alexisarmstrong.coachhlp", category: "VisionGrade")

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
    /// - le prompt système `SYS_PROMPT` est toujours le premier message, enrichi des éventuels
    ///   blocs `estContexteSysteme` (ton, professeur, Prépabac, mémoire, radar) afin de préserver
    ///   une alternance stricte `system → user → assistant` sans empiler 5–7 messages `user` ;
    /// - seule l'instruction la plus récente (`estInstruction` sur le dernier message)
    ///   part en role "system" ; les anciennes puces redeviennent des messages
    ///   utilisateur pour ne pas ancrer le persona sur un vieux mode (quiz…) ;
    /// - dans les longues sessions (>= 16 messages conversationnels), `POSTURE_RAPPEL` est réinjecté
    ///   en system juste avant le dernier message.
    static func buildMessages(history: [ChatMessage], subject: BacSubject = .hlp) -> [Msg] {
        let baseSysPrompt = subject == .philo ? SYS_PROMPT_PHILO : SYS_PROMPT
        let rappel = subject == .philo ? POSTURE_RAPPEL_PHILO : POSTURE_RAPPEL

        let contextBlocks = history
            .filter(\.estContexteSysteme)
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let conversational = history.filter { !$0.estContexteSysteme }

        let fullSysPrompt = contextBlocks.isEmpty
            ? baseSysPrompt
            : baseSysPrompt + "\n\n" + contextBlocks.joined(separator: "\n\n")

        var all = [Msg(role: "system", content: fullSysPrompt)]
        let dernierIndex = conversational.indices.last
        all += conversational.enumerated().map { index, message in
            let instruction = message.estInstruction && index == dernierIndex
            return Msg(role: instruction ? "system" : message.role.rawValue, content: message.text)
        }
        if conversational.count >= 16, !all.isEmpty {
            all.insert(Msg(role: "system", content: rappel), at: all.count - 1)
        }
        return all
    }

    /// Calibre la température selon la nature du tour pour éliminer la forte variabilité
    /// entre exécutions sur un même devoir :
    /// - analyse de copie corrigée, pièce jointe OCR/Vision ou évaluation JSON structurée → 0.25 (fidèle, stable, reproductible) ;
    /// - échange de coaching standard / quiz → 0.45 (vivant et naturel sans dérive ni hallucination).
    static func recommendedTemperature(for messages: [ChatMessage]) -> Double {
        let analyticalMarkers = [
            "[Pièce jointe :",
            "[Texte extrait des ",
            "[Annotations manuscrites",
            "Consignes d'analyse",
            "objet JSON valide"
        ]
        if messages.contains(where: { msg in analyticalMarkers.contains { msg.text.contains($0) } }) {
            return 0.25
        }
        return 0.45
    }

    /// Ordre de priorité des modèles Vision pour déchiffrer les annotations manuscrites (#86) :
    /// 100 % Mistral Large 4 (`mistral-large-4-0` en priorité, avec `reasoning_effort: "low"` pour
    /// combiner précision phare 1.6B Vision et vitesse ~3–5 s/page, sans jamais passer par Medium).
    static func visionModelCandidates(preferred: String) -> [String] {
        let trimmed = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        var candidates: [String] = []
        if !trimmed.isEmpty,
           !lower.contains("magistral"),
           !lower.contains("ocr"),
           !lower.contains("medium") {
            candidates.append(trimmed)
        }
        for fallback in ["mistral-large-4-0", "mistral-large-latest"] where !candidates.contains(fallback) {
            candidates.append(fallback)
        }
        return candidates
    }

    /// Indique si le modèle accepte le paramètre `reasoning_effort` (`low` / `medium` / `high`).
    private static func supportsLargeReasoningEffort(_ modelName: String) -> Bool {
        let lower = modelName.lowercased()
        return lower.contains("mistral-large-4") || lower == "mistral-large-latest"
    }

    private struct ChatRequest: Encodable {
        let model: String
        let temperature: Double
        let messages: [Msg]
        let stream: Bool?
        let reasoning_effort: String?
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
        try await chat(messages: messages, subject: .hlp)
    }

    func chat(messages: [ChatMessage], subject: BacSubject) async throws -> String {
        let all = Self.buildMessages(history: messages, subject: subject)
        let temp = Self.recommendedTemperature(for: messages)
        return try await sendChatRequest(allMessages: all, temperature: temp)
    }

    /// Appel ciblé avec un prompt système dédié (sans injecter `SYS_PROMPT` du chat principal) :
    /// utilisé par l'Atelier guidé (synthèse Prépabac, échauffement, indice, correction JSON, débrief)
    /// afin d'éviter toute fuite de balises `[ATELIER:...]` / `[CHOIX]` ou de formules du chat général (#75).
    func chatDirect(systemPrompt: String, messages: [ChatMessage], temperature: Double = 0.3) async throws -> String {
        var all: [Msg] = []
        let cleanSys = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanSys.isEmpty {
            all.append(Msg(role: "system", content: cleanSys))
        }
        for m in messages {
            let role = m.estContexteSysteme || m.estInstruction ? "system" : m.role.rawValue
            all.append(Msg(role: role, content: m.text))
        }
        return try await sendChatRequest(
            allMessages: all,
            temperature: temperature,
            reasoningEffort: Self.supportsLargeReasoningEffort(model) ? "low" : nil
        )
    }

    private func sendChatRequest(allMessages: [Msg], temperature: Double, reasoningEffort: String? = nil) async throws -> String {
        do {
            return try await performChatRequest(allMessages: allMessages, temperature: temperature, reasoningEffort: reasoningEffort)
        } catch MistralError.http(let code, _) where (code == 400 || code == 422) && reasoningEffort != nil {
            return try await performChatRequest(allMessages: allMessages, temperature: temperature, reasoningEffort: nil)
        }
    }

    private func performChatRequest(allMessages: [Msg], temperature: Double, reasoningEffort: String?) async throws -> String {
        let body = ChatRequest(model: model, temperature: temperature, messages: allMessages, stream: nil, reasoning_effort: reasoningEffort)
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
        try await chatStream(messages: messages, subject: .hlp, onDelta: onDelta)
    }

    func chatStream(messages: [ChatMessage], subject: BacSubject, onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let all = Self.buildMessages(history: messages, subject: subject)
        let temp = Self.recommendedTemperature(for: messages)
        let effort = Self.supportsLargeReasoningEffort(model) ? "medium" : nil
        do {
            return try await performChatStream(allMessages: all, temperature: temp, reasoningEffort: effort, onDelta: onDelta)
        } catch MistralError.http(let code, _) where (code == 400 || code == 422) && effort != nil {
            return try await performChatStream(allMessages: all, temperature: temp, reasoningEffort: nil, onDelta: onDelta)
        }
    }

    private func performChatStream(
        allMessages: [Msg],
        temperature: Double,
        reasoningEffort: String?,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        let body = ChatRequest(model: model, temperature: temperature, messages: allMessages, stream: true, reasoning_effort: reasoningEffort)
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        let t0 = Date()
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
        var firstTokenMs: Int?
        for try await line in bytes.lines {
            if let delta = Self.parseStreamDelta(line: line) {
                if firstTokenMs == nil {
                    firstTokenMs = Int(Date().timeIntervalSince(t0) * 1000)
                }
                full += delta
                await onDelta(delta)
            }
        }
        let totalMs = Int(Date().timeIntervalSince(t0) * 1000)
        visionDiagLog.notice("chatStream model=\(self.model, privacy: .public) effort=\(reasoningEffort ?? "default", privacy: .public) firstTokenMs=\(firstTokenMs ?? -1) totalMs=\(totalMs) chars=\(full.count)")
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

    /// Passe multimodale (Vision) par page pour déchiffrer l'écriture manuscrite du professeur
    /// dans les marges et interlignes, ancrée sur le brouillon OCR exact de la page.
    /// Respecte le modèle principal configuré (par défaut `mistral-large-4-0`) avec repli sur `mistral-large-latest`.
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int = 1) async throws -> String {
        guard !pageJPEGs.isEmpty else { return "" }
        let candidates = Self.visionModelCandidates(preferred: model)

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
        let draftSection = ocrDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : "\n\nTexte déjà extrait de la copie sur cette page (ancre fiable pour vérifier les auteurs, notions et passages exacts — ne le recopie pas) :\n" + String(ocrDraft.prefix(4_500))

        let headerHint = startingPage == 1
            ? ", image 3 éventuelle = zoom couleur haute résolution sur l'en-tête supérieur où figurent généralement la note et l'appréciation générale"
            : ""
        let instruction = """
        Tu es un expert en lecture de copies de lycée françaises corrigées à la main (HLP ou Philosophie).
        Tu déchiffres UNIQUEMENT les annotations manuscrites du professeur sur la page \(startingPage) (image 1 = page entière, image 2 éventuelle = zoom contrasté sur la marge gauche\(headerHint)). Ne recopie PAS le texte de l'élève.
        Règles strictes de fidélité :
        - **Annotations textuelles uniquement (ne devine PAS une note chiffrée isolée)** : la lecture de la note sur 20 est assurée par un module haute précision dédié. Ne mentionne une note ici QUE si une fraction explicite et parfaitement lisible du type `12,5/20` est écrite en toutes lettres à côté d'une appréciation générale ; n'invente et ne devine JAMAIS un chiffre seul comme `5/20` ou `9/20`.
        - Distingue clairement l'écriture du professeur (marge gauche/droite, interlignes, haut/bas de page, note, barème, appréciation finale, accolades, soulignements commentés) du texte de l'élève.
        - Privilégie les remarques pédagogiques substantielles (appréciation générale, note, remarques sur problématique, plan, argumentation, exemples, précision, conclusion). Ignore les traits ou coches isolés sans texte.
        - ZÉRO INVENTION : ne devine et n'invente JAMAIS un mot, une note, un nom d'auteur ou un titre d'œuvre. Si un mot manuscrit est flou ou douteux, ajoute `(?)` juste après ; s'il est vraiment illisible, écris `[illisible]`. Vérifie toujours que le passage visé correspond réellement au texte OCR ci-dessous.
        - Format concis par puce : `[Page \(startingPage) — emplacement]` → **« texte manuscrit exact »** → *court passage exact de la copie visé*.\(draftSection)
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

        var payload: [String: Any] = [
            "model": modelName,
            "temperature": 0.0,
            "max_tokens": 8000,
            "messages": [
                [
                    "role": "user",
                    "content": contentParts
                ]
            ]
        ]
        if Self.supportsLargeReasoningEffort(modelName) {
            payload["reasoning_effort"] = "low"
        }

        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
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

    /// Parse la réponse JSON du lecteur dédié à la note manuscrite (`grade`, `raw`, `location`, `confidence`) (#84).
    static func parseGradeReadingJSON(_ text: String) -> DetectedGradeReading? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            cleaned = cleaned.replacingOccurrences(of: #"^```[a-zA-Z]*\s*"#, with: "", options: .regularExpression)
            cleaned = cleaned.replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
        }
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}") else { return nil }
        let slice = String(cleaned[start...end])
        guard let data = slice.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let rawStr = (obj["raw"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let location = (obj["location"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let confidence = (obj["confidence"] as? String ?? "medium").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let parsedGrade: Double?
        if let n = obj["grade"] as? NSNumber {
            parsedGrade = n.doubleValue
        } else if let s = obj["grade"] as? String {
            let norm = s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
            parsedGrade = Double(norm) ?? extractGradeOutOf20(from: s)
        } else if !rawStr.isEmpty {
            parsedGrade = extractGradeOutOf20(from: rawStr)
        } else {
            parsedGrade = nil
        }

        guard let grade = parsedGrade, grade >= 0.0, grade <= 20.0 else { return nil }
        return DetectedGradeReading(
            grade: grade,
            raw: rawStr.isEmpty ? formatGradeOutOf20(grade) : rawStr,
            location: location,
            confidence: confidence.isEmpty ? "medium" : confidence
        )
    }

    /// Appel Vision ultra-focalisé 100 % Mistral Large 4 (`mistral-large-4-0`, `reasoning_effort: "low"`,
    /// `max_tokens: 12000` afin que les `reasoning_tokens` ne tronquent JAMAIS la réponse JSON en cours de réflexion,
    /// `temperature: 0.0`) dédié UNIQUEMENT à lire la note manuscrite du professeur sur les zooms haute résolution (#84 / #86 / #88).
    func detectHomeworkGrade(crops: [(label: String, jpeg: Data)]) async throws -> DetectedGradeReading? {
        guard !crops.isEmpty else { return nil }
        // Reste strictement sur Mistral Large 4 (avec 1 tentative de secours sur le même modèle en cas d'aléa réseau),
        // sans jamais rétrograder vers Large 3 (`mistral-large-latest`), nettement moins précis sur les petits chiffres.
        let candidates = ["mistral-large-4-0", "mistral-large-4-0"]
        let labelsList = crops.enumerated().map { "\($0.offset + 1). \($0.element.label)" }.joined(separator: "\n")
        let instruction = """
        Tu es un lecteur expert spécialisé UNIQUEMENT dans la lecture de la note manuscrite attribuée par un professeur sur une copie de lycée française (HLP ou Philosophie).
        Voici \(crops.count) zooms haute résolution couleur :
        \(labelsList)

        Ta seule mission : repérer la NOTE sur 20 écrite à la main par le professeur (stylo rouge, bleu, vert, noir ou crayon gris).
        Indices fréquents sur les copies françaises (examine attentivement **tout le tiers supérieur** — gauche, centre et droite — ainsi que la vue entière) :
        - Fraction classique ou diagonale (`9/20`, `11,5/20`, `10.5 / 20`, barre horizontale `11` au-dessus de `20`) ;
        - **Chiffre ou nombre seul manuscrit** (parfois petit, en stylo rouge, bleu, vert, noir ou crayon gris) **n'importe où dans le tiers supérieur** (haut-gauche près de l'agrafe ou du nom, haut-centre sous l'en-tête/titre, haut-droit dans une case ou en marge, ou entouré/souligné près de l'appréciation générale) — sans forcément écrire `/20` ;
        - Deux sous-notes `/10` + `/10` (ex. `4,5/10` + `6/10` → somme `10.5`).
        Vigilance graphique essentielle :
        - Les photos peuvent être dans le désordre (la vraie Page 1 peut être la dernière photo !). Appuie-toi en priorité sur les **zooms très serrés** où chaque trait est agrandi.
        - Examine minutieusement la forme exacte du chiffre : distingue bien **`9`** (boucle fermée en haut + tige descendante vers la gauche/bas) de **`5`** (barre horizontale droite en haut + panse ouverte vers la gauche en bas), de **`4`** et de **`8`**.
        - Ignore les numéros de page (`Page 1 sur 4`), les dates (`07/11/2026`), les années (`1791`, `2025`), les numéros de classe (`Tle 1`) et les chiffres imprimés.
        N'invente JAMAIS une note si aucun chiffre manuscrit de note n'est visible.

        Réponds UNIQUEMENT par un objet JSON valide :
        {"grade": 11.5, "raw": "11,5/20", "location": "haut-gauche page 1", "confidence": "high"}
        Si aucune note n'est visible sur aucun zoom :
        {"grade": null, "raw": "", "location": "", "confidence": "none"}
        """

        var contentParts: [[String: Any]] = [["type": "text", "text": instruction]]
        for crop in crops {
            contentParts.append([
                "type": "image_url",
                "image_url": "data:image/jpeg;base64,\(crop.jpeg.base64EncodedString())"
            ])
        }

        var lastError: Error?
        for modelName in candidates {
            let t0 = Date()
            var payload: [String: Any] = [
                "model": modelName,
                "temperature": 0.0,
                "max_tokens": 12000,
                "response_format": ["type": "json_object"],
                "messages": [
                    ["role": "user", "content": contentParts]
                ]
            ]
            if Self.supportsLargeReasoningEffort(modelName) {
                payload["reasoning_effort"] = "low"
            }
            var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 32
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let elapsedMs = Int(Date().timeIntervalSince(t0) * 1000)
                guard let http = response as? HTTPURLResponse else {
                    throw MistralError.http(-1, "réponse invalide")
                }
                guard http.statusCode == 200 else {
                    let text = String(data: data, encoding: .utf8) ?? ""
                    visionDiagLog.error("gradeReader model=\(modelName, privacy: .public) http=\(http.statusCode) ms=\(elapsedMs)")
                    throw MistralError.http(http.statusCode, String(text.prefix(180)))
                }
                let reply = try Self.parseReply(data: data)
                let reading = Self.parseGradeReadingJSON(reply)
                let gradeStatus = reading.map { String(format: "%.2f", $0.grade) } ?? "none"
                let conf = reading?.confidence ?? "none"
                let finishMeta: String = {
                    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
                    let fr = ((obj["choices"] as? [[String: Any]])?.first?["finish_reason"] as? String) ?? "?"
                    let ct = ((obj["usage"] as? [String: Any])?["completion_tokens"] as? Int) ?? -1
                    return " finish=\(fr) outTok=\(ct)"
                }()
                visionDiagLog.notice("gradeReader model=\(modelName, privacy: .public) http=200 ms=\(elapsedMs) crops=\(crops.count) first=\(crops.first?.label ?? "", privacy: .public) replyLen=\(reply.count)\(finishMeta, privacy: .public) grade=\(gradeStatus, privacy: .public) conf=\(conf, privacy: .public)")
                if reading != nil || !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return reading
                }
            } catch {
                let elapsedMs = Int(Date().timeIntervalSince(t0) * 1000)
                visionDiagLog.error("gradeReader model=\(modelName, privacy: .public) failed ms=\(elapsedMs) err=\(error.localizedDescription, privacy: .public)")
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return nil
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
        let safeExpr = expressiveness.map { min(1.55, max(0.85, $0)) }
        let body = TTSRequest(
            model: VOXTRAL_TTS_MODEL,
            input: text,
            voice_id: voiceId,
            response_format: "mp3",
            stream: nil,
            expressiveness: safeExpr
        )
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/audio/speech")!)
        request.httpMethod = "POST"
        // Benchmark live (#82) : en HTTP/2 séquentiel, un segment MP3 (~66 Ko) répond en 1,2–1,6 s.
        // Forcer HTTP/2 évite les coupures QUIC/HTTP/3 (-1017) et un timeout de 14 s permet de relancer vite si un worker ralentit.
        request.timeoutInterval = 14
        request.assumesHTTP3Capable = false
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
        let safeExpr = expressiveness.map { min(1.55, max(0.85, $0)) }
        let body = TTSRequest(
            model: VOXTRAL_TTS_MODEL,
            input: text,
            voice_id: voiceId,
            response_format: "pcm",
            stream: true,
            expressiveness: safeExpr
        )
        var request = URLRequest(url: URL(string: "https://api.mistral.ai/v1/audio/speech")!)
        request.httpMethod = "POST"
        // Benchmark live (#82) : en HTTP/2 séquentiel, un segment MP3 (~66 Ko) répond en 1,2–1,6 s.
        // Forcer HTTP/2 évite les coupures QUIC/HTTP/3 (-1017) et un timeout de 14 s permet de relancer vite si un worker ralentit.
        request.timeoutInterval = 14
        request.assumesHTTP3Capable = false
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

/// Résultat structuré du lecteur Vision dédié à la note manuscrite (/20) (#84).
struct DetectedGradeReading: Equatable, Sendable {
    let grade: Double
    let raw: String
    let location: String
    let confidence: String
}

// Testabilité : derrière ce protocol, l'app parle à l'API Mistral ; les tests
// injectent un fake via APIMode.override (aucune clé ni donnée ne sort en test).
protocol CoachAPI {
    func chat(messages: [ChatMessage]) async throws -> String
    func chat(messages: [ChatMessage], subject: BacSubject) async throws -> String
    func chatDirect(systemPrompt: String, messages: [ChatMessage], temperature: Double) async throws -> String
    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String
    func chatStream(messages: [ChatMessage], subject: BacSubject, onDelta: @escaping @Sendable (String) async -> Void) async throws -> String
    func checkKey() async throws -> Bool
    func ocrDocument(data: Data) async throws -> String
    func ocrDocumentURL(_ url: String) async throws -> String
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String
    func detectHomeworkGrade(crops: [(label: String, jpeg: Data)]) async throws -> DetectedGradeReading?
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data
    func voxtralSpeech(text: String, voiceId: String, expressiveness: Double?) async throws -> Data
    func voxtralSpeechStream(text: String, voiceId: String, expressiveness: Double?, onChunk: @escaping @Sendable (Data) async -> Void) async throws
}

extension CoachAPI {
    func chat(messages: [ChatMessage], subject: BacSubject) async throws -> String {
        try await chat(messages: messages)
    }

    func chatDirect(systemPrompt: String, messages: [ChatMessage], temperature: Double) async throws -> String {
        try await chat(messages: messages)
    }

    func chatStream(messages: [ChatMessage], onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let reply = try await chat(messages: messages)
        if !reply.isEmpty { await onDelta(reply) }
        return reply
    }

    func chatStream(messages: [ChatMessage], subject: BacSubject, onDelta: @escaping @Sendable (String) async -> Void) async throws -> String {
        let reply = try await chat(messages: messages, subject: subject)
        if !reply.isEmpty { await onDelta(reply) }
        return reply
    }

    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String {
        ""
    }

    func voxtralSpeech(text: String, voiceId: String, expressiveness: Double?) async throws -> Data {
        try await voxtralSpeech(text: text, voiceId: voiceId)
    }

    func detectHomeworkGrade(crops: [(label: String, jpeg: Data)]) async throws -> DetectedGradeReading? {
        nil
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
    private let lock = NSLock()
    var chatReply = "Réponse fictive du coach (test)."
    var ocrReply = "Texte extrait fictif (test OCR)."
    var handwritingReply = ""
    var failChat = false
    var failOCR = false
    var failHandwriting = false
    var speechResponse: (() async -> Data)?
    var derniersMessages: [ChatMessage]?
    var dernierSystemPromptDirect: String?
    var dernierSubject: BacSubject = .hlp
    var dernierOCRData: Data?
    var dernierVisionPageCount: Int = 0
    var dernierGradeCropCount: Int = 0
    var detectedGradeReply: DetectedGradeReading?
    /// File de réponses pour detectHomeworkGrade : chaque appel dépile un élément (#89) ;
    /// si la file est vide, c'est `detectedGradeReply` qui est renvoyé.
    var detectedGradeReplies: [DetectedGradeReading?] = []
    var gradeCallCount: Int = 0
    var gradeCropCounts: [Int] = []
    var derniersOCRDrafts: [Int: String] = [:]

    func chat(messages: [ChatMessage]) async throws -> String {
        try await chat(messages: messages, subject: .hlp)
    }

    func chat(messages: [ChatMessage], subject: BacSubject) async throws -> String {
        lock.withLock {
            derniersMessages = messages
            dernierSubject = subject
        }
        if failChat { throw MistralError.http(500, "{\"detail\":\"échec simulé\"}") }
        return chatReply
    }

    func chatDirect(systemPrompt: String, messages: [ChatMessage], temperature: Double) async throws -> String {
        lock.withLock {
            dernierSystemPromptDirect = systemPrompt
            derniersMessages = messages
        }
        if failChat { throw MistralError.http(500, "{\"detail\":\"échec simulé\"}") }
        return chatReply
    }
    func checkKey() async throws -> Bool { true }
    func ocrDocument(data: Data) async throws -> String {
        lock.withLock { dernierOCRData = data }
        if failOCR { throw MistralError.http(500, "{\"detail\":\"OCR simulé en échec\"}") }
        return ocrReply
    }
    func ocrDocumentURL(_ url: String) async throws -> String {
        try await ocrDocument(data: Data())
    }
    func decipherMarkedHomework(pageJPEGs: [Data], ocrDraft: String, startingPage: Int) async throws -> String {
        lock.withLock {
            dernierVisionPageCount += pageJPEGs.count
            derniersOCRDrafts[startingPage] = ocrDraft
        }
        if failHandwriting { throw MistralError.http(500, "{\"detail\":\"Vision simulé en échec\"}") }
        return handwritingReply
    }
    func detectHomeworkGrade(crops: [(label: String, jpeg: Data)]) async throws -> DetectedGradeReading? {
        lock.withLock {
            dernierGradeCropCount = crops.count
            gradeCallCount += 1
            gradeCropCounts.append(crops.count)
        }
        return lock.withLock {
            if !detectedGradeReplies.isEmpty { return detectedGradeReplies.removeFirst() }
            return detectedGradeReply
        }
    }
    func voxtralSpeech(text: String, voiceId: String) async throws -> Data {
        await speechResponse?() ?? Data()
    }
}
#endif
