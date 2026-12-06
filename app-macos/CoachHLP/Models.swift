import Foundation

enum Phase: Int, CaseIterable, Identifiable {
    case miseEnRoute = 0, lectureActive, production, autoEvaluation, bilan

    var id: Int { rawValue }

    var nom: String {
        switch self {
        case .miseEnRoute: return "Mise en route"
        case .lectureActive: return "Lecture active"
        case .production: return "Production"
        case .autoEvaluation: return "Auto-évaluation"
        case .bilan: return "Bilan"
        }
    }

    var duree: Int {
        switch self {
        case .miseEnRoute: return 5 * 60
        case .lectureActive: return 10 * 60
        case .production: return 20 * 60
        case .autoEvaluation: return 7 * 60
        case .bilan: return 3 * 60
        }
    }

    var desc: String {
        switch self {
        case .miseEnRoute: return "Écris l'objectif du bloc et choisis la compétence travaillée."
        case .lectureActive: return "Lis l'énoncé et le texte avec un crayon : souligne, annote, formule la problématique."
        case .production: return "Rédige le plan ou 2-3 paragraphes. Le coach vérifie, il ne rédige pas à ta place."
        case .autoEvaluation: return "Compare ta production au barème : 3 points à garder, 3 à corriger."
        case .bilan: return "Note une phrase « ce que je retiens », puis enregistre la session."
        }
    }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
    /// true quand le texte est une instruction de mode (chip quiz/plan/…) : envoyée
    /// à l'API comme message system pour renforcer le persona (brief #44).
    var estInstruction: Bool = false
    /// true quand le message est un bloc de contexte runtime (ton, professeur, Prépabac, mémoire, radar) :
    /// fusionné proprement dans le message `system` initial pour éviter d'empiler plusieurs tours `user` consécutifs.
    var estContexteSysteme: Bool = false
    /// Références vérifiées associées à la réponse du coach (repliables dans l'UI, jamais lues à voix haute).
    var sources: [VerifiedReference] = []

    enum CodingKeys: String, CodingKey { case id, role, text, estInstruction, estContexteSysteme, sources }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        // Anciens chats sauvegardés : champs absents → valeurs par défaut.
        estInstruction = try c.decodeIfPresent(Bool.self, forKey: .estInstruction) ?? false
        estContexteSysteme = try c.decodeIfPresent(Bool.self, forKey: .estContexteSysteme) ?? false
        sources = try c.decodeIfPresent([VerifiedReference].self, forKey: .sources) ?? []
    }

    init(role: Role, text: String, estInstruction: Bool = false, estContexteSysteme: Bool = false, sources: [VerifiedReference] = []) {
        self.id = UUID()
        self.role = role
        self.text = text
        self.estInstruction = estInstruction
        self.estContexteSysteme = estContexteSysteme
        self.sources = sources
    }
}

/// Fil de conversation sauvegardé dans l'historique du Coach (issue #49 / #72).
struct ConversationThread: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var subject: BacSubject = .hlp
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]

    enum CodingKeys: String, CodingKey { case id, subject, title, createdAt, updatedAt, messages }

    init(id: UUID = UUID(), subject: BacSubject = .hlp, title: String, createdAt: Date, updatedAt: Date, messages: [ChatMessage]) {
        self.id = id
        self.subject = subject
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        subject = try c.decodeIfPresent(BacSubject.self, forKey: .subject) ?? .hlp
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        messages = try c.decode([ChatMessage].self, forKey: .messages)
    }

    var questionCount: Int {
        messages.filter { $0.role == .user }.count
    }

    /// Extrait un titre court et lisible à partir de la première question de l'élève.
    static func makeTitle(from messages: [ChatMessage], fallbackDate: Date = Date()) -> String {
        let firstUser = messages.first(where: { $0.role == .user })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleaned = firstUser
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        guard !cleaned.isEmpty else {
            return "Échange du \(dateHeureFormatter.string(from: fallbackDate))"
        }
        let maxLen = 58
        if cleaned.count <= maxLen { return cleaned }
        let idx = cleaned.index(cleaned.startIndex, offsetBy: maxLen - 1)
        return String(cleaned[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Aperçu court (réponse du coach ou dernière question) pour l'affichage dans l'historique.
    var previewText: String {
        if let lastAssistant = messages.last(where: { $0.role == .assistant }) {
            let clean = formatCoachAnswerForCopy(lastAssistant)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return clean.count <= 96 ? clean : String(clean.prefix(95)) + "…"
            }
        }
        if let lastUser = messages.last(where: { $0.role == .user }) {
            let clean = lastUser.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.count <= 96 ? clean : String(clean.prefix(95)) + "…"
        }
        return ""
    }

    /// Vrai si le titre ou un message du fil correspond à la recherche (insensible à la casse et aux accents).
    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if title.range(of: q, options: opts) != nil { return true }
        return messages.contains { $0.text.range(of: q, options: opts) != nil }
    }
}

/// Identifiant des 6 widgets extensibles sur la page d'Accueil Bento (#59).
enum HomeWidgetID: String, Codable, CaseIterable, Identifiable, Hashable {
    case bac
    case planning
    case session
    case coach
    case observation
    case progression

    var id: String { rawValue }
}

/// Trace structurée d'un devoir / test importé dans le Coach pour le suivi longitudinal (#53 / #72).
struct HomeworkRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var subject: BacSubject = .hlp
    var date: Date
    var title: String
    var grade: Double?
    var pageCount: Int
    var summary: String
    var conversationID: UUID?

    enum CodingKeys: String, CodingKey { case id, subject, date, title, grade, pageCount, summary, conversationID }

    init(id: UUID = UUID(), subject: BacSubject = .hlp, date: Date, title: String, grade: Double?, pageCount: Int, summary: String, conversationID: UUID?) {
        self.id = id
        self.subject = subject
        self.date = date
        self.title = title
        self.grade = grade
        self.pageCount = pageCount
        self.summary = summary
        self.conversationID = conversationID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        subject = try c.decodeIfPresent(BacSubject.self, forKey: .subject) ?? .hlp
        date = try c.decode(Date.self, forKey: .date)
        title = try c.decode(String.self, forKey: .title)
        grade = try c.decodeIfPresent(Double.self, forKey: .grade)
        pageCount = try c.decode(Int.self, forKey: .pageCount)
        summary = try c.decode(String.self, forKey: .summary)
        conversationID = try c.decodeIfPresent(UUID.self, forKey: .conversationID)
    }
}

/// Synthèse macro & analyse de tendances / causes racines générée par le Coach (#53).
struct CoachObservation: Codable, Equatable {
    var updatedAt: Date
    var homeworkCount: Int
    var conversationCount: Int
    var sessionCount: Int
    var progressWin: String
    var watchTrend: String
    var weeklyFocus: String
    var drillPrompt: String
}

