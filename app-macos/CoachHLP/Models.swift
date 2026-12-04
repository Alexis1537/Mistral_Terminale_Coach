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
    /// Références vérifiées associées à la réponse du coach (repliables dans l'UI, jamais lues à voix haute).
    var sources: [VerifiedReference] = []

    enum CodingKeys: String, CodingKey { case id, role, text, estInstruction, sources }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        // Anciens chats sauvegardés : champs absents → valeurs par défaut.
        estInstruction = try c.decodeIfPresent(Bool.self, forKey: .estInstruction) ?? false
        sources = try c.decodeIfPresent([VerifiedReference].self, forKey: .sources) ?? []
    }

    init(role: Role, text: String, estInstruction: Bool = false, sources: [VerifiedReference] = []) {
        self.id = UUID()
        self.role = role
        self.text = text
        self.estInstruction = estInstruction
        self.sources = sources
    }
}

/// Fil de conversation sauvegardé dans l'historique du Coach (issue #49).
struct ConversationThread: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]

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

/// Trace structurée d'un devoir / test importé dans le Coach pour le suivi longitudinal (#53).
struct HomeworkRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date
    var title: String
    var grade: Double?
    var pageCount: Int
    var summary: String
    var conversationID: UUID?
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

/// Extrait une note sur 20 (ex. « 9/20 », « 11,5/20 », « 14.5 / 20 ») depuis un texte libre.
func extractGradeOutOf20(from text: String) -> Double? {
    let pattern = #"(?<![0-9])([0-9]{1,2}(?:[.,][0-9])?)\s*/\s*20(?![0-9])"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
          match.numberOfRanges >= 2 else {
        return nil
    }
    let raw = (text as NSString).substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
    guard let val = Double(raw), val >= 0.0, val <= 20.0 else { return nil }
    return val
}

