import Foundation
import PDFKit

// MARK: - Modèles de sources et de vérification (F13 + Spécification Mac)

enum DocumentKind: String, Codable, Equatable {
    case officialRule = "règle officielle d'épreuve"
    case officialGuidance = "ressource officielle éduscol"
    case examPaper = "sujet d'annale (sans corrigé officiel)"
    case practicePaperWithCommentary = "sujet zéro d'entraînement commenté (pas un corrigé officiel d'une session)"
    case officialCorrection = "corrigé officiel"
    case openEncyclopedia = "source encyclopédique ouverte (Wikipédia)"
}

/// Référence vérifiée compacte, persistable sur un message du chat pour inspection
/// sans interrompre la conversation ni être lue à voix haute.
struct VerifiedReference: Codable, Equatable, Identifiable {
    var id: String { url }
    let title: String
    let url: String
    let kindLabel: String
    let sessionLabel: String
    let excerpt: String
}

enum RuleStatus: Equatable {
    case active(fromSession: Int)
    case superseded(replacedBy: String)
}

struct OfficialSourceDescriptor: Equatable {
    let id: String
    /// Identifiant canonique du texte : deux liens ou copies du même texte
    /// partagent le même `canonicalDocumentID` et ne comptent que pour UNE source (F13).
    let canonicalDocumentID: String
    let title: String
    let url: URL
    let kind: DocumentKind
    let status: RuleStatus
    let sessionLabel: String
    let topics: [String]
}

struct SupportingPassage: Equatable {
    let source: OfficialSourceDescriptor
    let excerpt: String
    let fetchedLive: Bool
}

enum VerificationStatus: Equatable {
    case verified(independentSourceCount: Int)
    case partial(independentSourceCount: Int, reason: String)
    case contradictory(reason: String)
    case unverifiable(reason: String)
}

struct EvidenceBundle: Equatable {
    let sanitizedQuery: String
    let status: VerificationStatus
    let supportingPassages: [SupportingPassage]
    let discardedSuperseded: [OfficialSourceDescriptor]
    let notice: String?

    var references: [VerifiedReference] {
        supportingPassages.map {
            VerifiedReference(
                title: $0.source.title,
                url: $0.source.url.absoluteString,
                kindLabel: $0.source.kind.rawValue,
                sessionLabel: $0.source.sessionLabel,
                excerpt: $0.excerpt
            )
        }
    }

