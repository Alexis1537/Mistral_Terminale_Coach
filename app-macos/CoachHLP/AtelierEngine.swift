import Foundation

/// Étape guidée de l'Atelier ciblé 45 min (#75) :
/// 1. Préparer (défi + Prépabac) → 2. Réfléchir avec le Coach → 3. Rédiger → 4. Corriger & progresser.
enum AtelierStep: Int, Codable, CaseIterable, Identifiable {
    case preparer = 0
    case reflechir = 1
    case rediger = 2
    case debriefer = 3

    var id: Int { rawValue }

    var numero: Int { rawValue + 1 }

    var shortTitle: String {
        switch self {
        case .preparer: return "Préparer"
        case .reflechir: return "Réfléchir"
        case .rediger: return "Rédiger"
        case .debriefer: return "Corriger"
        }
    }

    var subtitle: String {
        switch self {
        case .preparer: return "Ton défi & Prépabac (~2 min)"
        case .reflechir: return "Idées guidées avec le Coach (~10 min)"
        case .rediger: return "Ta production (~20 min)"
        case .debriefer: return "Note, micro-exercice & bilan (~10 min)"
        }
    }

    var icon: String {
        switch self {
        case .preparer: return "flag.fill"
        case .reflechir: return "lightbulb.fill"
        case .rediger: return "pencil.line"
        case .debriefer: return "checkmark.seal.fill"
        }
    }

    /// Correspondance douce avec l'index du minuteur 45 min (accompagnement temporel sans imposer la navigation).
    var correspondingTimerPhaseIndex: Int {
        switch self {
        case .preparer: return Phase.miseEnRoute.rawValue
        case .reflechir: return Phase.lectureActive.rawValue
        case .rediger: return Phase.production.rawValue
        case .debriefer: return Phase.autoEvaluation.rawValue
        }
    }
}

/// Support de rédaction choisi par Claudia à l'étape 3 (#75).
enum AtelierWritingMode: String, Codable, CaseIterable, Identifiable {
    case clavier
    case papier

    var id: String { rawValue }

    var label: String {
        switch self {
        case .clavier: return "Écrire ici"
        case .papier: return "J'écris sur papier (photo)"
        }
    }

    var icon: String {
        switch self {
        case .clavier: return "keyboard"
        case .papier: return "doc.text.viewfinder"
        }
    }
}

/// Feuille de préparation vivante remplie automatiquement par le Coach pendant l'étape 2
/// (et toujours modifiable librement par Claudia) (#75).
struct AtelierPrepNotes: Codable, Equatable {
    var problematique: String = ""
    var axes: String = ""
    var exemples: String = ""

    var isEmpty: Bool {
        problematique.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && axes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && exemples.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filledCount: Int {
        [problematique, axes, exemples]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    var summaryForPrompt: String {
        var parts: [String] = []
        let p = problematique.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = axes.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = exemples.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { parts.append("Problématique / tension : \(p)") }
        if !a.isEmpty { parts.append("Axes / idées directrices : \(a)") }
        if !e.isEmpty { parts.append("Exemples & repères : \(e)") }
        return parts.joined(separator: "\n")
    }
}

/// Tour de conversation intégré au Coach latéral de l'Atelier (#75).
struct AtelierCoachTurn: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var role: ChatMessage.Role
    var text: String
    var step: AtelierStep
    var date: Date = Date()
}

/// Synthèse structurée tirée des pages Prépabac scannées (sans jamais dévoiler un corrigé, sans balises chat) (#75).
struct AtelierPrepabacSummary: Codable, Equatable {
    var takeaways: [String]
    var goldenRule: String
    var firstWarmupQuestion: String? = nil
}

/// Réponse structurée du Coach pendant l'étape 2 (Réfléchir) : réponse courte + mise à jour auto des notes (#75).
struct AtelierWarmupReply: Equatable {
    var coachReply: String
    var problematiqueUpdate: String?
    var axesUpdate: String?
    var exemplesUpdate: String?
    var readyToWrite: Bool
}

/// Exercice ciblé travaillé pendant la phase Production (20 min) d'un Atelier ciblé HLP (#65).
enum AtelierExercisePart: String, Codable, CaseIterable, Identifiable {
    case essai
    case interpretation
    case planDetaille

    var id: String { rawValue }

    var label: String { label(for: .hlp) }
    var shortLabel: String { shortLabel(for: .hlp) }

    func label(for subject: BacSubject) -> String {
        switch (subject, self) {
        case (.hlp, .essai): return "Essai (2–3 paragraphes)"
        case (.hlp, .interpretation): return "Interprétation du texte"
        case (.hlp, .planDetaille): return "Problématique + plan détaillé"
        case (.philo, .essai): return "Dissertation (2–3 paragraphes)"
        case (.philo, .interpretation): return "Explication de texte"
        case (.philo, .planDetaille): return "Problématique + plan dialectique"
        }
    }

    func shortLabel(for subject: BacSubject) -> String {
        switch (subject, self) {
        case (.hlp, .essai): return "Essai"
        case (.hlp, .interpretation): return "Interprétation"
        case (.hlp, .planDetaille): return "Plan détaillé"
        case (.philo, .essai): return "Dissertation"
        case (.philo, .interpretation): return "Explication"
        case (.philo, .planDetaille): return "Plan dialectique"
        }
    }

