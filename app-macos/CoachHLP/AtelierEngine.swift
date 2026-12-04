import Foundation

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
    /// alors caché comme grille de référence pendant les phases 1–3, puis compare en phase 4 !
    var containsModelAnswer: Bool
    var addedAt: Date = Date()
}

/// Résultat de la correction & du débriefing du Coach en phase 4 de l'Atelier (#65).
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

/// Séance structurée « Atelier ciblé » (HLP ou Philosophie Tronc commun) intégrée nativement au Bloc 45 min (#65 / #72).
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
    /// Production tapée au clavier pendant la phase 3.
    var draftText: String = ""
    /// Texte OCR/Vision extrait des photos de brouillon manuscrit pendant la phase 3.
    var handwrittenOCRText: String = ""
    var handwrittenPageCount: Int = 0
    /// Correction & débriefing générés en phase 4.
    var evaluation: AtelierEvaluation?
    var completedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, subject, createdAt, skill, exercisePart, annale, memoryAnchor
        case rappelSummary, prepabacPrompt, prepabacAttachment, structuredLessonGuide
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

    /// Recommandation exacte de fiches et numéros de pages dans le Prépabac Hatier (HLP ou Philosophie — #66 / #72).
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

/// Moteur pédagogique « Rappel → Transfert → Prépabac → Correction & Débriefing » (#65).
enum AtelierEngine {
    static let defaultPrepabacTitle = "Prépabac HLP Terminale — Cours & entraînement (Hatier)"

    static func effectiveBookTitle(manuelHLP: String, subject: BacSubject = .hlp) -> String {
        let trimmed = manuelHLP.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? subject.defaultPrepabacTitle : trimmed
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
            rappel = """
            Rappel de ton travail précédent (« \(anchor.sourceTitle) ») : \(anchor.whatWorked) Ce qui t'avait freinée : \(anchor.whatSlipped). Méthode retenue : \(anchor.agreedMethod)
            Nouveau terrain (\(subject.fullTitle)) : on applique exactement cette méthode sur un sujet officiel neuf (\(annale.annee) — \(annale.auteur)), sans jamais refaire la même copie.
            """
        } else {
            rappel = """
            Axe ciblé (\(subject.shortBadge)) : \(skill.label). Méthode clé : \(SkillMasteryProfile.defaultMethodFor(skill: skill))
            Nouveau terrain (transfert) : on s'entraîne directement sur une annale officielle neuve (\(annale.annee) — \(annale.auteur)) pour ancrer ce réflexe jusqu'au bac.
            """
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

    /// Prompt envoyé à Mistral pour structurer la mini-leçon à partir des pages Prépabac scannées
    /// sans jamais dévoiler un corrigé expliqué avant la phase 4.
    static func buildPrepabacLessonPrompt(session: AtelierSession, attachment: AtelierPrepabacAttachment) -> String {
        let spoilerGuard = attachment.containsModelAnswer
            ? "RÈGLE ABSOLUE : ces pages contiennent un corrigé expliqué ou un plan modèle. NE RÉVÈLE JAMAIS le plan corrigé, la réponse modèle ni les arguments tout faits du corrigé ! Utilise uniquement les repères de cours, définitions, notions et conseils de méthode pour guider Claudia."
            : "Appuie-toi fidèlement sur les notions, repères et méthodes de ces pages pour structurer son atelier."

        return """
        Tu es le Coach HLP de Claudia (Terminale, objectif 14-15/20).
        Claudia vient de photographier \(attachment.pageCount) page(s) de son livre « \(attachment.sourceLabel) » pour préparer son Atelier ciblé de 45 min.
        - Compétence travaillée : \(session.skill.label)
        - Sujet officiel choisi : \(session.annale.annee) — \(session.annale.auteur)
        - Question : \(session.activeQuestion)

        \(spoilerGuard)

        Produis une **feuille de route claire et motivante** en 3 petits blocs concis (sans émoji, 10 à 14 lignes max) :
        1. **Ce qu'on retient de ton Prépabac** (3 notions, distinctions ou réflexes clés tirés de ses pages).
        2. **3 questions d'échauffement pour ta lecture active (10 min)** (pour l'aider à penser par elle-même).
        3. **Ton repère de méthode pour la rédaction (20 min)** (1 règle d'or alignée sur « \(session.skill.label) »).

        Texte extrait des pages Prépabac :
        \(String(attachment.extractedText.prefix(9000)))
        """
    }

    /// Prompt envoyé à Mistral en Phase 4 pour noter la production d'entraînement (/20 indicatif)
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
        if let prep = session.prepabacAttachment {
            let role = prep.containsModelAnswer
                ? "Pages Prépabac HLP scannées par Claudia (incluant un CORRIGÉ EXPLIQUÉ — tu peux maintenant comparer son travail avec les points clés de ce corrigé !)"
                : "Pages Prépabac HLP scannées par Claudia (cours / méthode — vérifie si elle a bien mobilisé ces repères)"
            contextBlocks.append("\(role) :\n\(String(prep.extractedText.prefix(7000)))")
        }

        return """
        Tu es le Coach HLP de Claudia (Terminale, objectif 14-15/20 au bac 2027).
        Tu corriges sa production réalisée pendant un Atelier ciblé de 45 minutes.

        Règles impératives de correction :
        - Fond avant la forme : Claudia a déjà passé le bac de français ; NE LA PÉNALISE JAMAIS sur l'orthographe, la grammaire ou une formulation un peu orale. Évalue uniquement la compréhension, la méthode HLP et la profondeur du raisonnement.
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
        let worked = p.whatWorked.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let fixes = p.whatToFix.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let walkthrough = p.stepByStepWalkthrough.trimmingCharacters(in: .whitespacesAndNewlines)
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

        let prepComp = p.prepabacComparison?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AtelierEvaluation(
            indicativeScore: clampedScore,
            whatWorked: worked.isEmpty ? ["Tu es allée au bout de l'exercice sur un sujet neuf."] : worked,
            whatToFix: fixes.isEmpty ? ["Approfondis encore le lien entre chaque exemple et ta thèse."] : fixes,
            stepByStepWalkthrough: walkthrough,
            nextMethodStep: p.nextMethodStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Garde le même réflexe de méthode au prochain bloc."
                : p.nextMethodStep.trimmingCharacters(in: .whitespacesAndNewlines),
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

        Peux-tu reprendre avec moi le point le plus utile pour passer à 14-15/20, en me guidant par questions (sans rédiger à ma place) ?
        """
    }
}