    /// Bloc prêt à être injecté dans le contexte du coach (jamais lu mot à mot,
    /// synthétisé en français clair avec références vérifiables après l'explication).
    func formatForCoachPrompt() -> String {
        var lines: [String] = []
        lines.append("[Vérification documentaire — requête générique : « \(sanitizedQuery) »]")
        switch status {
        case .verified(let count):
            lines.append("Statut F13 : VÉRIFIÉ (\(count) sources indépendantes actives).")
        case .partial(let count, let reason):
            lines.append("Statut F13 : PARTIEL (\(count) source(s) indépendante(s)) — \(reason)")
            lines.append("Consigne : dis clairement ce qui est établi et ce qui reste à vérifier. N'invente aucune deuxième source.")
        case .contradictory(let reason):
            lines.append("Statut F13 : CONTRADICTOIRE — \(reason)")
            lines.append("Consigne : signale explicitement la contradiction entre les sources (« Je n'ai pas pu vérifier ce point de façon univoque »), ne tranche pas arbitrairement et indique ce que l'élève peut quand même travailler.")
        case .unverifiable(let reason):
            lines.append("Statut F13 : NON VÉRIFIABLE — \(reason)")
            lines.append("Consigne : dis honnêtement « Je n'ai pas pu vérifier ce point » (sans inventer de titre, lien, citation, corrigé ou barème), puis précise ce que tu peux quand même aider à travailler.")
        }
        if !discardedSuperseded.isEmpty {
            lines.append("Documents anciens écartés (ne pas les appliquer à la session 2027) :")
            for doc in discardedSuperseded {
                if case .superseded(let replacement) = doc.status {
                    lines.append("- \(doc.title) — remplacé par \(replacement)")
                }
            }
        }
        if !supportingPassages.isEmpty {
            lines.append("Passages vérifiés à synthétiser (chaque affirmation factuelle doit s'appuyer sur un passage ci-dessous ; cite les références brièvement après l'explication) :")
            for item in supportingPassages {
                lines.append("- [\(item.source.kind.rawValue) | \(item.source.sessionLabel)] \(item.source.title) (\(item.source.url.absoluteString))")
                lines.append("  Extrait : « \(item.excerpt) »")
            }
        }
        if let notice, !notice.isEmpty {
            lines.append("Note d'usage : \(notice)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Transport injectable (live URLSession ou fake en test)

protocol EvidenceFetcher: Sendable {
    func fetchText(from url: URL) async throws -> String
}

struct URLSessionEvidenceFetcher: EvidenceFetcher {
    func fetchText(from url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("CoachHLP-Mac/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw URLError(.badServerResponse, userInfo: ["statusCode": code])
        }
        let mime = (http.mimeType ?? "").lowercased()
        let isPDF = mime.contains("pdf") || url.pathExtension.lowercased() == "pdf" || data.starts(with: Data("%PDF".utf8))
        if isPDF {
            if let pdf = PDFDocument(data: data), let text = pdf.string, !text.isEmpty {
                return text
            }
            throw URLError(.cannotDecodeContentData)
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return Self.stripHTML(html)
    }

    static func stripHTML(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: #"(?is)<(script|style|noscript)[^>]*>.*?</\1>"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?s)<[^>]+>"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&rsquo;", with: "’")
        s = s.replacingOccurrences(of: "&laquo;", with: "«")
        s = s.replacingOccurrences(of: "&raquo;", with: "»")
        s = s.replacingOccurrences(of: "&eacute;", with: "é")
        s = s.replacingOccurrences(of: "&egrave;", with: "è")
        s = s.replacingOccurrences(of: "&ecirc;", with: "ê")
        s = s.replacingOccurrences(of: "&agrave;", with: "à")
        s = s.replacingOccurrences(of: "&ccedil;", with: "ç")
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Registre officiel HLP & moteur de recherche/vérification

enum EvidenceLookupMode {
    static var overrideFetcher: EvidenceFetcher?

    static func fetcher() -> EvidenceFetcher {
        overrideFetcher ?? URLSessionEvidenceFetcher()
    }
}

struct EvidenceLookupService {
    /// Sources officielles recensées dans la spécification Mac (session 2027).
    static let registry: [OfficialSourceDescriptor] = [
        OfficialSourceDescriptor(
            id: "bo-2027-note",
            canonicalDocumentID: "MENE2622659N",
            title: "Note de service HLP applicable à partir de la session 2027 (BO Hebdo 4 / MENE2622659N)",
            url: URL(string: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N")!,
            kind: .officialRule,
            status: .active(fromSession: 2027),
            sessionLabel: "Session 2027+",
            topics: ["règle", "session", "2027", "bac", "épreuve", "note de service", "bo", "barème", "échelle", "essai", "interprétation", "durée", "coefficient"]
        ),
        OfficialSourceDescriptor(
            id: "eduscol-hlp-hub",
            canonicalDocumentID: "eduscol-5805-hub",
            title: "Ressources HLP éduscol (page officielle renvoyant à la note 2027)",
            url: URL(string: "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g")!,
            kind: .officialGuidance,
            status: .active(fromSession: 2027),
            sessionLabel: "Session 2027+",
            topics: ["règle", "session", "2027", "bac", "épreuve", "programme", "éduscol", "eduscol", "bo"]
        ),
        OfficialSourceDescriptor(
            id: "eduscol-attendus",
            canonicalDocumentID: "eduscol-attendus-hlp",
            title: "Éduscol — Les attendus des épreuves et éléments d'évaluation HLP",
            url: URL(string: "https://eduscol.education.gouv.fr/sites/default/files/document/ra19lyceeg1-thlpattendus-epreuveselements-evaluation1205353pdf-83928.pdf")!,
            kind: .officialGuidance,
            status: .active(fromSession: 2020),
            sessionLabel: "Attendus officiels HLP",
            topics: ["essai", "trois parties", "dissertation", "interprétation", "attendus", "évaluation", "critères", "barème", "échelle", "règle"]
        ),
        OfficialSourceDescriptor(
            id: "old-definition-superseded",
            canonicalDocumentID: "nds-consolidee-102114",
            title: "Ancienne définition consolidée de l'épreuve du bac HLP (antérieure à 2027)",
            url: URL(string: "https://eduscol.education.gouv.fr/sites/default/files/document/nds-consolidee-definition-epreuve-bac-hlp-102114.pdf")!,
            kind: .officialRule,
            status: .superseded(replacedBy: "MENE2622659N (applicable à partir de la session 2027)"),
            sessionLabel: "Ancienne version (écartée)",
            topics: ["règle", "session", "2027", "ancienne", "épreuve", "définition"]
        ),
        OfficialSourceDescriptor(
            id: "sujet-zero-2",
            canonicalDocumentID: "eduscol-sujet-zero-2",
            title: "Éduscol — Sujet zéro n°2 commenté HLP",
            url: URL(string: "https://eduscol.education.gouv.fr/document/24361/download")!,
            kind: .practicePaperWithCommentary,
            status: .active(fromSession: 2020),
            sessionLabel: "Sujet zéro d'entraînement",
            topics: ["corrigé", "sujet zéro", "sujet 0", "valorisait", "éléments d'évaluation", "annale", "sujet"]
        ),
        OfficialSourceDescriptor(
            id: "bo-philo-programme",
            canonicalDocumentID: "MENE1921238A",
            title: "Programme de philosophie — Terminale voie générale (BO spécial n° 8, 25-7-2019, MENE1921238A)",
            url: URL(string: "https://www.education.gouv.fr/bo/19/Special8/MENE1921238A.htm")!,
            kind: .officialRule,
            status: .active(fromSession: 2021),
            sessionLabel: "Philosophie Tronc commun",
            topics: ["philosophie", "philo", "tronc commun", "17 notions", "repères", "auteurs", "programme", "dissertation", "explication de texte"]
        ),
        OfficialSourceDescriptor(
            id: "eduscol-philo-hub",
            canonicalDocumentID: "eduscol-philo-voie-g",
            title: "Éduscol — Programmes et ressources en philosophie (voie générale)",
            url: URL(string: "https://eduscol.education.gouv.fr/1710/programmes-et-ressources-en-philosophie-voie-g")!,
            kind: .officialGuidance,
            status: .active(fromSession: 2021),
            sessionLabel: "Philosophie Tronc commun",
            topics: ["philosophie", "philo", "tronc commun", "repères", "dissertation", "explication de texte", "épreuve", "coefficient", "éduscol"]
        )
    ]

    /// Détermine si le message demande un fait vérifiable (règle d'épreuve, session, corrigé
    /// d'annale/sujet zéro, vérification explicite) justifiant une recherche documentaire.
    /// Ne se déclenche JAMAIS pour une demande d'analyse de la copie/devoir de l'élève
    /// (« analyse mon devoir corrigé », « regarde ma copie ») sauf question réglementaire explicite.
    static func needsLookup(for message: String) -> Bool {
        let m = message.lowercased()
        let declencheursOfficielsForts = [
            "session du bac", "session 2027", "encore celle", "toujours valable",
            "note de service", "bulletin officiel", "éduscol", "eduscol",
            "définition de l'épreuve", "trois parties", "sujet zéro", "sujet 0",
            "valorisait", "barème", "échelle d'évaluation", "coefficient",
            "source officielle", "corrigé officiel", "corrigé du bac"
        ]
        if declencheursOfficielsForts.contains(where: { m.contains($0) }) {
            return true
        }
        // Si l'élève parle de son propre devoir/copie, pas de recherche officielle.
        let indicesDevoirEleve = [
            "mon devoir", "ce devoir", "devoir corrigé", "ma copie",
            "mes pages", "annotations du prof", "mon professeur", "ma prof"
        ]
        if indicesDevoirEleve.contains(where: { m.contains($0) }) {
            return false
        }
        let declencheursContextuels = ["règle", "le corrigé", "vérifie"]
        return declencheursContextuels.contains { m.contains($0) }
    }

    static let phrasesAttenteReflexion: [String] = [
        "Je regarde ça.",
        "Un instant.",
        "Je prépare ça.",
        "Deux secondes, j'arrive."
    ]

    static let phrasesAttenteCopie: [String] = [
        "Je parcours ta copie.",
        "Je regarde tes pages et les remarques du prof.",
        "Je lis ta copie, j'arrive.",
        "Je regarde ce que ta prof a noté."
    ]

    static let phrasesAttenteRegle: [String] = [
        "Je vérifie la règle officielle pour ta session.",
        "Je consulte les textes officiels, un instant.",
        "Un instant, je vérifie les textes de référence.",
        "Je regarde les consignes officielles pour ta session."
    ]

    static let phrasesAttenteSujet: [String] = [
        "Je vérifie le sujet officiel, un instant.",
        "Je regarde les éléments d'évaluation sur ce sujet.",
        "Je consulte la référence du sujet, j'arrive.",
        "Un instant, je vérifie les attendus de ce sujet."
    ]

    /// Décide si une brève phrase d'attente est pertinente pour ce message et après quel délai.
    /// - Questions simples / courtes / réponses rapides / choix cliqués : `nil` (aucun remplissage).
    /// - Devoir ou copie jointe : délai 2,0 s avec phrase dédiée à la lecture de la copie.
    /// - Question analytique plus longue : délai 2,8 s avec phrase très sobre (« Je regarde ça. »).
    static func fillerPlan(for message: String, hasAttachment: Bool, dernierePhrase: String? = nil) -> (delayNs: UInt64, phrase: String)? {
        if hasAttachment {
            return (2_000_000_000, choisirPhrase(dans: phrasesAttenteCopie, sauf: dernierePhrase))
        }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let mots = trimmed.split { $0.isWhitespace || $0.isNewline }

        // Aucun remplissage sur les salutations, réponses courtes, choix cliqués ou demandes simples.
        let simples = [
            "bonjour", "salut", "coucou", "merci", "oui", "non", "d'accord", "ok",
            "option a", "option b", "option c", "option d",
            "plus de détails", "va plus dans le détail", "continue", "suivant", "qui es-tu"
        ]
        if mots.count < 10 || simples.contains(where: { lower.hasPrefix($0) }) {
            return nil
        }

        // Seulement si la question est réellement substantielle / analytique ET que le modèle met > 2,8 s.
        return (2_800_000_000, choisirPhrase(dans: phrasesAttenteReflexion, sauf: dernierePhrase))
    }

    private static func choisirPhrase(dans pool: [String], sauf derniere: String?) -> String {
        let candidates = pool.filter { $0 != derniere }
        return (candidates.isEmpty ? pool : candidates).randomElement() ?? pool[0]
    }

    /// Phrase brève et honnête prononcée en mode vocal avant une recherche longue
    /// (varie d'un tour à l'autre et n'avance aucun fait encore incertain).
    static func phraseAttente(pour message: String, dernierePhrase: String? = nil) -> String {
        let m = message.lowercased()
        if m.contains("corrigé") || m.contains("sujet zéro") || m.contains("sujet 0") || m.contains("valorisait") {
            return choisirPhrase(dans: phrasesAttenteSujet, sauf: dernierePhrase)
        }
        if m.contains("session") || m.contains("règle") || m.contains("barème") || m.contains("trois parties") {
            return choisirPhrase(dans: phrasesAttenteRegle, sauf: dernierePhrase)
        }
        return choisirPhrase(dans: phrasesAttenteReflexion, sauf: dernierePhrase)
    }

    /// Phrase brève prononcée si la réflexion dépasse ~1,5 s sans recherche documentaire.
    static func phraseReflexion(dernierePhrase: String? = nil) -> String {
        choisirPhrase(dans: phrasesAttenteReflexion, sauf: dernierePhrase)
    }

    /// Produit une requête générique sûre : supprime toute copie, pièce jointe OCR,
    /// adresse mail, citation longue ou donnée personnelle avant toute recherche publique.
    static func sanitizeQuery(from rawMessage: String) -> String {
        var s = rawMessage
        // Supprime tout bloc de pièce jointe OCR / copie de devoir éventuellement attaché.
        for marker in ["[Pièce jointe :", "[Devoir corrigé", "[Texte extrait des ", "[Annotations manuscrites"] {
            if let range = s.range(of: marker) {
                s = String(s[..<range.lowerBound])
            }
        }
        // Supprime adresses e-mail et numéros longs.
        s = s.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b\d{6,}\b"#, with: "", options: .regularExpression)
        // Supprime les passages entre guillemets longs (extraits de copie).
        s = s.replacingOccurrences(of: "[«\"][^»\"]{40,}[»\"]", with: "", options: .regularExpression)
        // Supprime les mentions de notes personnelles (« j'ai eu 9/20 ») ou prénoms introduits par « je m'appelle ».
        s = s.replacingOccurrences(of: #"(?i)je m['’]appelle\s+[A-Za-zÀ-ÿ-]+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)j['’]ai\s+eu\s+\d+(?:[.,]\d+)?\s*/\s*20"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 120 {
            s = String(s.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.isEmpty ? "bac HLP terminale règles officielles" : s
    }

    /// Sélectionne les sources candidates pertinentes pour une requête,
    /// en séparant les sources actives des documents anciens à écarter.
    static func selectCandidates(for query: String, registry: [OfficialSourceDescriptor] = Self.registry) -> (active: [OfficialSourceDescriptor], superseded: [OfficialSourceDescriptor]) {
        let q = query.lowercased()
        let matched = registry.filter { doc in
            doc.topics.contains { q.contains($0) }
        }
        var active: [OfficialSourceDescriptor] = []
        var superseded: [OfficialSourceDescriptor] = []
        for doc in matched {
            switch doc.status {
            case .active: active.append(doc)
            case .superseded: superseded.append(doc)
            }
        }
        return (active, superseded)
    }

    /// Extrait un court passage pertinent autour des mots-clés de la requête.
    static func extractSupportingExcerpt(from documentText: String, query: String, maxChars: Int = 360) -> String? {
        let clean = documentText
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 20 else { return nil }
        let stopWords: Set<String> = ["dans", "pour", "avec", "sans", "plus", "comme", "cette", "elle", "sont", "mais", "tout", "faire", "quoi", "quel", "quelle", "est-ce"]
        let tokens = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && !stopWords.contains($0) }
        let lower = clean.lowercased()
        for token in tokens {
            if let range = lower.range(of: token) {
                let offset = lower.distance(from: lower.startIndex, to: range.lowerBound)
                let startOffset = max(0, offset - 80)
                let start = clean.index(clean.startIndex, offsetBy: startOffset)
                let end = clean.index(start, offsetBy: min(maxChars, clean.distance(from: start, to: clean.endIndex)))
                return String(clean[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let end = clean.index(clean.startIndex, offsetBy: min(maxChars, clean.count))
        return String(clean[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Construit l'URL de recherche Wikipédia FR (requête générique uniquement).
    static func wikipediaSearchURL(for sanitizedQuery: String) -> URL? {
        var comps = URLComponents(string: "https://fr.wikipedia.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: sanitizedQuery),
            URLQueryItem(name: "srlimit", value: "2"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "utf8", value: "1")
        ]
        return comps?.url
    }

    /// Analyse la réponse JSON de l'API Wikipédia FR en passages vérifiables.
    static func parseWikipediaSearch(jsonText: String) -> [SupportingPassage] {
        guard let data = jsonText.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let results = query["search"] as? [[String: Any]] else {
            return []
        }
        return results.compactMap { item -> SupportingPassage? in
            guard let title = item["title"] as? String, !title.isEmpty,
                  let snippetRaw = item["snippet"] as? String else { return nil }
            let snippet = URLSessionEvidenceFetcher.stripHTML(snippetRaw)
            guard snippet.count >= 20 else { return nil }
            let slug = title.replacingOccurrences(of: " ", with: "_")
            let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
            guard let url = URL(string: "https://fr.wikipedia.org/wiki/\(encoded)") else { return nil }
            let descriptor = OfficialSourceDescriptor(
                id: "wiki-\(slug.lowercased())",
                canonicalDocumentID: "wikipedia-fr:\(slug.lowercased())",
                title: "Wikipédia — \(title)",
                url: url,
                kind: .openEncyclopedia,
                status: .active(fromSession: 2020),
                sessionLabel: "Source ouverte vérifiée",
                topics: []
            )
            return SupportingPassage(source: descriptor, excerpt: snippet, fetchedLive: true)
        }
    }

    /// Détecte une contradiction directe entre deux passages actifs (ex. obligation vs absence
    /// d'obligation sur un plan imposé, ou durées/coefficients incompatibles).
    static func detectContradiction(in passages: [SupportingPassage]) -> String? {
        guard passages.count >= 2 else { return nil }
        let lowers = passages.map { $0.excerpt.lowercased() }
        let saysMandatory = lowers.contains { $0.contains("obligatoire") && !$0.contains("pas obligatoire") && !$0.contains("non obligatoire") }
        let saysNotMandatory = lowers.contains { $0.contains("pas obligatoire") || $0.contains("non obligatoire") || $0.contains("sans plan imposé") }
        if saysMandatory && saysNotMandatory {
            return "Deux sources consultées se contredisent sur le caractère obligatoire de cette règle."
        }
        let durations: Set<String> = Set(lowers.compactMap { text in
            guard let r = text.range(of: #"\b([1-6])\s*heures?\b"#, options: .regularExpression) else { return nil }
            return String(text[r]).components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        })
        if durations.count >= 2 {
            return "Deux sources indiquent des durées différentes (\(durations.sorted().joined(separator: " h vs ")) h)."
        }
        return nil
    }

    /// Effectue la recherche et la vérification F13 :
    /// - consulte d'abord les sources officielles recensées (BO, éduscol, sujet zéro) ;
    /// - élargit à une recherche ouverte (Wikipédia FR) si moins de 2 sources officielles répondent ;
    /// - déduplique par `canonicalDocumentID` (deux copies du même texte = 1 source) ;
    /// - écarte les textes obsolètes et détecte les contradictions ;
    /// - distingue sujet d'entraînement commenté et corrigé officiel ;
    /// - renvoie `.unverifiable` si aucune preuve fiable n'est obtenue.
    static func lookup(
        for rawMessage: String,
        registry: [OfficialSourceDescriptor] = Self.registry,
        fetcher: EvidenceFetcher = EvidenceLookupMode.fetcher(),
        allowWebFallback: Bool = true
    ) async -> EvidenceBundle {
        let sanitized = sanitizeQuery(from: rawMessage)
        let (activeCandidates, superseded) = selectCandidates(for: sanitized, registry: registry)

        var passages: [SupportingPassage] = []
        var seenCanonical: Set<String> = []
        var fetchFailures = 0

        for source in activeCandidates {
            // Deux copies ou liens du même document canonique ne constituent pas deux sources distinctes.
            guard !seenCanonical.contains(source.canonicalDocumentID) else { continue }
            do {
                let text = try await fetcher.fetchText(from: source.url)
                if let excerpt = extractSupportingExcerpt(from: text, query: sanitized) {
                    seenCanonical.insert(source.canonicalDocumentID)
                    passages.append(SupportingPassage(source: source, excerpt: excerpt, fetchedLive: true))
                }
            } catch {
                fetchFailures += 1
            }
        }

        // Élargissement web contrôlé (requête générique uniquement) si le registre officiel
        // n'a pas suffi à réunir 2 sources indépendantes.
        if allowWebFallback, seenCanonical.count < 2, let wikiURL = wikipediaSearchURL(for: sanitized) {
            if let json = try? await fetcher.fetchText(from: wikiURL) {
                for candidate in parseWikipediaSearch(jsonText: json) {
                    guard !seenCanonical.contains(candidate.source.canonicalDocumentID) else { continue }
                    seenCanonical.insert(candidate.source.canonicalDocumentID)
                    passages.append(candidate)
                    if seenCanonical.count >= 2 { break }
                }
            }
        }

        let hasPracticePaper = passages.contains { $0.source.kind == .practicePaperWithCommentary }
        let notice: String? = hasPracticePaper
            ? "Le sujet zéro n°2 commenté est un sujet d'entraînement avec éléments d'évaluation — présente-le comme un sujet d'entraînement, pas comme le corrigé officiel d'une session réelle."
            : nil

        let independentCount = seenCanonical.count
        let status: VerificationStatus
        if let contradiction = detectContradiction(in: passages) {
            status = .contradictory(reason: contradiction)
        } else if independentCount >= 2 {
            status = .verified(independentSourceCount: independentCount)
        } else if independentCount == 1 {
            status = .partial(
                independentSourceCount: 1,
                reason: fetchFailures > 0
                    ? "Une seule source indépendante a pu être vérifiée (autre source indisponible)."
                    : "Une seule source indépendante trouvée pour cette requête."
            )
        } else {
            status = .unverifiable(
                reason: fetchFailures > 0
                    ? "Les sources officielles n'ont pas pu être jointes ou lues."
                    : "Aucun passage probant trouvé dans les sources consultées."
            )
        }

        return EvidenceBundle(
            sanitizedQuery: sanitized,
            status: status,
            supportingPassages: passages,
            discardedSuperseded: superseded,
            notice: notice
        )
    }
}