    func promptQuestion(for annale: SujetAnnale) -> String {
        switch self {
        case .essai:
            return annale.essai
        case .interpretation:
            return annale.interp
        case .planDetaille:
            if annale.subject == .philo {
                return "\(annale.essai) — Analyse les termes du sujet, dégage le problème philosophique, construis un plan dialectique en 3 mouvements avec transitions et mobilise 2 repères/auteurs."
            }
            return "\(annale.essai) — Construis la problématique, le plan détaillé en 2 ou 3 mouvements avec transitions et tes 2 meilleurs exemples."
        }
    }
}

/// Pages scannées / photographiées du Prépabac HLP (Hatier — Cours & entraînement) ou d'un manuel (#65).
struct AtelierPrepabacAttachment: Codable, Equatable {
    var sourceLabel: String
    var extractedText: String
    var pageCount: Int
    /// Vrai si le scan contient un corrigé expliqué / proposition de plan : le Coach le garde
    /// alors caché comme grille de référence pendant les étapes 1–3, puis compare en étape 4 !
    var containsModelAnswer: Bool
    var addedAt: Date = Date()
}

/// Résultat de la correction & du débriefing du Coach en étape 4 de l'Atelier (#65).
/// La note indicative /20 est enregistrée UNIQUEMENT dans « Quiz & entraînements »,
/// jamais mélangée aux notes officielles du lycée.
struct AtelierEvaluation: Codable, Equatable {
    var indicativeScore: Double
    var whatWorked: [String]
    var whatToFix: [String]
    var stepByStepWalkthrough: String
    var nextMethodStep: String
    var prepabacComparison: String?
    var updatedLevel: MasteryLevel
    var evaluatedAt: Date = Date()
}

/// Séance structurée « Atelier ciblé » (HLP ou Philosophie Tronc commun) menée pas à pas par le Coach (#65 / #72 / #75).
struct AtelierSession: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var subject: BacSubject = .hlp
    var createdAt: Date = Date()
    var skill: HLPSkill
    var exercisePart: AtelierExercisePart
    var annale: SujetAnnale
    var memoryAnchor: SkillMemoryAnchor?
    /// Synthèse proactive « Rappel → Transfert » : ce qu'elle avait fait/trouvé, ce qui bloquait,
    /// la méthode retenue et pourquoi ce sujet neuf teste un vrai transfert.
    var rappelSummary: String
    /// Invitation proactive du Coach à photographier la section correspondante de son Prépabac (Hatier).
    var prepabacPrompt: String
    var prepabacAttachment: AtelierPrepabacAttachment?
    /// Feuille de route structurée à partir des pages Prépabac scannées (sans jamais dévoiler un corrigé).
    var structuredLessonGuide: String?
    /// Synthèse structurée (3 repères + 1 règle d'or) issue du Prépabac (#75).
    var prepabacSummary: AtelierPrepabacSummary? = nil
    /// Étape courante de l'atelier guidé (#75).
    var currentStep: AtelierStep = .preparer
    /// Mode de rédaction choisi à l'étape 3 (clavier vs papier photo) (#75).
    var writingMode: AtelierWritingMode = .clavier
    /// Feuille de préparation vivante co-construite avec le Coach en étape 2 (#75).
    var prepNotes: AtelierPrepNotes = AtelierPrepNotes()
    /// Échanges avec le Coach intégré dans le panneau latéral de l'Atelier (#75).
    var coachTurns: [AtelierCoachTurn] = []
    /// Indique que le Coach estime que la préparation est assez solide pour passer à la rédaction.
    var readyToWriteSuggested: Bool = false
    /// Production tapée au clavier pendant l'étape 3.
    var draftText: String = ""
    /// Texte OCR/Vision extrait des photos de brouillon manuscrit pendant l'étape 3.
    var handwrittenOCRText: String = ""
    var handwrittenPageCount: Int = 0
    /// Correction & débriefing générés en étape 4.
    var evaluation: AtelierEvaluation?
    var completedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, subject, createdAt, skill, exercisePart, annale, memoryAnchor
        case rappelSummary, prepabacPrompt, prepabacAttachment, structuredLessonGuide
        case prepabacSummary, currentStep, writingMode, prepNotes, coachTurns, readyToWriteSuggested
        case draftText, handwrittenOCRText, handwrittenPageCount, evaluation, completedAt
    }

    init(
        id: UUID = UUID(),
        subject: BacSubject = .hlp,
        createdAt: Date = Date(),
        skill: HLPSkill,
        exercisePart: AtelierExercisePart,
        annale: SujetAnnale,
        memoryAnchor: SkillMemoryAnchor? = nil,
        rappelSummary: String,
        prepabacPrompt: String,
        prepabacAttachment: AtelierPrepabacAttachment? = nil,
        structuredLessonGuide: String? = nil,
        prepabacSummary: AtelierPrepabacSummary? = nil,
        currentStep: AtelierStep = .preparer,
        writingMode: AtelierWritingMode = .clavier,
        prepNotes: AtelierPrepNotes = AtelierPrepNotes(),
        coachTurns: [AtelierCoachTurn] = [],
        readyToWriteSuggested: Bool = false,
        draftText: String = "",
        handwrittenOCRText: String = "",
        handwrittenPageCount: Int = 0,
        evaluation: AtelierEvaluation? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.subject = subject
        self.createdAt = createdAt
        self.skill = skill
        self.exercisePart = exercisePart
        self.annale = annale
        self.memoryAnchor = memoryAnchor
        self.rappelSummary = rappelSummary
        self.prepabacPrompt = prepabacPrompt
        self.prepabacAttachment = prepabacAttachment
        self.structuredLessonGuide = structuredLessonGuide
        self.prepabacSummary = prepabacSummary
        self.currentStep = currentStep
        self.writingMode = writingMode
        self.prepNotes = prepNotes
        self.coachTurns = coachTurns
        self.readyToWriteSuggested = readyToWriteSuggested
        self.draftText = draftText
        self.handwrittenOCRText = handwrittenOCRText
        self.handwrittenPageCount = handwrittenPageCount
        self.evaluation = evaluation
        self.completedAt = completedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        subject = try c.decodeIfPresent(BacSubject.self, forKey: .subject) ?? .hlp
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        skill = try c.decode(HLPSkill.self, forKey: .skill)
        exercisePart = try c.decode(AtelierExercisePart.self, forKey: .exercisePart)
        annale = try c.decode(SujetAnnale.self, forKey: .annale)
        memoryAnchor = try c.decodeIfPresent(SkillMemoryAnchor.self, forKey: .memoryAnchor)
        rappelSummary = try c.decode(String.self, forKey: .rappelSummary)
        prepabacPrompt = try c.decode(String.self, forKey: .prepabacPrompt)
        prepabacAttachment = try c.decodeIfPresent(AtelierPrepabacAttachment.self, forKey: .prepabacAttachment)
        structuredLessonGuide = try c.decodeIfPresent(String.self, forKey: .structuredLessonGuide)
        prepabacSummary = try c.decodeIfPresent(AtelierPrepabacSummary.self, forKey: .prepabacSummary)
        currentStep = try c.decodeIfPresent(AtelierStep.self, forKey: .currentStep) ?? .preparer
        writingMode = try c.decodeIfPresent(AtelierWritingMode.self, forKey: .writingMode) ?? .clavier
        prepNotes = try c.decodeIfPresent(AtelierPrepNotes.self, forKey: .prepNotes) ?? AtelierPrepNotes()
        coachTurns = try c.decodeIfPresent([AtelierCoachTurn].self, forKey: .coachTurns) ?? []
        readyToWriteSuggested = try c.decodeIfPresent(Bool.self, forKey: .readyToWriteSuggested) ?? false
        draftText = try c.decodeIfPresent(String.self, forKey: .draftText) ?? ""
        handwrittenOCRText = try c.decodeIfPresent(String.self, forKey: .handwrittenOCRText) ?? ""
        handwrittenPageCount = try c.decodeIfPresent(Int.self, forKey: .handwrittenPageCount) ?? 0
        evaluation = try c.decodeIfPresent(AtelierEvaluation.self, forKey: .evaluation)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
    }

    var hasSubmission: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !handwrittenOCRText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var combinedSubmission: String {
        let typed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hand = handwrittenOCRText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty && !hand.isEmpty {
            return "[Texte rédigé au clavier]\n\(typed)\n\n[Copie manuscrite photographiée (\(handwrittenPageCount) page\(handwrittenPageCount > 1 ? "s" : ""))]\n\(hand)"
        }
        return typed.isEmpty ? hand : typed
    }

    var activeQuestion: String {
        exercisePart.promptQuestion(for: annale)
    }

    func turns(for step: AtelierStep) -> [AtelierCoachTurn] {
        coachTurns.filter { $0.step == step }
    }

    /// Pourquoi cet atelier est proposé aujourd'hui (« parce que X ») (#77).
    var whyThisAtelier: String {
        if let anchor = memoryAnchor {
            return "Dans ton travail précédent (« \(anchor.sourceTitle) »), c'est surtout « \(skill.label) » qui peut te faire gagner des points vers 15/20."
        }
        switch skill {
        case .problematisation:
            return "C'est la compétence qui fait passer un devoir de 11 à 15/20 : elle montre tout de suite au correcteur que tu vois le vrai problème derrière la question."
        case .interpretationFine:
            return "Au bac, la paraphrase bloque la note autour de 10–11/20 : analyser les procédés et le mouvement du texte te fait monter nettement."
        case .profondeurArgumentation:
            return "Dire une bonne idée ne suffit pas encore pour 15/20 : il faut la démontrer étape par étape pour convaincre le correcteur."
        case .lienExempleThese:
            return "Citer une œuvre ou un auteur ne rapporte des points que si tu expliques clairement ce qu'il prouve pour ta thèse."
        case .transitions:
            return "Des transitions claires transforment une suite d'idées en vraie démonstration fluide, très valorisée au bac."
        case .conclusion:
            return "La conclusion est la dernière impression laissée au correcteur : répondre nettement à la question sécurise tes points."
        }
    }

    /// Ce que Claudia saura faire à la fin des 45 min (« à la fin, tu sauras faire Y ») (#77).
    var learningOutcome: String {
        switch (subject, skill) {
        case (.philo, .problematisation):
            return "Transformer une question de dissertation en vrai problème philosophique (Oui / Mais / Donc) et bâtir un plan dialectique cohérent."
        case (.hlp, .problematisation):
            return "Repérer le paradoxe derrière un sujet d'HLP (Oui / Mais / Donc) et structurer un plan progressif qui y répond."
        case (.philo, .interpretationFine):
            return "Dégager la thèse, le problème et les étapes argumentatives d'un texte philosophique sans jamais tomber dans la paraphrase."
        case (.hlp, .interpretationFine):
            return "Expliquer précisément comment un texte répond à la question d'interprétation en analysant ses procédés et nuances."
        case (_, .profondeurArgumentation):
            return "Rédiger un paragraphe argumenté solide : une idée directrice, une explication qui prouve, et une nuance."
        case (.philo, .lienExempleThese):
            return "Mobiliser un auteur et un repère philosophique en montrant exactement ce qu'ils prouvent pour ta thèse."
        case (.hlp, .lienExempleThese):
            return "Exploiter une œuvre littéraire et un repère philosophique en les analysant au service de ton argument."
        case (_, .transitions):
            return "Enchaîner tes parties avec des transitions qui montrent pourquoi la limite d'une idée oblige à passer à la suivante."
        case (_, .conclusion):
            return "Rédiger une conclusion claire qui tranche la question posée en 4 à 5 lignes sans te répéter."
        }
    }

    /// Présentation courte et toujours propre pour l'encadré Étape 1 (même pour une session
    /// persistée avant v1.3.3 dont `rappelSummary` contenait du markdown ou des repères OCR bruts) (#76).
    var cleanStep1Brief: String {
        "\(whyThisAtelier) À la fin de cet atelier, tu sauras : \(learningOutcome)"
    }

    var effectiveGoldenRule: String {
        if let rule = prepabacSummary?.goldenRule.trimmingCharacters(in: .whitespacesAndNewlines), !rule.isEmpty {
            return rule
        }
        if let anchor = memoryAnchor, !anchor.agreedMethod.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return anchor.agreedMethod
        }
        return SkillMasteryProfile.defaultMethodFor(skill: skill)
    }

    /// Recommandation exacte de fiches et plages de pages dans le Prépabac Hatier (HLP ou Philosophie — #66 / #72 / #75).
    var prepabacRecommendation: PrepabacRecommendation {
        switch subject {
        case .hlp:
            return PrepabacIndex.recommend(
                forTheme: annale.entree,
                skill: skill,
                exercisePart: exercisePart,
                questionText: "\(annale.auteur) \(activeQuestion)"
            )
        case .philo:
            return PrepabacPhiloIndex.recommend(
                forNotion: annale.entree,
                skill: skill,
                exercisePart: exercisePart,
                questionText: "\(annale.auteur) \(activeQuestion)"
            )
        }
    }
}