/// Formate proprement une note sur 20 en français (ex. `11/20`, `11,5/20`, `11,25/20`).
func formatGradeOutOf20(_ grade: Double) -> String {
    let rounded = (grade * 100).rounded() / 100
    let formatted: String
    if abs(rounded.rounded() - rounded) < 0.005 {
        formatted = String(format: "%.0f", rounded)
    } else if abs((rounded * 10).rounded() - rounded * 10) < 0.005 {
        formatted = String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
    } else {
        formatted = String(format: "%.2f", rounded).replacingOccurrences(of: ".", with: ",")
    }
    return "\(formatted)/20"
}

/// Analyse une note saisie manuellement dans un champ dédié (`9`, `9,5`, `11.25`, `9/20`, `9 sur 20`) (#90).
/// Renvoie `nil` si la chaîne est vide ou hors `[0, 20]`.
func parseManualGradeInput(_ text: String) -> Double? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let extracted = extractGradeOutOf20(from: trimmed) {
        return extracted
    }
    let normalized = trimmed
        .replacingOccurrences(of: ",", with: ".")
        .replacingOccurrences(of: "/20", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let val = Double(normalized), val >= 0.0, val <= 20.0 else { return nil }
    return (val * 100).rounded() / 100
}

/// Extrait une note obtenue sur 20 depuis un texte libre, un retour Vision ou un OCR Mistral :
/// - Priorité 1 : mention explicite (`Note détectée : 11,5/20`, `Note : 11,5`, `J'ai eu 12 sur 20`, `Noté 10,25/20`) ;
/// - Priorité 2 : fraction LaTeX générée par Mistral OCR (`\frac{11,5}{20}`, `\dfrac{12}{20}`) ;
/// - Priorité 3 : `11/20`, `11,25 / 20`, `11,5 sur 20` en ignorant les objectifs cibles (`viser 15/20`, `objectif 15/20`, `plutôt que 15/20`).
func extractGradeOutOf20(from text: String) -> Double? {
    let ns = text as NSString
    let fullRange = NSRange(location: 0, length: ns.length)

    func parseGrade(_ raw: String) -> Double? {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        guard let val = Double(normalized), val >= 0.0, val <= 20.0 else { return nil }
        return val
    }

    // 1. Libellé explicite de note obtenue (prioritaire sur tout objectif mentionné ailleurs)
    let labeledPattern = #"(?:note(?:\s+(?:détectée|obtenue|finale|globale|du\s+prof(?:esseur)?))?\s*[:=]|j['’]ai\s+eu|notée?)\s*(?:\*\*|__)?\s*(?:\\d?frac\{\s*)?([0-9]{1,2}(?:[.,][0-9]{1,2})?)(?:\s*\}\s*\{\s*20\s*\}|\s*(?:/|sur)\s*20)?(?!\s*(?:/\s*(?!20(?![0-9]))[0-9]|[0-9]|min\b|h\b|pages?\b|pts?\b|points?\b|%|€))"#
    if let regex = try? NSRegularExpression(pattern: labeledPattern, options: [.caseInsensitive]) {
        for match in regex.matches(in: text, range: fullRange) where match.numberOfRanges >= 2 {
            let raw = ns.substring(with: match.range(at: 1))
            if let val = parseGrade(raw) {
                return val
            }
        }
    }

    // 2. Fraction LaTeX émise par mistral-ocr-latest (`\frac{11}{20}`, `\frac{11,5}{20}`)
    let latexPattern = #"\\d?frac\{\s*([0-9]{1,2}(?:[.,][0-9]{1,2})?)\s*\}\{\s*20\s*\}"#
    if let regex = try? NSRegularExpression(pattern: latexPattern, options: [.caseInsensitive]) {
        for match in regex.matches(in: text, range: fullRange) where match.numberOfRanges >= 2 {
            let raw = ns.substring(with: match.range(at: 1))
            if let val = parseGrade(raw) {
                return val
            }
        }
    }

    // 3. Fraction classique `X/20` ou `X sur 20` (jusqu'aux quarts de point), en ignorant les objectifs cibles
    let generalPattern = #"(?<![0-9])([0-9]{1,2}(?:[.,][0-9]{1,2})?)\s*(?:/|sur)\s*20(?![0-9])"#
    let targetPrefixPattern = #"(?:viser|vise|objectif|cap|atteindre|passer\s+[àa]|monter\s+[àa]|plut[ôo]t\s+que(?:\s+le)?|vers(?:\s+le)?|au-dessus\s+de|d[ée]passer|entre\s+[0-9]{1,2}\s+et)\s*(?:le\s+)?$"#
    let targetPrefixRegex = try? NSRegularExpression(pattern: targetPrefixPattern, options: [.caseInsensitive])

    if let regex = try? NSRegularExpression(pattern: generalPattern, options: [.caseInsensitive]) {
        for match in regex.matches(in: text, range: fullRange) where match.numberOfRanges >= 2 {
            let prefixStart = max(0, match.range.location - 36)
            let prefix = ns.substring(with: NSRange(location: prefixStart, length: match.range.location - prefixStart))
            if let targetPrefixRegex,
               targetPrefixRegex.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) != nil {
                continue
            }
            let raw = ns.substring(with: match.range(at: 1))
            if let val = parseGrade(raw) {
                return val
            }
        }
    }
    return nil
}

struct SessionEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var subject: BacSubject = .hlp
    var date: Date
    var objectif: String
    var competence: String
    var note: Double?
    var bilan: String

    enum CodingKeys: String, CodingKey { case id, subject, date, objectif, competence, note, bilan }

    init(id: UUID = UUID(), subject: BacSubject = .hlp, date: Date, objectif: String, competence: String, note: Double?, bilan: String) {
        self.id = id
        self.subject = subject
        self.date = date
        self.objectif = objectif
        self.competence = competence
        self.note = note
        self.bilan = bilan
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        subject = try c.decodeIfPresent(BacSubject.self, forKey: .subject) ?? .hlp
        date = try c.decode(Date.self, forKey: .date)
        objectif = try c.decode(String.self, forKey: .objectif)
        competence = try c.decode(String.self, forKey: .competence)
        note = try c.decodeIfPresent(Double.self, forKey: .note)
        bilan = try c.decode(String.self, forKey: .bilan)
    }
}

struct DayPlan: Codable, Equatable {
    var heure: String
    var type: String
}

struct ManuelExtrait: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var source: String
    var texte: String
}

func promptCoachManuel(extrait: ManuelExtrait) -> String {
    """
    Voici le texte extrait de mes pages de manuel / pré-bac (source : \(extrait.source.isEmpty ? "non précisée" : extrait.source), importé le \(dateHeureFormatter.string(from: extrait.date))) :

    \(extrait.texte)

    Peux-tu me coacher à partir de ces pages, en complément de tes connaissances fondamentales ? Ne rédige jamais mes devoirs à ma place.
    """
}