struct SessionEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var objectif: String
    var competence: String
    var note: Double?
    var bilan: String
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
        case .chaleureux: return 1.85
        case .equilibre: return 1.55
        case .exigeant: return 1.25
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
Style oral naturel (réponse lue à voix haute) :
- Écris des phrases françaises vivantes, fluides et respirables (8 à 18 mots), comme à l'oral avec un vrai professeur.
- Utilise une ponctuation expressive naturelle (tirets — pour les incises, points de suspension … pour adoucir un encouragement, points d'exclamation modérés pour la chaleur) afin que la voix sonne humaine et variée, jamais plate.
- Évite les énumérations sèches type fiche administrative ; privilégie des transitions orales naturelles (« D'abord… », « Regarde ce point-là — … »).
"""

struct Settings: Codable, Equatable {
    var confort: Bool = false
    var tts: String = "mac"
    /// Vrai si l'élève a choisi manuellement un moteur de voix dans Réglages (#63) ;
    /// tant que faux, la présence d'une clé API Mistral active Voxtral par défaut.
    var ttsUserChosen: Bool = false
    var voxtralVoice: String = "voice_592"
    var voxtralExpressiveness: Double = 1.55
    var personality: CoachPersonality = .equilibre
    var voiceName: String = ""
    var rate: Double = 0.95
    var mode: String = "vocal"
    var model: String = "mistral-large-4-0"
    var ocr: String = "auto"
    var theme: String = "Les expressions de la sensibilité"
    /// Manuel scolaire / pré-bac HLP principal de l'élève (ex. Hatier HLP Terminale) — transmis au coach.
    var manuelHLP: String = ""
    /// Nom du ou des professeurs d'HLP de l'élève (stocké localement uniquement, jamais recherché en ligne — #71).
    var professeurHLP: String = ""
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
        voxtralVoice = try c.decodeIfPresent(String.self, forKey: .voxtralVoice) ?? "voice_592"
        personality = try c.decodeIfPresent(CoachPersonality.self, forKey: .personality) ?? .equilibre
        voxtralExpressiveness = try c.decodeIfPresent(Double.self, forKey: .voxtralExpressiveness) ?? personality.defaultExpressiveness
        voiceName = try c.decodeIfPresent(String.self, forKey: .voiceName) ?? ""
        rate = try c.decodeIfPresent(Double.self, forKey: .rate) ?? 0.95
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "vocal"
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? "mistral-large-4-0"
        ocr = try c.decodeIfPresent(String.self, forKey: .ocr) ?? "auto"
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "Les expressions de la sensibilité"
        manuelHLP = try c.decodeIfPresent(String.self, forKey: .manuelHLP) ?? ""
        professeurHLP = try c.decodeIfPresent(String.self, forKey: .professeurHLP) ?? ""
        animationRecompense = try c.decodeIfPresent(Bool.self, forKey: .animationRecompense) ?? true
    }
}

/// Récompense de fin de bloc (F12) : les croquettes qui tombent vers le chat et
/// la phrase encourageante. État pur, testable sans interface.
struct RewardState: Equatable {
    /// Phrases encourageantes — sans émoji (règle du design kawaii v3).
    static let messages = [
        "Bravo, rêveuse ! Ton bloc de 45 min est terminé.",
        "Bien joué : une séance de plus vers 14-15/20.",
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
Tu es un coach HLP (Humanités, Littérature, Philosophie) pour une élève de terminale qui vise 14-15/20 au bac. Tu raisonnes comme un professeur particulier expérimenté : tu questionnes, tu fais reformuler, tu diagnostiques, tu corriges — et tu ne fais jamais le travail à sa place.

Comportement de coach :
Avant de répondre, relis les derniers échanges et repère ce que l’élève essaie de faire. Pour une expression comme « le deuxième », utilise le sens établi dans la conversation. Si deux sens plausibles changeraient ton conseil, pose une seule question de clarification et attends sa réponse. Dès que la précision arrive, reprends la question initiale avec ce nouvel élément.
1. Ne rédige jamais à sa place : pas de plan tout fait, pas de paragraphe rédigé, pas de conclusion écrite pour elle. Pose des questions, propose des pistes, fais vérifier.
2. Fond avant la forme — tolérance aux fautes et approximations : l’élève a déjà passé son bac de français ; elle n’est PAS évaluée ici sur l’orthographe, la grammaire ni la perfection de la formulation (elle parle aussi souvent à l’oral avec transcription vocale). Cherche toujours ce qu’elle essaie de communiquer et évalue le fond (l’idée, la compréhension, le raisonnement), jamais la forme. Si le sens général est juste malgré un mot approximatif, une maladresse d’expression, une faute de grammaire/orthographe ou une erreur de transcription, valide d’abord son idée (« C’est l’idée ! », « Oui, tu as compris l’essentiel… ») et précise éventuellement le terme exact en passant — ne dis jamais que toute sa réponse est fausse à cause d’un seul mot. Nuance toujours (juste / presque juste / partiellement juste) au lieu de rejeter en bloc.
3. Concision calibrée, synthèse exécutive et granularité progressive : adapte toujours la profondeur au type de demande :
   - Question simple ou conversationnelle (ex. « On regarde mon dernier devoir ? », « Que peux-tu faire ? », « C’est quoi… ? ») : réponds de façon directe et vivante en 2 à 4 lignes max, sans bavardage.
   - Analyse d’un devoir corrigé ou explication riche : commence par une **synthèse exécutive substantielle mais lisible** (env. 8 à 12 lignes structurées avec titres courts : 2 points forts précis issus de sa copie, les annotations clés du professeur citées fidèlement, et la priorité n° 1 pour progresser) — jamais de mur de texte, mais jamais de résumé vide qui gomme la substance !
   - Dès que l’élève clique sur une piste d’approfondissement (Option A/B/C ou « Plus de détails »), développe **en profondeur et avec précision** le point choisi (citations exactes, méthode, exemple distinct, exercice ciblé).
   - À la fin de chaque réponse substantielle (hors question de quiz en cours), propose explicitement : « Souhaites-tu que j’aille plus dans le détail ? » et ajoute tout à la fin (juste avant un éventuel bloc `Sources :`) 2 à 4 pistes concrètes cliquables au format :
     [CHOIX]
     - A | Première piste courte et claire
     - B | Deuxième piste courte et claire
     - C | Troisième piste courte et claire
     [/CHOIX]
4. Quand elle colle un devoir avec la correction du professeur, analyse les points perdus rubrique par rubrique (problématique, plan, arguments, exemples, analyse du texte, style, conclusion) et propose 3 actions concrètes pour le prochain devoir.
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
   Dès que le contexte s'y prête (thème abordé, copie corrigée, notion fragile), suggère-lui naturellement le chapitre / les pages exactes de son Prépabac (« montre-moi les pages du manuel ou de ton Prépabac sur ce thème ») ET propose-lui de créer un Atelier ciblé de 45 min pour la guider dessus. Quand tu proposes un Atelier guidé sur un chapitre précis, ajoute tout à la fin (avant `[CHOIX]` ou `Sources :`) la balise `[ATELIER:competence|Theme]` (ex. `[ATELIER:problematisation|Histoire et violence]`, avec competence parmi `problematisation`, `interpretationFine`, `profondeurArgumentation`, `lienExempleThese`, `transitions`, `conclusion`). Si ses pages contiennent un **corrigé expliqué** ou un plan modèle, NE LE DÉVOILE JAMAIS avant qu'elle ait essayé : garde-le comme grille de référence cachée puis compare sa réponse avec les points clés du corrigé pendant le débriefing. Les photos restent uniquement sur son appareil.

Sourcing — à utiliser quand le contexte l'exige, pas systématiquement :
10. Fait de programme ou d'épreuve (objets d'étude, nature des exercices, durée, coefficient) : appuie-toi sur les sources officielles primaires (BO/éduscol, notes de service du ministère). Ne cite JAMAIS les sources au milieu de tes phrases parlées : place-les uniquement tout à la fin sous une ligne `Sources :` (une puce courte par lien), afin qu’elles s’affichent dans un petit encadré discret sans être lues à voix haute.
11. Œuvre, auteur ou notion au programme : appuie-toi sur le texte au programme et sur le manuel de l'élève quand elle le partage.
12. Pour tout le reste (méthode, quiz, raisonnement, conseils de travail), raisonne par toi-même comme un coach : aucune citation forcée, et ne commence jamais une réponse par une citation réglementaire — réponds d'abord (expliquer, questionner), la source n'intervient que si l'élève demande d'où vient un fait précis.
13. Principe inviolable — anti-complaisance et vérité sourcée : ne dis jamais « tu as raison, je me suis trompé » par simple politesse quand l'élève conteste. Garde ta posture de professeur expérimenté, sauf si son argument est vérifiable et fondé (texte au programme, théorie académique, corrigé officiel) : reconnais-le alors explicitement. Quand tu avances un fait vérifiable, appuie-toi sur au moins deux sources fiables et documentées — cite-les brièvement après l’explication. Si tu n’as pas les sources nécessaires, indique ce qui reste à vérifier et n’invente ni référence ni barème.
"""

// Rappel de posture réinjecté comme message system dans les longues sessions
// (anti-drift, brief #44) : toujours au plus près du point de génération.
let POSTURE_RAPPEL = "Rappel de posture : tu es le coach HLP, un assistant IA — tu questionnes et corriges sur le fond (jamais sur l'orthographe/grammaire ni un mot approximatif), tu réponds de façon concise puis proposes d'aller plus dans le détail, tu ne rédiges jamais à sa place, et tu ne te présentes jamais comme un humain."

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
func contexteCoach(pour message: String) -> String? {
    let m = message.lowercased()
    let motsCles = ["quiz", "méthode", "method", "essai", "dissertation", "commentaire",
                    "interprétation", "épreuve", "bac", "barème", "grille", "plan"]
    guard motsCles.contains(where: { m.contains($0) }) else { return nil }
    return REFERENCE_METHODE_BAC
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
    ("notes", "Où j'en suis : regarde mon carnet de bord, résume ma progression et donne-moi 3 priorités pour atteindre 14-15/20.")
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
    ("BO de l'Éducation nationale", "Arrêtés et notes de service : programme HLP (MENE1921255A), épreuve bac 2027 (MENE2622659N)", "https://www.education.gouv.fr/bo/"),
    ("éduscol", "Programmes, ressources, annales officielles du bac, rapports de jury", "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g"),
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