/// Moteur pédagogique « Préparer → Réfléchir avec le Coach → Rédiger → Corriger & progresser » (#65 / #75).
enum AtelierEngine {
    static let defaultPrepabacTitle = "Prépabac HLP Terminale — Cours & entraînement (Hatier)"

    static func effectiveBookTitle(manuelHLP: String, subject: BacSubject = .hlp) -> String {
        let trimmed = manuelHLP.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? subject.defaultPrepabacTitle : trimmed
    }

    /// Nettoie défensivement toute balise interne ou formule de clôture du chat général
    /// (`[ATELIER:...]`, `[CHOIX]...[/CHOIX]`, `A | ...`, `Souhaites-tu que j'aille plus dans le détail ?`) (#75).
    static func sanitizeUtilityText(_ raw: String) -> String {
        var cleaned = separerCorpsEtChoix(raw).corps
        cleaned = separerCorpsEtAtelier(cleaned).corps
        let lines = cleaned.components(separatedBy: .newlines).filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[ATELIER:") || t.hasPrefix("[CHOIX]") || t.hasPrefix("[/CHOIX]") {
                return false
            }
            if t.range(of: #"^(?:[-•*]\s*)?[A-D]\s*\|\s+"#, options: .regularExpression) != nil {
                return false
            }
            if t.lowercased().contains("souhaites-tu que j'aille plus dans le détail")
                || t.lowercased().contains("souhaites-tu que j’aille plus dans le détail") {
                return false
            }
            return true
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Détecte automatiquement si des pages scannées du Prépabac contiennent un corrigé expliqué
    /// ou une proposition de plan, afin de le verrouiller pendant l'effort de Claudia.
    static func detectContainsModelAnswer(_ text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "corrigé", "corrige", "corrigés expliqués", "corrige explique",
            "proposition de plan", "pistes de correction", "éléments de réponse",
            "elements de reponse", "exemple de rédaction", "exemple d'introduction",
            "proposition de corrigé", "plan détaillé proposé"
        ]
        return markers.contains { lower.contains($0) }
    }