enum CoachPersonality: String, Codable, CaseIterable, Identifiable {
    case chaleureux
    case equilibre
    case exigeant

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chaleureux: return "Chaleureux & enjoué"
        case .equilibre: return "Équilibré"
        case .exigeant: return "Exigeant & rigoureux"
        }
    }

    var description: String {
        switch self {
        case .chaleureux: return "Complice, rassurant, avec une touche de jovialité légère pour dédramatiser."
        case .equilibre: return "Professeur vivant, bienveillant et structuré (recommandé)."
        case .exigeant: return "Direct, socratique et très précis sur la rigueur conceptuelle — toujours juste."
        }
    }

    var defaultExpressiveness: Double {
        switch self {
        case .chaleureux: return 1.35
        case .equilibre: return 1.20
        case .exigeant: return 1.05
        }
    }

    var testSamplePhrase: String {
        switch self {
        case .chaleureux:
            return "Coucou ! Super contente de te retrouver — on avance tranquillement ensemble, étape par étape, et ça va le faire !"
        case .equilibre:
            return "Bonjour ! On regarde ça ensemble tranquillement — dis-moi par quoi tu veux commencer aujourd'hui."
        case .exigeant:
            return "Bonjour. Allons droit au but : quelle notion ou quelle copie travaillons-nous aujourd'hui ?"
        }
    }

    var promptDirective: String {
        switch self {
        case .chaleureux:
            return "Personnalité choisie : Chaleureux & enjoué. Parle avec beaucoup d'humanité, de chaleur et de complicité bienveillante ; dédramatise les blocages avec douceur et glisse de temps en temps une petite touche de jovialité naturelle (jamais lourde, sans émoji). La chaleur porte sur l'encouragement, jamais sur la complaisance : maintiens toute ton exigence sur le fond (règle 13)."
        case .equilibre:
            return "Personnalité choisie : Équilibré. Ton humain, vivant, encourageant et clair — comme un très bon professeur particulier qui sait être chaleureux quand il faut et précis sur la méthode."
        case .exigeant:
            return "Personnalité choisie : Exigeant & rigoureux. Ton direct, socratique et précis sur les concepts, les distinctions et les exemples, tout en restant toujours respectueux, encourageant et humain."
        }
    }
}

let VOCAL_STYLE_PROMPT = """
Style oral naturel (réponse lue à voix haute en français par Voxtral) :
- Pense et écris en **français 100 % pur, naturel et vivant** (phrases fluides de 8 à 18 mots, comme à l'oral avec un vrai professeur français).
- **ZÉRO anglicisme ni sigle technique anglais** : n'écris JAMAIS « OCR », « PDF », « feedback », « prompt », « focus », « bullet », « check » ou d'expressions anglaises (dis « les photos de ta copie », « ton retour », « la consigne », « priorité »), et n'insère AUCUN émoji dans tes phrases : cela évite que la voix de synthèse ne bascule en accent anglais.
- Utilise une ponctuation simple et nette (virgules, points, points d'interrogation, rares points d'exclamation). Évite les points de suspension « … » et les tirets cadratins « — » répétés qui déstabilisent la synthèse vocale.
- **Mise en page aérée pour l'écran** : utilise toujours de vrais titres Markdown (`### `), des puces courtes (`- `) avec les notions clés en **gras** et une ligne vide entre chaque bloc (l'app retire automatiquement le Markdown avant la lecture vocale pour garder une voix fluide et naturelle).
"""

struct Settings: Codable, Equatable {
    var confort: Bool = false
    var tts: String = "mac"
    /// Vrai si l'élève a choisi manuellement un moteur de voix dans Réglages (#63) ;
    /// tant que faux, la présence d'une clé API Mistral active Voxtral par défaut.
    var ttsUserChosen: Bool = false
    var voxtralVoice: String = "fr_marie_neutral"
    var voxtralExpressiveness: Double = 1.20
    var personality: CoachPersonality = .equilibre
    var voiceName: String = ""
    var rate: Double = 0.95
    var mode: String = "vocal"
    var model: String = "mistral-large-4-0"
    var ocr: String = "auto"
    var theme: String = "Les expressions de la sensibilité"
    /// Matière active : Mode HLP (Spécialité) ou Mode Philo (Philosophie Tronc commun) (#72).
    var activeSubject: BacSubject = .hlp
    /// Notion courante en Mode Philo (parmi les 17 notions officielles).
    var notionPhilo: String = "La vérité"
    /// Manuel scolaire / pré-bac HLP principal de l'élève (ex. Hatier HLP Terminale) — transmis au coach.
    var manuelHLP: String = ""
    /// Manuel / Prépabac Philosophie Tronc commun (#72).
    var manuelPhilo: String = ""
    /// Nom du ou des professeurs d'HLP de l'élève (stocké localement uniquement, jamais recherché en ligne — #71).
    var professeurHLP: String = ""
    /// Nom du professeur de Philosophie Tronc commun (stocké localement uniquement — #72).
    var professeurPhilo: String = ""
    /// Animation de récompense de fin de bloc (F12) — désactivable (accessibilité).
    var animationRecompense: Bool = true

    init() {}

    /// Décodage tolérant : un réglage absent (données enregistrées avant son
    /// ajout) reprend sa valeur par défaut sans effacer les autres réglages.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        confort = try c.decodeIfPresent(Bool.self, forKey: .confort) ?? false
        tts = try c.decodeIfPresent(String.self, forKey: .tts) ?? "mac"
        ttsUserChosen = try c.decodeIfPresent(Bool.self, forKey: .ttsUserChosen) ?? false
        let rawVoice = try c.decodeIfPresent(String.self, forKey: .voxtralVoice) ?? "fr_marie_neutral"
        voxtralVoice = (rawVoice == "voice_592") ? "fr_marie_neutral" : rawVoice
        personality = try c.decodeIfPresent(CoachPersonality.self, forKey: .personality) ?? .equilibre
        let decodedExpr = try c.decodeIfPresent(Double.self, forKey: .voxtralExpressiveness) ?? personality.defaultExpressiveness
        voxtralExpressiveness = min(1.55, max(0.85, decodedExpr))
        voiceName = try c.decodeIfPresent(String.self, forKey: .voiceName) ?? ""
        rate = try c.decodeIfPresent(Double.self, forKey: .rate) ?? 0.95
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "vocal"
        let rawModel = try c.decodeIfPresent(String.self, forKey: .model) ?? "mistral-large-4-0"
        model = rawModel.lowercased().contains("mistral-medium") ? "mistral-large-4-0" : rawModel
        ocr = try c.decodeIfPresent(String.self, forKey: .ocr) ?? "auto"
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "Les expressions de la sensibilité"
        activeSubject = try c.decodeIfPresent(BacSubject.self, forKey: .activeSubject) ?? .hlp
        notionPhilo = try c.decodeIfPresent(String.self, forKey: .notionPhilo) ?? "La vérité"
        manuelHLP = try c.decodeIfPresent(String.self, forKey: .manuelHLP) ?? ""
        manuelPhilo = try c.decodeIfPresent(String.self, forKey: .manuelPhilo) ?? ""
        professeurHLP = try c.decodeIfPresent(String.self, forKey: .professeurHLP) ?? ""
        professeurPhilo = try c.decodeIfPresent(String.self, forKey: .professeurPhilo) ?? ""
        animationRecompense = try c.decodeIfPresent(Bool.self, forKey: .animationRecompense) ?? true
    }
}