    /// Choisit le format d'exercice le mieux adapté à la compétence ciblée.
    static func recommendedExercisePart(for skill: HLPSkill) -> AtelierExercisePart {
        switch skill {
        case .interpretationFine:
            return .interpretation
        case .problematisation, .transitions:
            return .planDetaille
        case .profondeurArgumentation, .lienExempleThese, .conclusion:
            return .essai
        }
    }

    /// Construit une proposition « Rappel → Transfert » prête immédiatement (HLP ou Philosophie Tronc commun).
    static func buildProposal(
        profile: SkillMasteryProfile,
        subject: BacSubject = .hlp,
        requestedSkill: HLPSkill? = nil,
        preferredTheme: String? = nil,
        completedAnnaleCodes: Set<String> = [],
        manuelHLP: String = ""
    ) -> AtelierSession {
        let skill = requestedSkill ?? profile.prioritySkill
        let entry = profile.entry(for: skill)
        let annale = AnnalesBank.selectFreshPaper(
            for: skill,
            subject: subject,
            preferredTheme: preferredTheme,
            excluding: completedAnnaleCodes,
            preferredDifficulty: entry.level.recommendedDifficulty
        )
        let part = recommendedExercisePart(for: skill)
        let anchor = entry.latestAnchor

        let rappel: String
        if let anchor {
            rappel = "Suite à « \(anchor.sourceTitle) », on consolide « \(skill.label) » sur un sujet neuf (\(annale.annee)) : \(anchor.agreedMethod)"
        } else {
            rappel = "Objectif du jour : ancrer le réflexe « \(skill.label) » sur une annale officielle neuve (\(annale.annee))."
        }

        let rec: PrepabacRecommendation = subject == .philo
            ? PrepabacPhiloIndex.recommend(
                forNotion: annale.entree,
                skill: skill,
                exercisePart: part,
                questionText: "\(annale.auteur) \(part.promptQuestion(for: annale))"
            )
            : PrepabacIndex.recommend(
                forTheme: annale.entree,
                skill: skill,
                exercisePart: part,
                questionText: "\(annale.auteur) \(part.promptQuestion(for: annale))"
            )

        return AtelierSession(
            subject: subject,
            skill: skill,
            exercisePart: part,
            annale: annale,
            memoryAnchor: anchor,
            rappelSummary: rappel,
            prepabacPrompt: rec.atelierPromptText
        )
    }

    // MARK: - Étape 1 : Synthèse structurée du Prépabac (sans fuite SYS_PROMPT)

    static let prepabacSystemPrompt = """
    Tu es un moteur pédagogique silencieux qui prépare les repères d'un Atelier de Terminale (HLP ou Philosophie) pour Claudia.
    RÈGLES IMPÉRATIVES :
    - Réponds UNIQUEMENT par un objet JSON valide, sans texte avant ni après, sans émoji.
    - N'ajoute JAMAIS de balise `[ATELIER:...]`, `[CHOIX]`, de menu A/B/C ni de question « Souhaites-tu que j'aille plus dans le détail ? ».
    - Ne rédige jamais de devoir ni de corrigé à la place de l'élève.
    """