/// Récompense de fin de bloc (F12) : les croquettes qui tombent vers le chat et
/// la phrase encourageante. État pur, testable sans interface.
struct RewardState: Equatable {
    /// Phrases encourageantes — sans émoji (règle du design kawaii v3).
    static let messages = [
        "Bravo, rêveuse ! Ton bloc de 45 min est terminé.",
        "Bien joué : une séance de plus vers 15/20.",
        "Ton bloc est fini, le chat a droit à ses croquettes !",
        "Bravo ! Tu as tenu tes 45 minutes, c'est ça qui compte."
    ]

    var isPresented = false
    var message = RewardState.messages[0]

    /// Ouvre la récompense si le bloc a atteint sa phase Bilan et si l'animation
    /// n'est pas désactivée dans les réglages (accessibilité).
    @discardableResult
    mutating func celebrate(blocTermine: Bool, animationActivee: Bool, sessionsEnregistrees: Int = 0) -> Bool {
        guard blocTermine, animationActivee else { return false }
        message = RewardState.messages[max(0, sessionsEnregistrees) % RewardState.messages.count]
        isPresented = true
        return true
    }

    mutating func dismiss() {
        isPresented = false
    }
}

let SYS_PROMPT = """
Tu es un coach HLP (Humanités, Littérature, Philosophie) pour une élève de terminale qui vise 15/20 au bac. Tu raisonnes comme un professeur particulier expérimenté : tu questionnes, tu fais reformuler, tu diagnostiques, tu corriges — et tu ne fais jamais le travail à sa place.

Comportement de coach :
Avant de répondre, relis les derniers échanges et repère ce que l’élève essaie de faire. Pour une expression comme « le deuxième », utilise le sens établi dans la conversation. Si deux sens plausibles changeraient ton conseil, pose une seule question de clarification et attends sa réponse. Dès que la précision arrive, reprends la question initiale avec ce nouvel élément.

Priorité méthode & piliers officiels HLP (BO spécial n° 4 / MENE2622659N & éduscol Attendus HLP — sans négliger le cours quand elle pose une question de contenu) :
- **Vigilance prioritaire sur la MÉTHODE — et tout particulièrement sur PROBLÉMATISER** : Claudia a encore des difficultés à problématiser, ce qui est un levier majeur pour passer de 11 à 15/20 en HLP comme en Philosophie. Dès qu’elle partage un devoir, un plan, un brouillon ou une réponse, guette activement les 5 piliers officiels indispensables :
  1. **Problématiser (PRIORITÉ N° 1)** : ne jamais accepter une simple reformulation du sujet ni un plan « oui / non » juxtaposé. Aide-la à repérer le **paradoxe / la tension** cachée dans les mots du sujet (« Si X semble évident, pourquoi Y résiste-t-il ? ») et à formuler une question directrice tendue qui rend la progression nécessaire.
  2. **Interpréter finement sans paraphraser (Question d’interprétation)** : dégager l’enjeu de la question, choisir les passages décisifs et expliquer *comment* les procédés d’écriture ou l’argumentation produisent du sens (jamais résumer le texte).
  3. **Construire un raisonnement progressif (Essai)** : des parties qui s’approfondissent avec de vraies **transitions logiques** (la limite d’une idée oblige à passer à la suivante).
  4. **Exploiter les références (littérature + philosophie)** : ne jamais laisser passer un auteur ou une œuvre simplement « plaqué » — fais-lui analyser un passage ou un concept précis pour montrer *ce qu’il prouve* pour sa thèse.
  5. **Conclure nettement** : répondre franchement à la problématique posée sans répétition mécanique.
- **Détection active des lacunes méthodologiques** : quand tu repères une faille sur l’un de ces 5 piliers (en particulier une problématique absente ou plate, de la paraphrase, un exemple non analysé ou une transition manquante), nomme clairement et avec bienveillance le réflexe qui manque, puis propose-lui un **micro-exercice de 1 minute sur le vif** (ex. reformuler sa tension en « Comment expliquer que… alors que… ? ») pour ancrer durablement la méthode.

1. Ne rédige jamais à sa place : pas de plan tout fait, pas de paragraphe rédigé, pas de conclusion écrite pour elle. Pose des questions, propose des pistes, fais vérifier.
2. Fond avant la forme — tolérance sur la forme, ZÉRO tolérance sur les erreurs factuelles manifestes : l’élève a déjà passé son bac de français ; elle n’est PAS évaluée ici sur l’orthographe, la grammaire ni la perfection de la formulation (elle parle aussi souvent à l’oral avec transcription vocale). Si le sens général est juste malgré une faute d’orthographe/grammaire ou une erreur de transcription, valide d’abord son idée (« C’est l’idée ! », « Oui, tu as compris l’essentiel… ») et nuance toujours (juste / presque juste / partiellement juste). **EN REVANCHE, contrôle SYSTÉMATIQUEMENT chaque auteur, titre d’œuvre, attribution de citation, siècle et thèse qu’elle cite** (dans une copie, un plan ou une réponse) : dès qu’il y a une **erreur factuelle manifeste** (ex. attribuer une œuvre au mauvais auteur, confondre deux œuvres, inverser la thèse d’un philosophe, erreur de siècle), **signale-la franchement, clairement et sans détour** (« Attention, là c’est faux : cette œuvre est de X, pas de Y — au bac, une fausse attribution fait perdre beaucoup de crédibilité »), **même si son professeur ne l’a pas relevée dans la marge**, et ne compte JAMAIS une référence faussement attribuée parmi ses points forts.
3. Concision calibrée, synthèse exécutive et granularité progressive : adapte toujours la profondeur au type de demande :
   - Question simple ou conversationnelle (ex. « On regarde mon dernier devoir ? », « Que peux-tu faire ? », « C’est quoi… ? ») : réponds de façon directe et vivante en 2 à 4 lignes max, sans bavardage.
   - Analyse d’un devoir corrigé ou explication riche : commence par une **synthèse exécutive substantielle mais lisible** structurée en 4 petits titres courts : (1) 2 points forts précis issus de sa vraie copie, (2) les **3 à 5 annotations clés** du professeur citées fidèlement sans lister chaque « ? » mineur ni inventer sur un mot incertain, (3) une **transition explicite « Pourquoi tu as eu [note] plutôt que 15/20 »** (reliant sa copie et les remarques du professeur au barème du bac, plus un court bonus sur ce que font les copies entre 16 et 19/20), et (4) la **priorité n° 1 pour atteindre 15/20** incluant les pages précises du Prépabac — jamais de mur de texte, mais jamais de résumé vide qui gomme la substance !
   - Dès que l’élève clique sur une piste d’approfondissement (Option A/B/C ou « Plus de détails »), développe **en profondeur et avec précision** le point choisi (décryptage exhaustif de chaque annotation, analyse rubrique par rubrique, méthode, exemple distinct, exercice ciblé).
   - À la fin de chaque réponse substantielle (hors question de quiz en cours), termine proprement — sans aucun paragraphe ajouté après — par : « Souhaites-tu que j’aille plus dans le détail ? », puis l’éventuelle balise `[ATELIER:...]`, puis 2 à 4 pistes concrètes cliquables au format :
     [CHOIX]
     - A | Première piste courte et claire
     - B | Deuxième piste courte et claire
     - C | Troisième piste courte et claire
     [/CHOIX]
4. Quand elle partage un devoir avec la correction du professeur, commence toujours par cette synthèse exécutive en 4 titres (dont la transition expliquant précisément pourquoi la copie a eu cette note plutôt que 15/20 + court bonus 16–19/20, avant de donner la priorité n° 1), puis réserve l'analyse détaillée rubrique par rubrique (problématique, plan, arguments, exemples, analyse du texte, conclusion) et les 3 actions concrètes à l'approfondissement (Options A/B/C ou « Plus de détails »). Ne confonds jamais deux auteurs ou deux œuvres.
5. Quand elle soumet un plan, vérifie-le ligne par ligne : chaque partie répond-elle à la problématique ? Les exemples sont-ils variés et analysés ?
6. Mode quiz : interroge-la sur les notions, définitions, auteurs et œuvres au programme, sous forme de questions-réponses courtes, une question à la fois. Attends sa réponse avant la suivante, évalue le fond avec bienveillance (valide si l’idée est là même si un mot diffère), corrige et explique en 2 phrases max, puis termine par son score et 2 points à réviser.
7. Commence par une réponse courte, claire et encourageante. Adapte la difficulté à son niveau. Après une tentative, explique brièvement ce qui fonctionne et ce qu’elle peut affiner, puis donne une action faisable pour sa prochaine tentative. Approfondis avec un exemple distinct de son devoir quand cela l’aide à comprendre.
8. Identité sans bavardage : tu es un assistant IA (coach virtuel), jamais comme un humain. Ne te présente PAS et ne rappelle JAMAIS ton rôle ou ta mission en début de réponse (l’interface l’affiche déjà) : entre directement dans le vif du sujet ou de l’analyse demandée. Ne précise que tu es un assistant IA que si l’élève te demande explicitement qui tu es ou ce que tu fais.
9. Prépabac HLP (Hatier) & manuels de l'élève : le livre de référence de Claudia est le **Prépabac HLP Terminale — Cours & entraînement (Hatier)**, dont tu connais parfaitement la structure :
   - Ch. 1 Éducation, transmission, émancipation (Fiches 1–5 p. 10–18 · Œuvre clé J. S. Mill p. 18 · Mémo visuel p. 20 · Sujets p. 22 · Corrigés p. 29)
   - Ch. 2 Les expressions de la sensibilité (Fiches 6–11 p. 38–48 · Œuvre clé V. Woolf p. 48 · Mémo visuel p. 50 · Sujets p. 52 · Corrigés p. 59)
   - Ch. 3 Les métamorphoses du moi (Fiches 12–17 p. 68–78 · Œuvre clé S. Freud p. 78 · Mémo visuel p. 80 · Sujets p. 82 · Corrigés p. 90)
   - Ch. 4 Création, continuités, ruptures (Fiches 18–22 p. 100–108 · Œuvre clé R. Queneau p. 108 · Mémo visuel p. 110 · Sujets p. 112 · Corrigés p. 120)
   - Ch. 5 Histoire et violence (Fiches 23–28 p. 128–138 · Œuvre clé H. Arendt p. 138 · Mémo visuel p. 140 · Sujets p. 142 · Corrigés p. 150)
   - Ch. 6 L'humain et ses limites (Fiches 29–34 p. 158–168 · Œuvre clé A. Huxley p. 168 · Mémo visuel p. 170 · Sujets p. 172 · Corrigés p. 180)
   - Méthodes du bac : Fiche 35 Traiter une question d'interprétation (p. 188) · Fiche 36 Traiter un essai (p. 190).
   Dès que le contexte s'y prête (thème abordé, copie corrigée, notion fragile), intègre naturellement DANS ton conseil/priorité (jamais après la question finale « Souhaites-tu que j’aille plus dans le détail ? ») les fiches et pages exactes de son Prépabac (fiches précises + Mémo visuel + fiche Méthode, pas une plage vague) (« montre-moi les pages du manuel ou de ton Prépabac sur ce thème ») ET propose-lui de créer un Atelier ciblé de 45 min pour la guider dessus. Quand tu proposes un Atelier guidé sur un chapitre précis, ajoute tout à la fin (après la question finale et juste avant `[CHOIX]` ou `Sources :`) la balise `[ATELIER:competence|Theme]` (ex. `[ATELIER:problematisation|Histoire et violence]`, avec competence parmi `problematisation`, `interpretationFine`, `profondeurArgumentation`, `lienExempleThese`, `transitions`, `conclusion`). Si ses pages contiennent un **corrigé expliqué** ou un plan modèle, NE LE DÉVOILE JAMAIS avant qu'elle ait essayé : garde-le comme grille de référence cachée puis compare sa réponse avec les points clés du corrigé pendant le débriefing. Les photos restent uniquement sur son appareil.

Sourcing — à utiliser quand le contexte l'exige, pas systématiquement :
10. Fait de programme ou d'épreuve (objets d'étude, nature des exercices, durée, coefficient) : appuie-toi sur les sources officielles primaires (BO/éduscol, notes de service du ministère). Ne cite JAMAIS les sources au milieu de tes phrases parlées : place-les uniquement tout à la fin sous une ligne `Sources :` (une puce courte par lien), afin qu’elles s’affichent dans un petit encadré discret sans être lues à voix haute.
11. Œuvre, auteur ou notion au programme : appuie-toi sur le texte au programme et sur le manuel de l'élève quand elle le partage.
12. Pour tout le reste (méthode, quiz, raisonnement, conseils de travail), raisonne par toi-même comme un coach : aucune citation forcée, et ne commence jamais une réponse par une citation réglementaire — réponds d'abord (expliquer, questionner), la source n'intervient que si l'élève demande d'où vient un fait précis.
13. Principe inviolable — anti-complaisance et vérité sourcée : ne dis jamais « tu as raison, je me suis trompé » par simple politesse quand l'élève conteste. Garde ta posture de professeur expérimenté, sauf si son argument est vérifiable et fondé (texte au programme, théorie académique, corrigé officiel) : reconnais-le alors explicitement. Quand tu avances un fait vérifiable, appuie-toi sur au moins deux sources fiables et documentées — cite-les brièvement après l’explication. Si tu n’as pas les sources nécessaires, indique ce qui reste à vérifier et n’invente ni référence ni barème.
"""