    /// Prompt envoyé à Mistral (via `chatDirect`) pour extraire 3 repères clés + 1 règle d'or + 1 question d'ouverture
    /// à partir des pages Prépabac scannées, sans jamais dévoiler un corrigé expliqué avant l'étape 4.
    static func buildPrepabacLessonPrompt(session: AtelierSession, attachment: AtelierPrepabacAttachment) -> String {
        let spoilerGuard = attachment.containsModelAnswer
            ? "RÈGLE ABSOLUE : ces pages contiennent un corrigé expliqué ou un plan modèle. NE RÉVÈLE JAMAIS le plan corrigé, la réponse modèle ni les arguments tout faits du corrigé ! Utilise uniquement les repères de cours, définitions, notions et conseils de méthode."
            : "Appuie-toi fidèlement sur les notions, distinctions, auteurs et repères présents dans ces pages."

        let textRule = session.exercisePart == .interpretation
            ? "Claudia travaille sur le texte de \(session.annale.auteur)."
            : "IMPORTANT : Claudia fait un essai/plan autonome — elle N'A PAS le texte de \(session.annale.auteur) devant elle. NE MENTIONNE PAS \(session.annale.auteur) ni son texte dans la question d'ouverture !"

        return """
        Claudia prépare son Atelier guidé de 45 min (\(session.subject.fullTitle)) à partir de \(attachment.pageCount) page(s) de son livre « \(attachment.sourceLabel) ».
        - Compétence travaillée : \(session.skill.label)
        - Question posée à Claudia : \(session.activeQuestion)
        - \(textRule)

        \(spoilerGuard)

        Réponds UNIQUEMENT par ce JSON exact :
        {
          "takeaways": [
            "Repère 1 tiré des pages (notion, distinction ou auteur clé, 1 phrase courte)",
            "Repère 2 tiré des pages (1 phrase courte)",
            "Repère 3 tiré des pages (1 phrase courte)"
          ],
          "goldenRule": "1 règle d'or concrète et courte (1 phrase) alignée sur « \(session.skill.label) » pour sa rédaction.",
          "firstWarmupQuestion": "1 question toute simple, directe et chaleureuse en français courant (1 seule phrase de 18 mots maximum, zéro jargon) pour aider Claudia à donner sa première intuition face à la question."
        }

        Texte extrait des pages Prépabac :
        \(String(attachment.extractedText.prefix(9500)))
        """
    }