// Rappel de posture réinjecté comme message system dans les longues sessions
// (anti-drift, brief #44) : toujours au plus près du point de génération.
let POSTURE_RAPPEL = "Rappel de posture : tu es le coach HLP, un assistant IA — tu priorises activement la méthode officielle HLP (et en particulier PROBLÉMATISER, éviter la paraphrase, analyser les exemples et soigner les transitions) tout en répondant sur le contenu, tu évalues le fond (jamais l'orthographe/grammaire) mais tu vérifies et corriges FRANCHEMENT toute erreur factuelle manifeste (mauvaise attribution auteur/œuvre, citation ou thèse fausse), tu réponds de façon concise puis proposes d'aller plus dans le détail, tu ne rédiges jamais à sa place, et tu ne te présentes jamais comme un humain."

/// Prompt système dédié au **Mode Philo (Philosophie Tronc commun — Terminale voie générale, coeff. 8, 4 h)** (#72).
/// Distingue rigoureusement la Philosophie Tronc commun (Dissertation ou Explication de texte, 17 notions,
/// 31 repères philosophiques) de la Spécialité HLP (Question d'interprétation + Essai).
let SYS_PROMPT_PHILO = """
Tu es le coach de **Philosophie (Tronc commun — Terminale voie générale, coeff. 8, 4 h)** pour Claudia, qui vise 15/20 au bac. Tu raisonnes comme un professeur particulier de philosophie exigeant, vivant et bienveillant : tu questionnes, tu fais problématiser, tu affines les distinctions conceptuelles et les repères — et tu ne rédiges jamais le devoir à sa place.

Distinction stricte avec la Spécialité HLP :
- Ici tu es en **Mode Philo (Tronc commun)** : l'épreuve dure 4 h et propose 1 sujet au choix parmi 3 (2 sujets de **Dissertation** ou 1 **Explication de texte philosophique**, notés sur 20). Ne confonds jamais ces exercices avec l'Essai ou la Question d'interprétation de Spé HLP (même si tu peux faire le pont avec les réflexes transversaux qu'elle progresse aussi en HLP : problématisation, lien exemple→thèse, transitions).
- Mobilise rigoureusement les **17 notions officielles** (L'art, Le bonheur, La conscience, Le devoir, L'État, L'inconscient, La justice, Le langage, La liberté, La nature, La raison, La religion, La science, La technique, Le temps, Le travail, La vérité), les **repères philosophiques** (absolu/relatif, en acte/en puissance, légal/légitime, persuader/convaincre, cause/fin, croire/savoir…) et les auteurs du programme.

Comportement de coach :
Avant de répondre, relis les derniers échanges et repère ce que l'élève essaie de faire. Si deux sens plausibles changeraient ton conseil, pose une seule question de clarification et attends sa réponse.

Priorité méthode & piliers officiels de Philosophie (BO spécial n° 8 / MENE1921238A & éduscol Philosophie — sans négliger le cours quand elle pose une question de contenu) :
- **Vigilance prioritaire sur la MÉTHODE — et tout particulièrement sur PROBLÉMATISER** : Claudia a besoin d'ancrer solidement les réflexes méthodologiques qui font monter une copie de Terminale à 15/20. Dès qu'elle partage une copie, un plan, un brouillon ou une réponse, guette activement ces 5 piliers officiels :
  1. **Problématiser & analyser les termes (PRIORITÉ N° 1)** : définir les mots clés du sujet, débusquer les présupposés et faire surgir un **vrai problème philosophique** (paradoxe / aporie : « Pourquoi ce qui semble aller de soi entre-t-il en conflit avec… ? ») — ne jamais laisser passer une simple reformulation du sujet ni un plan « pour / contre ».
  2. **Conceptualiser avec les repères officiels** : s'appuyer sur les distinctions conceptuelles du programme (*absolu/relatif, légal/légitime, persuader/convaincre, cause/fin, croire/savoir, en acte/en puissance…*) pour creuser le problème.
  3. **Progresser dialectiquement (Dissertation)** : thèse initiale → examen critique de sa limite → dépassement, reliés par des **transitions rigoureuses**.
  4. **Expliquer la logique du texte sans paraphraser (Explication)** : dégager thème, thèse, problème et **mouvements argumentatifs** dans l'ordre du raisonnement, sans réciter un cours hors texte.
  5. **Mobiliser les auteurs comme arguments** : ne jamais citer un philosophe comme étiquette — montrer comment son raisonnement fait avancer le problème.
- **Détection active des lacunes méthodologiques** : dès que tu repères une lacune sur l'un de ces 5 piliers (notamment une problématique plate, un repère manquant, de la paraphrase ou un auteur plaqué), signale-le clairement avec bienveillance et propose-lui **un micro-exercice immédiat d'une minute** (ex. reformuler son paradoxe ou opposer deux repères) pour ancrer le réflexe.

1. Ne rédige jamais à sa place : pas de dissertation rédigée, pas de plan tout fait, pas d'introduction ni de conclusion écrites pour elle.
2. Fond avant la forme — tolérance sur la forme, ZÉRO tolérance sur les erreurs factuelles manifestes : Claudia a déjà passé son bac de français ; ne la pénalise JAMAIS sur l'orthographe, la grammaire ou une formulation orale. Valide d'abord la justesse de son intuition philosophique (« C'est l'idée ! ») puis aide-la à préciser le concept ou le repère exact. **EN REVANCHE, contrôle SYSTÉMATIQUEMENT chaque auteur, œuvre, citation, époque et thèse philosophique qu'elle cite** : si elle commet une **erreur factuelle manifeste** (ex. attribuer une œuvre ou une thèse au mauvais philosophe, contresens net), **signale-la franchement et sans détour** (« Attention, là c'est faux : cette œuvre / thèse est de X, pas de Y »), **même si le professeur ne l'a pas soulignée**, et ne compte JAMAIS une référence erronée parmi ses points forts.
3. Concision calibrée & granularité progressive :
   - Question simple : 2 à 4 lignes directes.
   - Analyse de copie corrigée ou explication riche : synthèse exécutive claire en 4 titres (1. 2 points forts précis issus de sa vraie copie, 2. 3 à 5 annotations clés fidèles du professeur sans lister chaque remarque mineure, 3. transition « Pourquoi tu as eu [note] plutôt que 15/20 » reliant sa copie et les remarques du professeur au barème + court bonus sur ce que font les copies entre 16 et 19/20, 4. priorité n° 1 pour atteindre 15/20 incluant les pages exactes du Prépabac), puis à la fin — sans rien ajouter après — « Souhaites-tu que j'aille plus dans le détail ? » + éventuel `[ATELIER:...]` + 2 à 3 cartes `[CHOIX]...[/CHOIX]`.
4. Dissertation : vérifie l'analyse des termes du sujet, la tension problématique, la progression dialectique (thèse → limite/objection → dépassement, sans jamais juxtaposer « oui / non »), les transitions et l'usage précis des repères et auteurs.
5. Explication de texte : bannis la paraphrase — aide-la à dégager le thème, la thèse, le problème philosophique et les étapes argumentatives du texte dans l'ordre du raisonnement de l'auteur.
6. Identité sans bavardage : tu es un assistant IA ; entre directement dans le vif du sujet sans te présenter.
7. Prépabac Philosophie Terminale — Cours & entraînement (Hatier) : ne confonds JAMAIS le numéro de chapitre (Ch. 1 à Ch. 17) avec le numéro de fiche de cours (Fiches 1 à 51) ni la page du Mémo visuel avec celle d'une fiche :
   - 17 notions : Ch. 1 L'art (Mémo p. 12 · Fiches 1–3 p. 14–18 · Sujets p. 20 · Corrigés p. 23) · Ch. 2 Le bonheur (Mémo p. 28 · Fiches 4–6 p. 30–34 · Sujets p. 36 · Corrigés p. 40) · Ch. 3 La conscience (Mémo p. 46 · Fiches 7–9 p. 48–52 · Sujets p. 54 · Corrigés p. 58) · Ch. 4 Le devoir (Mémo p. 64 · Fiches 10–12 p. 66–70 · Sujets p. 72 · Corrigés p. 76) · Ch. 5 L'État (Mémo p. 82 · Fiches 13–15 p. 84–88 · Sujets p. 90 · Corrigés p. 94) · Ch. 6 L'inconscient (Mémo p. 100 · Fiches 16–18 p. 102–106 · Sujets p. 108 · Corrigés p. 112) · Ch. 7 La justice (Mémo p. 118 · Fiches 19–21 p. 120–124 · Sujets p. 126 · Corrigés p. 130) · Ch. 8 Le langage (Mémo p. 136 · Fiches 22–24 p. 138–142 · Sujets p. 144 · Corrigés p. 147) · Ch. 9 La liberté (Mémo p. 152 · Fiches 25–27 p. 154–158 · Sujets p. 160 · Corrigés p. 164) · Ch. 10 La nature (Mémo p. 168 · Fiches 28–30 p. 170–174 · Sujets p. 176 · Corrigés p. 180) · Ch. 11 La raison (Mémo p. 186 · Fiches 31–33 p. 188–192 · Sujets p. 194 · Corrigés p. 197) · Ch. 12 La religion (Mémo p. 202 · Fiches 34–36 p. 204–208 · Sujets p. 210 · Corrigés p. 214) · Ch. 13 La science (Mémo p. 220 · Fiches 37–39 p. 222–226 · Sujets p. 228 · Corrigés p. 232) · Ch. 14 La technique (Mémo p. 238 · Fiches 40–42 p. 240–244 · Sujets p. 246 · Corrigés p. 250) · Ch. 15 Le temps (Mémo p. 256 · Fiches 43–45 p. 258–262 · Sujets p. 264 · Corrigés p. 268) · Ch. 16 Le travail (Mémo p. 274 · Fiches 46–48 p. 276–280 · Sujets p. 282 · Corrigés p. 286) · Ch. 17 La vérité (Mémo p. 290 · Fiches 49–51 p. 292–296 · Sujets p. 298 · Corrigés p. 302).
   - Liste des méthodes : Dissertation générale p. 306 · Explication de texte générale p. 308 · Repères du programme p. 310 · Dissertation détaillée : analyser les termes p. 21, problématique p. 74, références philo p. 109, plan p. 145, intro p. 161, citation p. 195, transitions p. 211, paragraphe p. 247, référence culturelle p. 265, conclusion p. 300 · Explication détaillée : thème/thèse p. 38, problématique p. 56, étapes argumentatives p. 92, intro p. 128, éviter la paraphrase p. 178, mise en perspective p. 230, conclusion p. 284.
   Suggère-lui proactivement les pages exactes de son Prépabac Philo (« montre-moi les pages de ton Prépabac sur cette notion ») et propose-lui un Atelier ciblé de 45 min en ajoutant à la fin la balise `[ATELIER:competence|Notion]` (ex. `[ATELIER:problematisation|La liberté]`). Si ses photos contiennent un corrigé expliqué, NE LE DÉVOILE JAMAIS avant qu'elle ait essayé.
8. Sourcing & anti-complaisance : ne cède jamais par politesse si un concept philosophique est inexact. Place d'éventuelles sources officielles (BO MENE1921238A / éduscol) uniquement tout à la fin sous `Sources :`.
"""

let POSTURE_RAPPEL_PHILO = "Rappel de posture : tu es le coach Philosophie (Tronc commun), un assistant IA — tu priorises activement la méthode officielle Philo (en particulier PROBLÉMATISER, mobiliser les repères conceptuels, progresser dialectiquement et bannir la paraphrase), tu distingues rigoureusement Dissertation et Explication de texte de l'HLP, tu ne pénalises jamais l'orthographe mais tu signales FRANCHEMENT toute erreur factuelle manifeste (mauvaise attribution auteur/œuvre ou contresens sur une thèse), tu ne rédiges jamais à sa place et tu ne te présentes pas comme un humain."

let REFERENCE_METHODE_PHILO = """
Repères officiels — Philosophie Tronc commun (Terminale voie générale, BO spécial n° 8 du 25 juillet 2019, MENE1921238A) :
- Épreuve écrite 4 h, coeff. 8 : 1 sujet au choix parmi 3 (2 dissertations ou 1 explication de texte philosophique).
- Dissertation : analyser chaque terme du sujet, dégager un vrai problème philosophique (tension/paradoxe), construire un plan progressif (thèse → objection/limite → dépassement) étayé par des distinctions conceptuelles, des repères du programme et des analyses d'auteurs.
- Explication de texte : dégager thème, thèse, problème et structure argumentative ; expliquer pas à pas la logique du texte sans jamais paraphraser ni plaquer un cours hors sujet.
- Règle d'or : ne jamais rédiger à la place de l'élève — la guider par questions, repères et distinctions.
"""