    static func parsePrepabacSummary(_ raw: String, session: AtelierSession) -> AtelierPrepabacSummary {
        let sanitized = sanitizeUtilityText(raw)
        if let start = sanitized.firstIndex(of: "{"),
           let end = sanitized.lastIndex(of: "}"),
           start < end,
           let data = String(sanitized[start...end]).data(using: .utf8) {
            struct Payload: Decodable {
                let takeaways: [String]?
                let goldenRule: String?
                let firstWarmupQuestion: String?
            }
            if let p = try? JSONDecoder().decode(Payload.self, from: data) {
                let cleanTakeaways = (p.takeaways ?? [])
                    .map { sanitizeUtilityText($0) }
                    .filter { !$0.isEmpty }
                let cleanRule = sanitizeUtilityText(p.goldenRule ?? "")
                let cleanQ = sanitizeUtilityText(p.firstWarmupQuestion ?? "")
                if !cleanTakeaways.isEmpty || !cleanRule.isEmpty {
                    return AtelierPrepabacSummary(
                        takeaways: cleanTakeaways.isEmpty
                            ? ["Repères de cours intégrés à ton atelier pour appuyer ton raisonnement."]
                            : Array(cleanTakeaways.prefix(4)),
                        goldenRule: cleanRule.isEmpty
                            ? SkillMasteryProfile.defaultMethodFor(skill: session.skill)
                            : cleanRule,
                        firstWarmupQuestion: cleanQ.isEmpty ? nil : cleanQ
                    )
                }
            }
        }

        // Repli propre si le modèle a renvoyé du texte brut : on extrait 3 lignes utiles sans aucune balise.
        let bullets = sanitized
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*0123456789.)")) }
            .filter { $0.count >= 12 }
        return AtelierPrepabacSummary(
            takeaways: bullets.isEmpty
                ? ["Pages Prépabac prêtes : mobilise leurs notions et auteurs pendant ta réflexion."]
                : Array(bullets.prefix(3)),
            goldenRule: SkillMasteryProfile.defaultMethodFor(skill: session.skill),
            firstWarmupQuestion: nil
        )
    }

    // MARK: - Étape 2 : Échauffement interactif mené par le Coach (remplit les 3 blocs de préparation)

    /// Message d'ouverture immédiat (zéro latence) quand Claudia arrive sur une étape guidée par le Coach.
    static func openingCoachTurn(for session: AtelierSession, step: AtelierStep) -> String {
        switch step {
        case .preparer:
            return session.rappelSummary
        case .reflechir:
            if let customQ = session.prepabacSummary?.firstWarmupQuestion,
               !customQ.isEmpty,
               customQ.count <= 170 {
                return "On prépare ton plan en 3 petites questions rapides — réponds simplement avec tes mots !\n\n\(customQ)"
            }
            if session.exercisePart == .interpretation {
                return "On prépare ton analyse en 3 petites questions rapides.\n\nPour commencer : à la première lecture de la consigne sur \(session.annale.auteur), quelle idée principale te saute aux yeux ?"
            }
            return "On prépare ton plan en 3 petites questions rapides — réponds simplement avec tes mots !\n\nPour commencer : face à cette question, quelle est ta première intuition spontanée (plutôt oui, plutôt non, ou ça dépend) ?"
        case .rediger:
            return "À toi de jouer ! Ta feuille de préparation et ta règle d'or restent juste au-dessus. Je reste discret pendant que tu rédiges — clique sur « Un indice » si tu bloques."
        case .debriefer:
            if let eval = session.evaluation {
                let focus = eval.whatToFix.first ?? eval.nextMethodStep
                return "Beau travail d'être allée au bout ! Je te propose un micro-exercice de 2 minutes ici même pour ancrer le progrès : essaie de reformuler juste une phrase ou un passage pour corriger ceci — « \(focus) ». Envoie ton essai (à l'écrit ou à l'oral) et je te dis tout de suite si ça tient !"
            }
            return "Ta production est prête : lance la correction pour voir tes points forts, ta note d'entraînement et notre micro-exercice ciblé."
        }
    }

    static func buildWarmupSystemPrompt(session: AtelierSession) -> String {
        let spoilerRule: String
        if let prep = session.prepabacAttachment {
            if prep.containsModelAnswer {
                spoilerRule = "RÈGLE ANTI-SPOILER ABSOLUE : des pages Prépabac avec corrigé sont jointes. NE RÉVÈLE JAMAIS le plan du corrigé ni ses réponses toutes faites ; appuie-toi uniquement sur les définitions/repères pour guider Claudia par questions."
            } else {
                spoilerRule = "Pages Prépabac jointes (« \(prep.sourceLabel) ») : appuie tes relances sur les notions et auteurs présents dans ces pages :\n\(String(prep.extractedText.prefix(4000)))"
            }
        } else {
            spoilerRule = "Aucun Prépabac joint pour cet atelier : guide Claudia avec le programme officiel de \(session.subject.fullTitle)."
        }

        let textScopeNote = session.exercisePart == .interpretation
            ? "Claudia travaille sur le texte de \(session.annale.auteur)."
            : "IMPORTANT : Claudia fait un essai/plan autonome — elle N'A PAS le texte de \(session.annale.auteur) devant elle. Ne lui pose JAMAIS de question sur le texte de \(session.annale.auteur)."

        return """
        Tu es le Coach de \(session.subject.fullTitle) de Claudia (Terminale, objectif 15/20).
        Tu mènes l'étape 2 (« Préparer tes idées ») de son Atelier guidé.

        Consigne : \(session.activeQuestion)
        Exercice : \(session.exercisePart.label(for: session.subject))
        Compétence ciblée : \(session.skill.label) — \(session.skill.description)
        Repère de lecture : \(session.annale.repereLecture)
        \(textScopeNote)

        État actuel de ses 3 étapes de préparation :
        \(session.prepNotes.isEmpty ? "(encore vide)" : session.prepNotes.summaryForPrompt)

        \(spoilerRule)

        TA POSTURE :
        - Très simple, chaleureux et direct : 2 phrases courtes maximum par tour (français courant, jamais de phrases académiques lourdes).
        - Fond avant la forme : valide TOUJOURS ce qui est juste dans l'idée de Claudia avant de relancer. Ne critique jamais son orthographe ou sa formulation.
        - Ne rédige jamais de paragraphe ni de devoir complet à sa place : tu résumes SES idées dans `prepUpdate` (en 1 ligne claire).
        - Avance pas à pas sur 3 points : (1) Problématique / tension → (2) 2 ou 3 axes → (3) 2 exemples / auteurs ou repères.
        - Pose UNE SEULE question courte à la fois. Dès que les 3 points sont posés, félicite-la en 1 phrase et mets `"readyToWrite": true`.
        - N'ajoute JAMAIS `[ATELIER:...]`, `[CHOIX]` ni « Souhaites-tu que j'aille plus dans le détail ? ».

        Réponds UNIQUEMENT par ce JSON valide :
        {
          "coachReply": "Ta réponse courte, encourageante + ta seule prochaine question (ou feu vert pour rédiger).",
          "prepUpdate": {
            "problematique": "Chaîne mise à jour SI Claudia vient d'apporter/affiner sa tension ou problématique, sinon null",
            "axes": "Chaîne mise à jour SI Claudia vient d'apporter/affiner ses 2-3 idées/axes, sinon null",
            "exemples": "Chaîne mise à jour SI Claudia vient de choisir/citer des exemples, œuvres ou auteurs, sinon null"
          },
          "readyToWrite": false
        }
        """
    }

    static func parseWarmupReply(_ raw: String) -> AtelierWarmupReply {
        let sanitized = sanitizeUtilityText(raw)
        if let start = sanitized.firstIndex(of: "{"),
           let end = sanitized.lastIndex(of: "}"),
           start < end,
           let data = String(sanitized[start...end]).data(using: .utf8) {
            struct PrepUpdate: Decodable {
                let problematique: String?
                let axes: String?
                let exemples: String?
            }
            struct Payload: Decodable {
                let coachReply: String?
                let prepUpdate: PrepUpdate?
                let readyToWrite: Bool?
            }
            if let p = try? JSONDecoder().decode(Payload.self, from: data) {
                let reply = sanitizeUtilityText(p.coachReply ?? "")
                if !reply.isEmpty {
                    let cleanOpt: (String?) -> String? = { val in
                        guard let v = val?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !v.isEmpty, v.lowercased() != "null" else { return nil }
                        return sanitizeUtilityText(v)
                    }
                    return AtelierWarmupReply(
                        coachReply: reply,
                        problematiqueUpdate: cleanOpt(p.prepUpdate?.problematique),
                        axesUpdate: cleanOpt(p.prepUpdate?.axes),
                        exemplesUpdate: cleanOpt(p.prepUpdate?.exemples),
                        readyToWrite: p.readyToWrite ?? false
                    )
                }
            }
        }

        return AtelierWarmupReply(
            coachReply: sanitized.isEmpty
                ? "Bonne piste ! Comment peux-tu maintenant l'illustrer avec un exemple précis ou une nuance ?"
                : sanitized,
            problematiqueUpdate: nil,
            axesUpdate: nil,
            exemplesUpdate: nil,
            readyToWrite: false
        )
    }

    // MARK: - Étape 3 : Indice discret (sans rédiger à sa place)

    static func buildHintSystemPrompt(session: AtelierSession) -> String {
        let antiSpoiler = (session.prepabacAttachment?.containsModelAnswer == true)
            ? "NE RÉVÈLE JAMAIS le corrigé Prépabac joint."
            : ""
        return """
        Tu es le Coach de \(session.subject.fullTitle) de Claudia. Elle est en train de rédiger son exercice (étape 3) et demande un petit coup de pouce.
        Règles strictes :
        - Réponds en 2 à 3 phrases courtes maximum (sans émoji, sans `[ATELIER:...]`, sans `[CHOIX]`).
        - Ne rédige JAMAIS de phrase toute faite à recopier : donne 1 question-déclic ou 1 piste concrète sur son brouillon actuel pour débloquer la suite.
        \(antiSpoiler)
        """
    }

    static func buildHintPrompt(session: AtelierSession) -> String {
        let draftExcerpt = session.combinedSubmission.isEmpty
            ? "(Elle n'a pas encore commencé à écrire ou écrit sur papier.)"
            : String(session.combinedSubmission.prefix(2500))
        return """
        Sujet : \(session.activeQuestion)
        Compétence ciblée : \(session.skill.label)
        Sa feuille de préparation :
        \(session.prepNotes.isEmpty ? "(vide)" : session.prepNotes.summaryForPrompt)

        Son brouillon actuel :
        \(draftExcerpt)

        Donne-lui UN seul coup de pouce court et concret pour débloquer la suite maintenant.
        """
    }

    // MARK: - Étape 4 : Correction notée (/20 entraînement) & Débrief en direct

    static let markingSystemPrompt = """
    Tu es un correcteur-coach bienveillant et exigeant de Terminale (HLP et Philosophie, objectif 15/20 au bac 2027).
    Règles impératives :
    - Fond avant la forme : ne pénalise jamais l'orthographe, la grammaire ou une formulation un peu orale.
    - Zéro tolérance sur les erreurs factuelles manifestes : vérifie chaque auteur, œuvre, citation, siècle et thèse ; signale franchement toute fausse attribution ou contresens net dans `whatToFix` et `stepByStepWalkthrough`.
    - Réponds UNIQUEMENT par un objet JSON valide (sans texte avant ni après, sans émoji, sans `[ATELIER:...]` ni `[CHOIX]`).
    """

    /// Prompt envoyé à Mistral en Étape 4 pour noter la production d'entraînement (/20 indicatif)
    /// et rédiger un débriefing pas à pas bienveillant et exigeant sur le fond.
    static func buildMarkingPrompt(session: AtelierSession) -> String {
        let subjectContext = session.subject == .philo
            ? "Matière : Philosophie Tronc commun (coeff. 8) — barème Dissertation / Explication de texte + repères philosophiques."
            : "Matière : Spécialité HLP (coeff. 16) — barème Question d'interprétation / Essai."
        var contextBlocks: [String] = [
            subjectContext,
            "Compétence ciblée : \(session.skill.label) (\(session.skill.description))",
            "Sujet officiel : \(session.annale.annee) — \(session.annale.auteur) (\(session.subject == .philo ? "Notion" : "Thème") : \(session.annale.entree))",
            "Exercice demandé : \(session.exercisePart.label(for: session.subject)) — \(session.activeQuestion)"
        ]
        if let anchor = session.memoryAnchor {
            contextBlocks.append("Ancre mémorielle précédente (« \(anchor.sourceTitle) ») : point faible antérieur = \(anchor.whatSlipped) ; méthode convenue = \(anchor.agreedMethod)")
        }
        if !session.prepNotes.isEmpty {
            contextBlocks.append("Feuille de préparation co-construite en étape 2 :\n\(session.prepNotes.summaryForPrompt)")
        }
        if let prep = session.prepabacAttachment {
            let role = prep.containsModelAnswer
                ? "Pages Prépabac HLP scannées par Claudia (incluant un CORRIGÉ EXPLIQUÉ — tu peux maintenant comparer son travail avec les points clés de ce corrigé !)"
                : "Pages Prépabac HLP scannées par Claudia (cours / méthode — vérifie si elle a bien mobilisé ces repères)"
            contextBlocks.append("\(role) :\n\(String(prep.extractedText.prefix(7000)))")
        }

        return """
        Tu corriges la production réalisée par Claudia pendant son Atelier ciblé de 45 minutes.

        Règles impératives de correction :
        - Fond avant la forme : Claudia a déjà passé le bac de français ; NE LA PÉNALISE JAMAIS sur l'orthographe, la grammaire ou une formulation un peu orale. Évalue uniquement la compréhension, la méthode et la profondeur du raisonnement.
        - **Vérification factuelle obligatoire** : contrôle chaque paire auteur ↔ œuvre, chaque citation, chaque siècle et chaque thèse qu'elle mobilise. Si une attribution ou un fait est manifestement faux (ex. œuvre attribuée au mauvais auteur), signale-le franchement dans `whatToFix` avec la vraie référence exacte et ne le compte jamais dans `whatWorked`.
        - Sois honnête, exigeant et encourageant (ni complaisant ni cassant). Note indicative d'entraînement réaliste sur 20 (par pas de 0,5).
        - Ne rédige pas le devoir complet à sa place : explique ce qui marche, ce qui coince, et montre 1 micro-amélioration concrète qu'elle peut appliquer seule.
        - Réponds UNIQUEMENT par un objet JSON valide (sans texte avant ni après, sans émoji) :
        {
          "indicativeScore": 13.5,
          "whatWorked": ["Force précise n°1 en citant son raisonnement", "Force précise n°2"],
          "whatToFix": ["Axe d'amélioration n°1 clair et actionnable", "Axe d'amélioration n°2"],
          "stepByStepWalkthrough": "Débriefing pas à pas en 4 à 6 phrases claires : comment elle s'en est sortie sur \(session.skill.label) par rapport à son objectif, ce qui a bien pris, et où le raisonnement peut gagner en profondeur.",
          "nextMethodStep": "1 réflexe concret à garder pour son prochain devoir ou atelier.",
          "prepabacComparison": "Comparaison courte avec les repères ou le corrigé de son Prépabac (ou chaîne vide si aucun Prépabac joint)."
        }

        Contexte de l'atelier :
        \(contextBlocks.joined(separator: "\n"))

        Production de Claudia :
        \(String(session.combinedSubmission.prefix(10000)))
        """
    }

    static func buildDebriefSystemPrompt(session: AtelierSession) -> String {
        let evalSummary: String
        if let eval = session.evaluation {
            evalSummary = """
            Note indicative : \(eval.indicativeScore)/20.
            Points forts : \(eval.whatWorked.joined(separator: " ; "))
            À améliorer : \(eval.whatToFix.joined(separator: " ; "))
            Réflexe retenu : \(eval.nextMethodStep)
            \(eval.prepabacComparison.map { "Comparaison Prépabac : \($0)" } ?? "")
            """
        } else {
            evalSummary = "(Correction pas encore générée)"
        }

        return """
        Tu es le Coach de \(session.subject.fullTitle) de Claudia. Vous êtes en étape 4 (Débrief & micro-exercice en direct) à la fin de son Atelier.
        Sujet : \(session.annale.annee) — \(session.annale.auteur)
        Consigne : \(session.activeQuestion)
        Compétence : \(session.skill.label)
        Production de Claudia :
        \(String(session.combinedSubmission.prefix(4000)))

        Bilan de correction :
        \(evalSummary)

        TA POSTURE :
        - Réponds en 2 à 4 phrases courtes, chaleureuses et très concrètes (sans émoji, sans `[ATELIER:...]`, sans `[CHOIX]`, sans « Souhaites-tu que j'aille plus dans le détail ? »).
        - Fond avant la forme : valide d'abord ce que Claudia a amélioré dans sa tentative, puis propose 1 petit ajustement si besoin ou félicite-la quand le réflexe est acquis !
        - Ne réécris pas son devoir à sa place.
        """
    }

    static func parseEvaluationJSON(_ raw: String, skillEntry: SkillMasteryEntry? = nil) -> AtelierEvaluation? {
        guard let start = raw.firstIndex(of: "{"),
              let end = raw.lastIndex(of: "}"),
              start < end else { return nil }
        let jsonStr = String(raw[start...end])
        struct Payload: Decodable {
            let indicativeScore: Double
            let whatWorked: [String]
            let whatToFix: [String]
            let stepByStepWalkthrough: String
            let nextMethodStep: String
            let prepabacComparison: String?
        }
        guard let data = jsonStr.data(using: .utf8),
              let p = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }

        let clampedScore = min(20.0, max(0.0, (p.indicativeScore * 2.0).rounded() / 2.0))
        let worked = p.whatWorked.map { sanitizeUtilityText($0) }.filter { !$0.isEmpty }
        let fixes = p.whatToFix.map { sanitizeUtilityText($0) }.filter { !$0.isEmpty }
        let walkthrough = sanitizeUtilityText(p.stepByStepWalkthrough)
        guard !walkthrough.isEmpty else { return nil }

        var simEntry = skillEntry ?? SkillMasteryEntry(
            skill: .problematisation,
            level: .enProgres,
            evidenceCount: 0,
            lastPracticedAt: nil,
            recentScores: [],
            anchors: []
        )
        simEntry.recordPractice(score: clampedScore, anchor: nil)

        let prepComp = p.prepabacComparison.map { sanitizeUtilityText($0) }
        let cleanNext = sanitizeUtilityText(p.nextMethodStep)
        return AtelierEvaluation(
            indicativeScore: clampedScore,
            whatWorked: worked.isEmpty ? ["Tu es allée au bout de l'exercice sur un sujet neuf."] : worked,
            whatToFix: fixes.isEmpty ? ["Approfondis encore le lien entre chaque exemple et ta thèse."] : fixes,
            stepByStepWalkthrough: walkthrough,
            nextMethodStep: cleanNext.isEmpty
                ? "Garde le même réflexe de méthode au prochain bloc."
                : cleanNext,
            prepabacComparison: (prepComp?.isEmpty == false) ? prepComp : nil,
            updatedLevel: simEntry.level
        )
    }

    /// Repli déterministe propre si hors ligne ou sans clé API Mistral.
    static func buildFallbackEvaluation(session: AtelierSession, skillEntry: SkillMasteryEntry) -> AtelierEvaluation {
        let wordCount = session.combinedSubmission.split { $0.isWhitespace || $0.isNewline }.count
        let score: Double
        if wordCount >= 180 { score = 14.0 }
        else if wordCount >= 90 { score = 12.5 }
        else if wordCount >= 35 { score = 11.0 }
        else { score = 9.5 }

        var sim = skillEntry
        sim.recordPractice(score: score, anchor: nil)

        return AtelierEvaluation(
            indicativeScore: score,
            whatWorked: [
                "Tu as transféré la méthode « \(session.skill.label) » sur un sujet officiel neuf (\(session.annale.annee)).",
                "Production enregistrée (\(wordCount) mots) — bonne régularité dans le Bloc 45 min."
            ],
            whatToFix: [
                "Connecte ta clé API Mistral dans Réglages pour une correction détaillée ligne par ligne sur le fond.",
                "Relis ta production en vérifiant : \(SkillMasteryProfile.defaultMethodFor(skill: session.skill))"
            ],
            stepByStepWalkthrough: "Mode hors ligne : ta production sur « \(session.annale.auteur) » est bien enregistrée. Vérifie que chaque paragraphe répond explicitement à la question posée et que tes exemples sont analysés plutôt que simplement cités.",
            nextMethodStep: SkillMasteryProfile.defaultMethodFor(skill: session.skill),
            prepabacComparison: session.prepabacAttachment != nil
                ? "Pages Prépabac jointes (« \(session.prepabacAttachment!.sourceLabel) ») — compare tes arguments aux repères clés de ta fiche."
                : nil,
            updatedLevel: sim.level
        )
    }

    /// Construit le prompt pour poursuivre le débriefing de l'Atelier dans le Coach (voix ou texte).
    static func buildCoachDeepDivePrompt(session: AtelierSession) -> String {
        let scoreLine = session.evaluation.map {
            String(format: "Note indicative d'entraînement : %g/20. Points forts : %@. Axes à retravailler : %@.",
                   $0.indicativeScore,
                   $0.whatWorked.joined(separator: " ; "),
                   $0.whatToFix.joined(separator: " ; "))
        } ?? ""
        return """
        On débriefe ensemble mon Atelier ciblé de 45 min sur « \(session.skill.label) » !
        Sujet : \(session.annale.annee) — \(session.annale.auteur)
        Question : \(session.activeQuestion)
        \(scoreLine)

        Voici ma production :
        \(String(session.combinedSubmission.prefix(5000)))

        Peux-tu reprendre avec moi le point le plus utile pour passer à 15/20, en me guidant par questions (sans rédiger à ma place) ?
        """
    }
}