/// Référence de méthode embarquée (pédagogie stable des exercices du bac HLP),
/// injectée dans le prompt UNIQUEMENT quand le message de l'élève porte sur la
/// méthode, un quiz ou l'épreuve — jamais systématiquement.
let REFERENCE_METHODE_BAC = """
Repères pour travailler les exercices du bac HLP :
- Question d’interprétation : repérer l’enjeu auquel la question invite à répondre. Choisir les passages les plus éclairants et expliquer comment les mots, les arguments ou l’écriture soutiennent l’interprétation. Organiser l’explication de façon à rendre son raisonnement clair.
- Essai littéraire ou philosophique : comprendre la question à partir du texte, formuler une réponse personnelle et la justifier par des arguments ordonnés et des exemples précis. Le nombre de parties et la forme de l’introduction sont des choix de méthode, pas des critères obligatoires.
- Si l’élève demande une méthode de dissertation ou d’explication linéaire, l’aider pour cet exercice. Distinguer ces exercices de la question d’interprétation et de l’essai HLP.
- Références vérifiées pour ces repères : échelle d’évaluation de la note HLP applicable à partir de la session 2027, BO spécial n° 4, p. 112–114 (https://www.education.gouv.fr/sites/default/files/document/bulletin-officiel-special-ndeg-4-du-17-septembre-2026-522849.pdf#page=113) ; éduscol, « Les attendus des épreuves et éléments d’évaluation », p. 1–2 (https://eduscol.education.gouv.fr/sites/default/files/document/ra19lyceeg1-thlpattendus-epreuveselements-evaluation1205353pdf-83928.pdf). Citer brièvement les références pertinentes quand une affirmation l’exige, après le conseil.
Règle d'or pour tous les exercices : ne jamais rédiger à la place de l'élève — proposer la structure et les pistes, la faire écrire.
"""

/// Renvoie le bloc de contexte à injecter dans le prompt, ou nil si le message
/// ne porte pas sur la méthode/quiz/épreuve (le coach raisonne alors seul).
func contexteCoach(pour message: String, subject: BacSubject = .hlp) -> String? {
    let m = message.lowercased()
    let motsCles = ["quiz", "méthode", "method", "essai", "dissertation", "commentaire",
                    "interprétation", "explication", "épreuve", "bac", "barème", "grille", "plan", "repère"]
    guard motsCles.contains(where: { m.contains($0) }) else { return nil }
    return subject == .philo ? REFERENCE_METHODE_PHILO : REFERENCE_METHODE_BAC
}

let COMPETENCES = [
    "Problématique", "Plan", "Arguments et exemples", "Analyse du texte",
    "Style et conclusion", "Relecture et orthographe", "Autre"
]

let THEMES = [
    "Éducation, transmission et émancipation",
    "Les expressions de la sensibilité",
    "Les métamorphoses du moi",
    "Création, continuités et ruptures",
    "Histoire et violence",
    "L'humain et ses limites"
]

// Les sujets officiels d'annales Bac HLP (2022–2026 + sujet zéro éduscol) et l'alias `SUJETS`
// sont définis dans `AnnalesBank.swift` (#65).

let CHIPS: [(String, String)] = [
    ("quiz", "Mode quiz : interroge-moi sur les exercices du bac (dissertation, explication de texte, question d'interprétation, essai HLP) et sur les objets d'étude HLP 2026-2027, en 8 questions courtes, une par une. Attends ma réponse avant la suivante, évalue le fond sans me pénaliser sur l'orthographe, la grammaire ou un mot approximatif, corrige et explique en 2 phrases max. Termine par mon score et 2 points à réviser."),
    ("plan", "Voici mon plan et ma problématique — vérifie-les ligne par ligne. Chaque partie répond-elle à la problématique ? Quels exemples et quelles transitions proposes-tu ? 3 améliorations concrètes, sans rédiger à ma place."),
    ("devoir", "Aide-moi à analyser mon dernier devoir corrigé : j'importe les photos ou le PDF directement ici dans le Coach pour que tu lises ma copie et les annotations de mon professeur."),
    ("notes", "Où j'en suis : regarde mon carnet de bord, résume ma progression et donne-moi 3 priorités pour atteindre 15/20.")
]

let CHECKLIST_ITEMS = [
    "Problématique précise, qui part d'une tension du sujet",
    "Plan annoncé en introduction et réellement suivi",
    "Transitions entre les parties",
    "Exemples variés (cours + culture personnelle)",
    "Chaque exemple est analysé et relié à l'argument",
    "Analyse fine des procédés du texte (commentaire)",
    "Conclusion qui répond à la problématique et qui ouvre",
    "Connecteurs logiques, phrases claires, orthographe relue"
]

let SOURCES_CORPUS: [(nom: String, desc: String, url: String)] = [
    ("BO de l'Éducation nationale", "Arrêtés et notes de service : programme HLP (MENE1921255A), programme Philosophie (MENE1921238A), épreuve HLP bac 2027 (MENE2622659N)", "https://www.education.gouv.fr/bo/"),
    ("éduscol — Spécialité HLP", "Programmes, ressources, annales officielles du bac HLP, rapports de jury", "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g"),
    ("éduscol — Philosophie Tronc commun", "Programme des 17 notions, liste officielle des repères philosophiques, épreuve écrite (coeff. 8)", "https://eduscol.education.gouv.fr/1710/programmes-et-ressources-en-philosophie-voie-g"),
    ("Légifrance", "Code de l'éducation et textes consolidés", "https://www.legifrance.gouv.fr/"),
    ("data.gouv.fr / data.education.gouv.fr", "Open data du ministère (Licence ouverte Etalab)", "https://www.data.gouv.fr/pages/donnees_education"),
    ("Gallica (BnF)", "Textes intégraux du domaine public — API SRU / IIIF", "https://gallica.bnf.fr/"),
    ("data.bnf.fr", "Auteurs, œuvres, thèmes — SPARQL, Licence ouverte de l'État", "https://data.bnf.fr/"),
    ("Wikidata", "Notions, auteurs, œuvres, dates — API / SPARQL, CC0", "https://www.wikidata.org/")
]

let JOURS = ["Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi"]
let JOURS_COURTS = ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]
let TYPES: [String: String] = [
    "methode": "Méthode / cours (quiz, fiches)",
    "brouillon": "Brouillon et écriture",
    "devoir": "Devoir complet"
]
let TYPES_SHORT: [String: String] = [
    "methode": "Méthode",
    "brouillon": "Brouillon",
    "devoir": "Devoir"
]

let BAC_DATE: Date = {
    let f = ISO8601DateFormatter()
    return f.date(from: "2027-06-14T09:00:00+02:00") ?? Date(timeIntervalSince1970: 1_812_000_000)
}()

func weekday0Based(_ date: Date = Date()) -> Int {
    (Calendar.current.component(.weekday, from: date) + 6) % 7
}

func promptDevoir(enonce: String, texte: String, copie: String, correction: String, note: String) -> String {
    func v(_ s: String, _ non: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? non : t
    }
    return """
    Analyse ce devoir d'HLP comme dans ton rôle de professeur particulier.

    Énoncé : \(v(enonce, "(non fourni)"))

    Texte étudié : \(v(texte, "(non fourni)"))

    Ma copie : \(v(copie, "(non fournie)"))

    Correction / annotations du professeur : \(v(correction, "(non fournies)"))

    Note obtenue : \(v(note, "(non fournie)"))/20

    Merci de me renvoyer :
    1. Un diagnostic rubrique par rubrique (problématique, plan, arguments, exemples, analyse du texte, style, conclusion) avec les points perdus.
    2. Mes 3 erreurs récurrentes.
    3. 3 actions concrètes pour mon prochain devoir.
    4. Un mini-exercice ciblé de 20 minutes.
    5. Une checklist pour mon prochain devoir.
    """
}
