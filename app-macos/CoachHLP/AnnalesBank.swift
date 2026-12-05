import Foundation

/// Les 6 grands piliers méthodologiques évalués au bac HLP (barème officiel + approfondissement).
enum HLPSkill: String, Codable, CaseIterable, Identifiable, Hashable {
    case problematisation
    case interpretationFine
    case profondeurArgumentation
    case lienExempleThese
    case transitions
    case conclusion

    var id: String { rawValue }

    var label: String {
        switch self {
        case .problematisation: return "Problématisation"
        case .interpretationFine: return "Interprétation fine"
        case .profondeurArgumentation: return "Profondeur d'argumentation"
        case .lienExempleThese: return "Lien exemple → thèse"
        case .transitions: return "Transitions & progression"
        case .conclusion: return "Conclusion & réponse précise"
        }
    }

    var shortLabel: String {
        switch self {
        case .problematisation: return "Problématique"
        case .interpretationFine: return "Interprétation"
        case .profondeurArgumentation: return "Argumentation"
        case .lienExempleThese: return "Exemples"
        case .transitions: return "Transitions"
        case .conclusion: return "Conclusion"
        }
    }

    var icon: String {
        switch self {
        case .problematisation: return "questionmark.diamond.fill"
        case .interpretationFine: return "text.magnifyingglass"
        case .profondeurArgumentation: return "brain.head.profile"
        case .lienExempleThese: return "link.circle.fill"
        case .transitions: return "arrow.triangle.turn.up.right.diamond.fill"
        case .conclusion: return "flag.checkered"
        }
    }

    /// Libellé aligné sur `COMPETENCES` pour l'enregistrement dans le carnet de bord.
    var competenceName: String {
        switch self {
        case .problematisation: return "Problématique"
        case .interpretationFine: return "Analyse du texte"
        case .profondeurArgumentation: return "Plan"
        case .lienExempleThese: return "Arguments et exemples"
        case .transitions: return "Plan"
        case .conclusion: return "Style et conclusion"
        }
    }

    var description: String {
        switch self {
        case .problematisation:
            return "Dégager la tension conceptuelle du sujet au lieu de reformuler la question."
        case .interpretationFine:
            return "Expliquer comment les mots, procédés et étapes du texte produisent du sens, sans paraphraser."
        case .profondeurArgumentation:
            return "Définir les notions, distinguer les nuances et dépasser les idées trop générales."
        case .lienExempleThese:
            return "Analyser chaque référence littéraire ou philosophique pour prouver explicitement l'argument."
        case .transitions:
            return "Enchaîner les idées de façon logique pour que chaque partie fasse progresser la réponse."
        case .conclusion:
            return "Répondre nettement à la problématique, récapituler le cheminement et ouvrir avec justesse."
        }
    }

    /// Rubriques à chercher dans le Prépabac HLP Terminale (Hatier — Cours & entraînement).
    var prepabacSectionHint: String {
        switch self {
        case .problematisation:
            return "« Les méthodes clés » (problématiser un sujet d'essai) et les sujets guidés du thème"
        case .interpretationFine:
            return "« Les méthodes clés » (répondre à la question d'interprétation) et un exercice guidé corrigé"
        case .profondeurArgumentation:
            return "« Un cours complet et visuel » (notions + carte mentale du thème) et les repères philosophiques"
        case .lienExempleThese:
            return "les encadrés d'œuvres/auteurs du cours et « 130 exos & sujets guidés » (corrigés expliqués)"
        case .transitions:
            return "« Les méthodes clés » (structurer et enchaîner les parties de l'essai) et un plan corrigé"
        case .conclusion:
            return "« Les méthodes clés » (réussir l'introduction et la conclusion) et un corrigé expliqué"
        }
    }

    /// Mots-clés repérés dans les annotations de prof, bilans et échanges pour détecter automatiquement cet axe.
    var detectionKeywords: [String] {
        switch self {
        case .problematisation:
            return ["problématique", "problematique", "problématis", "tension", "paradoxe", "enjeu", "hors sujet", "question posée"]
        case .interpretationFine:
            return ["paraphrase", "interprétation", "interpretation", "analyse du texte", "procédé", "citation", "relever", "mot du texte", "littéral"]
        case .profondeurArgumentation:
            return ["approfondir", "superficiel", "rapide", "nuance", "concept", "définir", "justifier", "développer", "argumentation", "trop général"]
        case .lienExempleThese:
            return ["exemple", "illustration", "catalogue", "référence", "relier", "thèse", "oeuvre", "œuvre", "auteur"]
        case .transitions:
            return ["transition", "enchaînement", "cohérence", "lien entre", "juxtapos", "plan", "progression", "structure"]
        case .conclusion:
            return ["conclusion", "ouverture", "bilan", "répondre à la question", "terminer", "fin de devoir"]
        }
    }
}

/// Niveau longitudinal de maîtrise sur l'année scolaire jusqu'au bac 2027 (#65).
enum MasteryLevel: String, Codable, CaseIterable, Equatable {
    case aRenforcer
    case enProgres
    case solide

    var label: String {
        switch self {
        case .aRenforcer: return "À renforcer"
        case .enProgres: return "En progrès"
        case .solide: return "Solide"
        }
    }

    var rank: Int {
        switch self {
        case .aRenforcer: return 0
        case .enProgres: return 1
        case .solide: return 2
        }
    }

    /// Difficulté d'annale recommandée selon la maîtrise actuelle (1 = guidé, 2 = standard, 3 = exigeant).
    var recommendedDifficulty: Int {
        switch self {
        case .aRenforcer: return 1
        case .enProgres: return 2
        case .solide: return 3
        }
    }
}

/// Ancre mémorielle concrète issue d'une copie passée ou d'un atelier de Claudia (#65).
struct SkillMemoryAnchor: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date
    var sourceTitle: String
    var whatWorked: String
    var whatSlipped: String
    var agreedMethod: String
}

/// État de maîtrise pour un pilier HLP donné.
struct SkillMasteryEntry: Codable, Identifiable, Equatable {
    var skill: HLPSkill
    var level: MasteryLevel
    var evidenceCount: Int
    var lastPracticedAt: Date?
    var recentScores: [Double]
    var anchors: [SkillMemoryAnchor]

    var id: String { skill.rawValue }

    var latestAnchor: SkillMemoryAnchor? { anchors.first }

    var averageScore: Double? {
        guard !recentScores.isEmpty else { return nil }
        return recentScores.reduce(0, +) / Double(recentScores.count)
    }

    /// Recalcule automatiquement le niveau après une nouvelle pratique notée ou un devoir analysé.
    mutating func recordPractice(score: Double?, anchor: SkillMemoryAnchor?, date: Date = Date()) {
        evidenceCount += 1
        lastPracticedAt = date
        if let score {
            recentScores.append(score)
            if recentScores.count > 8 {
                recentScores = Array(recentScores.suffix(8))
            }
        }
        if let anchor {
            anchors.insert(anchor, at: 0)
            if anchors.count > 6 {
                anchors = Array(anchors.prefix(6))
            }
        }
        recomputeLevel()
    }

    mutating func recomputeLevel() {
        let recentWindow = Array(recentScores.suffix(3))
        if recentWindow.count >= 2 {
            let avg = recentWindow.reduce(0, +) / Double(recentWindow.count)
            if avg >= 14.5 {
                level = .solide
            } else if avg >= 12.0 {
                level = .enProgres
            } else {
                level = .aRenforcer
            }
        } else if let last = recentWindow.last {
            if last >= 15.0 && evidenceCount >= 2 {
                level = .solide
            } else if last >= 12.0 {
                level = .enProgres
            } else {
                level = .aRenforcer
            }
        }
    }
}

/// Radar longitudinal des faiblesses et progrès sur les 6 compétences HLP (#65).
struct SkillMasteryProfile: Codable, Equatable {
    var updatedAt: Date
    var entries: [SkillMasteryEntry]

    static func empty(now: Date = Date()) -> SkillMasteryProfile {
        SkillMasteryProfile(
            updatedAt: now,
            entries: HLPSkill.allCases.map {
                SkillMasteryEntry(
                    skill: $0,
                    level: .enProgres,
                    evidenceCount: 0,
                    lastPracticedAt: nil,
                    recentScores: [],
                    anchors: []
                )
            }
        )
    }

    /// Garantit que les 6 compétences sont toujours présentes dans l'ordre canonique.
    mutating func ensureAllSkills() {
        let existing = Dictionary(uniqueKeysWithValues: entries.map { ($0.skill, $0) })
        entries = HLPSkill.allCases.map { skill in
            existing[skill] ?? SkillMasteryEntry(
                skill: skill,
                level: .enProgres,
                evidenceCount: 0,
                lastPracticedAt: nil,
                recentScores: [],
                anchors: []
            )
        }
    }

    func entry(for skill: HLPSkill) -> SkillMasteryEntry {
        entries.first(where: { $0.skill == skill })
            ?? SkillMasteryEntry(skill: skill, level: .enProgres, evidenceCount: 0, lastPracticedAt: nil, recentScores: [], anchors: [])
    }

    mutating func update(_ skill: HLPSkill, score: Double?, anchor: SkillMemoryAnchor?, date: Date = Date()) {
        ensureAllSkills()
        if let idx = entries.firstIndex(where: { $0.skill == skill }) {
            entries[idx].recordPractice(score: score, anchor: anchor, date: date)
            updatedAt = date
        }
    }

    /// Compétence prioritaire à travailler aujourd'hui :
    /// 1) Priorité aux compétences « À renforcer » (avec ancres concrètes d'abord, puis moyenne la plus basse),
    /// 2) Sinon compétence « En progrès » la moins récemment travaillée,
    /// 3) Sinon compétence « Solide » la plus ancienne à entretenir.
    var prioritySkill: HLPSkill {
        let sorted = entries.sorted { a, b in
            if a.level.rank != b.level.rank { return a.level.rank < b.level.rank }
            if (a.latestAnchor != nil) != (b.latestAnchor != nil) {
                return a.latestAnchor != nil
            }
            let avgA = a.averageScore ?? 11.5
            let avgB = b.averageScore ?? 11.5
            if abs(avgA - avgB) > 0.25 { return avgA < avgB }
            let dateA = a.lastPracticedAt ?? .distantPast
            let dateB = b.lastPracticedAt ?? .distantPast
            if dateA != dateB { return dateA < dateB }
            return a.skill.rawValue < b.skill.rawValue
        }
        return sorted.first?.skill ?? .problematisation
    }

    /// Vrai dès que le profil s'appuie sur au moins une copie, une séance ou un atelier analysé.
    var hasRecordedEvidence: Bool {
        entries.contains { $0.evidenceCount > 0 || !$0.anchors.isEmpty || !$0.recentScores.isEmpty }
    }

    /// Résumé compact injecté dans le contexte du Coach pour personnaliser chaque conseil.
    var promptSummaryForCoach: String {
        let weakest = entries.filter { $0.level == .aRenforcer }
        let solide = entries.filter { $0.level == .solide }
        var lines: [String] = []
        let probEntry = entry(for: .problematisation)
        if probEntry.level != .solide {
            lines.append("Vigilance prioritaire méthode : Problématisation (\(probEntry.level.label)) — guette toute absence de tension/paradoxe et entraîne ce réflexe en priorité.")
        }
        if !weakest.isEmpty {
            lines.append("Axes à renforcer en priorité : " + weakest.map(\.skill.label).joined(separator: ", "))
        } else {
            lines.append("Axe prioritaire du moment : \(entry(for: prioritySkill).skill.label)")
        }
        if !solide.isEmpty {
            lines.append("Points déjà solides : " + solide.map(\.skill.label).joined(separator: ", "))
        }
        for e in entries where e.latestAnchor != nil {
            if let anchor = e.latestAnchor {
                lines.append("- \(e.skill.shortLabel) (\(e.level.label), issu de « \(anchor.sourceTitle) ») : point bloquant = \(anchor.whatSlipped) ; méthode retenue = \(anchor.agreedMethod)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Construit ou enrichit le radar de manière déterministe (sans appel réseau) à partir des copies,
    /// sessions 45 min et échanges existants de Claudia.
    static func bootstrap(
        from homeworks: [HomeworkRecord],
        sessions: [SessionEntry],
        conversations: [ConversationThread],
        existing: SkillMasteryProfile? = nil,
        now: Date = Date()
    ) -> SkillMasteryProfile {
        var profile = existing ?? SkillMasteryProfile.empty(now: now)
        profile.ensureAllSkills()

        // 1. Analyse des copies corrigées (annotations & synthèses).
        for hw in homeworks.prefix(12) {
            let corpus = (hw.title + " " + hw.summary).lowercased()
            let matchedSkills = detectSkills(in: corpus)
            let targets = matchedSkills.isEmpty ? [.problematisation, .profondeurArgumentation] : matchedSkills
            for skill in targets {
                guard let idx = profile.entries.firstIndex(where: { $0.skill == skill }) else { continue }
                let alreadyAnchored = profile.entries[idx].anchors.contains { $0.sourceTitle == hw.title }
                if !alreadyAnchored {
                    let rawSummary = stripMarkdownForPlainText(hw.summary)
                        .replacingOccurrences(of: #"\[Page\s+\d+[^\]]*\]"#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let anchor = SkillMemoryAnchor(
                        date: hw.date,
                        sourceTitle: hw.title,
                        whatWorked: hw.grade.map { String(format: "Copie évaluée à %g/20 — bases déjà présentes sur le thème.", $0) }
                            ?? "Idées de départ repérées sur cette copie.",
                        whatSlipped: rawSummary.isEmpty || rawSummary.lowercased().contains("passage visé")
                            ? "Axe « \(skill.label) » signalé comme prioritaire sur cette copie."
                            : String(rawSummary.prefix(140)),
                        agreedMethod: defaultMethodFor(skill: skill)
                    )
                    profile.entries[idx].anchors.insert(anchor, at: 0)
                    profile.entries[idx].evidenceCount = max(profile.entries[idx].evidenceCount, 1)
                    if let g = hw.grade, g < 13.0 {
                        profile.entries[idx].level = .aRenforcer
                    }
                }
            }
        }

        // 2. Analyse des bilans de séances 45 min.
        for s in sessions.suffix(12) {
            let matched = detectSkills(in: (s.competence + " " + s.objectif + " " + s.bilan).lowercased())
            guard let skill = matched.first,
                  let idx = profile.entries.firstIndex(where: { $0.skill == skill }) else { continue }
            if profile.entries[idx].lastPracticedAt == nil || (profile.entries[idx].lastPracticedAt ?? .distantPast) < s.date {
                profile.entries[idx].lastPracticedAt = s.date
            }
            if let n = s.note, profile.entries[idx].recentScores.isEmpty {
                profile.entries[idx].recentScores.append(n)
                profile.entries[idx].evidenceCount = max(profile.entries[idx].evidenceCount, 1)
                profile.entries[idx].recomputeLevel()
            }
        }

        // 3. Si aucun signal fort n'est encore à renforcer mais qu'il existe des échanges, repérer les sujets récurrents.
        if !profile.entries.contains(where: { $0.level == .aRenforcer }) {
            let convoText = conversations.prefix(6).map { $0.title + " " + $0.previewText }.joined(separator: " ").lowercased()
            let detected = detectSkills(in: convoText)
            if let first = detected.first, let idx = profile.entries.firstIndex(where: { $0.skill == first }) {
                profile.entries[idx].level = .aRenforcer
            } else if let idx = profile.entries.firstIndex(where: { $0.skill == .problematisation }) {
                profile.entries[idx].level = .aRenforcer
            }
        }

        profile.updatedAt = now
        return profile
    }

    static func detectSkills(in lowercaseText: String) -> [HLPSkill] {
        var scores: [(HLPSkill, Int)] = []
        for skill in HLPSkill.allCases {
            let hits = skill.detectionKeywords.reduce(0) { acc, kw in
                acc + (lowercaseText.contains(kw) ? 1 : 0)
            }
            if hits > 0 {
                scores.append((skill, hits))
            }
        }
        return scores.sorted { $0.1 > $1.1 }.map(\.0)
    }

    static func defaultMethodFor(skill: HLPSkill) -> String {
        switch skill {
        case .problematisation:
            return "Partir du paradoxe du sujet : « D'un côté…, mais d'un autre côté… » puis formuler une question tendue en 1 phrase."
        case .interpretationFine:
            return "Sélectionner 3 passages ou mots précis du texte et expliquer ce que chaque procédé révèle, sans résumer."
        case .profondeurArgumentation:
            return "Pour chaque paragraphe : 1 idée directrice + 1 distinction conceptuelle + 1 objection anticipée."
        case .lienExempleThese:
            return "Appliquer la boucle AEI : Affirmer l'argument → Expliquer l'exemple (auteur/œuvre) → Interpréter son lien avec la thèse."
        case .transitions:
            return "Terminer chaque partie par 2 phrases : ce que l'on vient d'établir + la limite qui oblige à passer à la partie suivante."
        case .conclusion:
            return "Répondre directement à la problématique en 3 temps : bilan progressif → réponse nette → ouverture pertinente."
        }
    }
}

/// Sujet officiel d'annale du Bac (HLP 2022–2026 ou Philosophie Tronc commun 2021–2026) enrichi pour l'Atelier ciblé (#65 / #72).
struct SujetAnnale: Identifiable, Codable, Equatable {
    var code: String
    var subject: BacSubject
    var annee: String
    var entree: String
    var auteur: String
    var interp: String
    var essai: String
    var targetSkills: [HLPSkill]
    var difficulte: Int
    var repereLecture: String

    var id: String { code }

    enum CodingKeys: String, CodingKey {
        case code, subject, annee, entree, auteur, interp, essai, targetSkills, difficulte, repereLecture
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        subject = try c.decodeIfPresent(BacSubject.self, forKey: .subject) ?? .hlp
        annee = try c.decode(String.self, forKey: .annee)
        entree = try c.decode(String.self, forKey: .entree)
        auteur = try c.decode(String.self, forKey: .auteur)
        interp = try c.decode(String.self, forKey: .interp)
        essai = try c.decode(String.self, forKey: .essai)
        targetSkills = try c.decodeIfPresent([HLPSkill].self, forKey: .targetSkills) ?? [.problematisation, .profondeurArgumentation]
        difficulte = try c.decodeIfPresent(Int.self, forKey: .difficulte) ?? 2
        repereLecture = try c.decodeIfPresent(String.self, forKey: .repereLecture) ?? ""
    }

    init(
        code: String? = nil,
        subject: BacSubject = .hlp,
        annee: String,
        entree: String,
        auteur: String,
        interp: String,
        essai: String,
        targetSkills: [HLPSkill] = [.problematisation, .profondeurArgumentation],
        difficulte: Int = 2,
        repereLecture: String = "Repère les mots-clés de la question, la tension implicite et deux références précises."
    ) {
        self.code = code ?? "\(annee)-\(auteur)".lowercased().replacingOccurrences(of: " ", with: "-")
        self.subject = subject
        self.annee = annee
        self.entree = entree
        self.auteur = auteur
        self.interp = interp
        self.essai = essai
        self.targetSkills = targetSkills
        self.difficulte = difficulte
        self.repereLecture = repereLecture
    }
}

/// Banque vérifiée de 25 sujets officiels du Bac HLP (sessions 2022–2026 & sujet zéro éduscol),
/// couvrant les 6 entrées du programme de Terminale HLP.
let ANNALES_BAC_HLP: [SujetAnnale] = [
    // MARK: 1. Éducation, transmission et émancipation (6 sujets officiels)
    SujetAnnale(
        code: "2026-amnord-j2",
        annee: "Bac 2026 Amérique du Nord J2",
        entree: "Éducation, transmission et émancipation",
        auteur: "Annie Ernaux, Une femme (1988)",
        interp: "Comment la relation d'éducation entre la mère et la fille est-elle caractérisée dans le texte ? (interprétation littéraire)",
        essai: "Apprend-on seulement pour faire plaisir aux autres ? (essai philosophique)",
        targetSkills: [.problematisation, .lienExempleThese, .interpretationFine],
        difficulte: 1,
        repereLecture: "Observe l'ambivalence du désir d'apprendre : attachement affectif/social d'un côté, émancipation personnelle de l'autre."
    ),
    SujetAnnale(
        code: "2025-ce-afrique-j1",
        annee: "Bac 2025 Centres étrangers J1",
        entree: "Éducation, transmission et émancipation",
        auteur: "Marie d'Agoult, Premières années",
        interp: "Comment la narratrice décrit-elle dans cet extrait le plaisir de la lecture ? (interprétation littéraire)",
        essai: "L'interdit est-il essentiel à toute éducation ? (essai philosophique)",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions],
        difficulte: 2,
        repereLecture: "Distingue l'interdit qui protège et structure la liberté de l'interdit arbitraire qui bride l'autonomie."
    ),
    SujetAnnale(
        code: "2024-ce-g1-voltaire",
        annee: "Bac 2024 Centres étrangers G1",
        entree: "Éducation, transmission et émancipation",
        auteur: "Voltaire, L'Éducation des filles (1761)",
        interp: "Quel idéal d'éducation féminine le personnage de Sophronie incarne-t-il ? (interprétation littéraire)",
        essai: "Selon vous, toute éducation est-elle émancipatrice ? (essai philosophique)",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion],
        difficulte: 1,
        repereLecture: "Interroge le mot « toute » : distingue dressage/conformisme social et véritable libération de l'esprit critique."
    ),
    SujetAnnale(
        code: "2024-asie-j1-duras",
        annee: "Bac 2024 Asie J1",
        entree: "Éducation, transmission et émancipation",
        auteur: "Marguerite Duras, Moderato cantabile (1958)",
        interp: "Comment la liberté de l'enfant se manifeste-t-elle dans ce texte ? (interprétation littéraire)",
        essai: "L'éducation des enfants nécessite-t-elle leur adhésion ? (essai philosophique)",
        targetSkills: [.interpretationFine, .transitions, .profondeurArgumentation],
        difficulte: 2,
        repereLecture: "Pense la tension entre contrainte initiale nécessaire (Kant, Durkheim) et consentement actif de l'élève (Rousseau)."
    ),
    SujetAnnale(
        code: "2024-condorcet-rempl",
        annee: "Bac 2024 Condorcet",
        entree: "Éducation, transmission et émancipation",
        auteur: "Condorcet, Cinq mémoires sur l'instruction publique (1791)",
        interp: "Selon ce texte, quelles sont les conditions requises pour que l'éducation ne porte pas atteinte à la liberté ? (interprétation philosophique)",
        essai: "En quoi la littérature et les arts contribuent-ils à la libération de la pensée ? (essai littéraire)",
        targetSkills: [.lienExempleThese, .interpretationFine, .conclusion],
        difficulte: 2,
        repereLecture: "Appuie-toi sur 2 œuvres précises montrant comment la fiction ou l'art déplacent notre regard et défont les préjugés."
    ),
    SujetAnnale(
        code: "2024-ce-bis-durkheim",
        annee: "Bac 2024 Centres étrangers (bis)",
        entree: "Éducation, transmission et émancipation",
        auteur: "Émile Durkheim, Les Règles de la méthode sociologique (1894)",
        interp: "Pourquoi, selon ce texte, les contraintes sont-elles essentielles à notre éducation ? (interprétation philosophique)",
        essai: "En quoi la littérature et les arts aident-ils à s'émanciper ? (essai littéraire)",
        targetSkills: [.profondeurArgumentation, .lienExempleThese, .transitions],
        difficulte: 3,
        repereLecture: "Compare la socialisation par la norme (Durkheim) et l'espace critique ouvert par les œuvres littéraires et artistiques."
    ),

    // MARK: 2. Les expressions de la sensibilité (4 sujets officiels)
    SujetAnnale(
        code: "2025-metropole-j1",
        annee: "Bac 2025 Métropole J1",
        entree: "Les expressions de la sensibilité",
        auteur: "Condorcet, Cinq mémoires sur l'instruction publique (1791)",
        interp: "Pourquoi, d'après ce texte, faut-il « exercer l'âme des enfants » à la pitié ? (interprétation philosophique)",
        essai: "La littérature a-t-elle pour vocation d'éduquer à la sensibilité ? (essai littéraire)",
        targetSkills: [.problematisation, .lienExempleThese, .conclusion],
        difficulte: 1,
        repereLecture: "Interroge le mot « vocation » : la littérature éduque-t-elle moralement nos émotions ou les explore-t-elle sans visée utilitaire ?"
    ),
    SujetAnnale(
        code: "2024-amnord-j1-noailles",
        annee: "Bac 2024 Amérique du Nord J1",
        entree: "Les expressions de la sensibilité",
        auteur: "Anna de Noailles, Le Cœur innombrable (1901)",
        interp: "En quoi ce poème exprime-t-il une présence sensible au monde ? (interprétation littéraire)",
        essai: "Selon vous, la nature est-elle le seul moyen d'éveiller notre sensibilité ? (essai philosophique)",
        targetSkills: [.interpretationFine, .transitions, .lienExempleThese],
        difficulte: 1,
        repereLecture: "Repère la limite du mot « seul » : pars de la sensibilité face à la nature, puis élargis à l'art, autrui et l'épreuve."
    ),
    SujetAnnale(
        code: "2022-asie-j1-hegel",
        annee: "Bac 2022 Asie J1",
        entree: "Les expressions de la sensibilité",
        auteur: "Hegel, Esthétique (1818-1829)",
        interp: "Selon ce texte, comment la représentation artistique de nos passions permet-elle de nous en libérer ? (interprétation philosophique)",
        essai: "La littérature et les arts ont-ils vraiment un pouvoir consolateur ? (essai littéraire)",
        targetSkills: [.profondeurArgumentation, .lienExempleThese, .conclusion],
        difficulte: 2,
        repereLecture: "Pense à la catharsis (Aristote) et à la mise à distance esthétique (Hegel), puis nuance : l'art console-t-il ou ravive-t-il aussi l'inquiétude ?"
    ),
    SujetAnnale(
        code: "2022-amnord-j1-camus",
        annee: "Bac 2022 Amérique du Nord J1",
        entree: "Les expressions de la sensibilité",
        auteur: "Albert Camus, Noces (1939)",
        interp: "Comment ce texte nous fait-il entendre « la mélodie du monde » ? (interprétation littéraire)",
        essai: "L'art réconcilie-t-il l'homme et la nature ? (essai philosophique)",
        targetSkills: [.interpretationFine, .problematisation, .transitions],
        difficulte: 2,
        repereLecture: "Définis « réconcilier » : cela suppose une séparation préalable (technique, conscience) que l'art peut apaiser ou au contraire révéler."
    ),

    // MARK: 3. Les métamorphoses du moi (5 sujets officiels)
    SujetAnnale(
        code: "2025-amnord-j2-alain",
        annee: "Bac 2025 Amérique du Nord J2",
        entree: "Les métamorphoses du moi",
        auteur: "Alain, Éléments de philosophie (1941)",
        interp: "D'après ce texte, pourquoi le moi, malgré ses métamorphoses, ne peut-il pas se perdre lui-même ? (interprétation philosophique)",
        essai: "Que nous apprennent la littérature et les arts sur la complexité du moi ? (essai littéraire)",
        targetSkills: [.lienExempleThese, .profondeurArgumentation, .transitions],
        difficulte: 2,
        repereLecture: "Montre comment l'autobiographie, le roman ou l'autoportrait saisissent les contradictions du moi mieux qu'une définition figée."
    ),
    SujetAnnale(
        code: "2023-metropole-j2-nietzsche",
        annee: "Bac 2023 Métropole J2",
        entree: "Les métamorphoses du moi",
        auteur: "Friedrich Nietzsche, Aurore (1881)",
        interp: "D'après ce texte, pourquoi sommes-nous tous autre chose que ce que nous paraissons être ? (interprétation philosophique)",
        essai: "La littérature permet-elle de déchiffrer « l'alphabet [...] de notre moi » ? (essai littéraire)",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .lienExempleThese],
        difficulte: 3,
        repereLecture: "Exploite la métaphore de « l'alphabet » : le moi s'écrit et se lit par fragments, avec des zones opaques (inconscient, masques)."
    ),
    SujetAnnale(
        code: "2022-metropole-j1-birot",
        annee: "Bac 2022 Métropole J1",
        entree: "Les métamorphoses du moi",
        auteur: "Pierre Albert-Birot, L'Affaire Narcisse (1926)",
        interp: "« L'affaire Narcisse » : comment votre lecture du poème éclaire-t-elle ce titre ? (interprétation littéraire)",
        essai: "Se connaître soi-même, est-ce se découvrir « pièce unique » ? (essai philosophique)",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion],
        difficulte: 2,
        repereLecture: "Croise singularité irréductible (Montaigne, Rousseau) et part commune/sociale qui nous constitue (autrui, langage, condition humaine)."
    ),
    SujetAnnale(
        code: "2022-metropole-j2-rousseau",
        annee: "Bac 2022 Métropole J2",
        entree: "Les métamorphoses du moi",
        auteur: "Jean-Jacques Rousseau, Lettres morales (1758)",
        interp: "Dans quelle mesure pouvons-nous redevenir nous-mêmes ? (interprétation philosophique)",
        essai: "Lire permet-il d'accéder à une meilleure connaissance de soi ? (essai littéraire)",
        targetSkills: [.problematisation, .lienExempleThese, .transitions],
        difficulte: 1,
        repereLecture: "Pense au détour par autrui : lire éloigne-t-il de soi (évasion) ou offre-t-il un miroir critique pour se comprendre (Proust) ?"
    ),
    SujetAnnale(
        code: "2022-polynesie-j1-beauvoir",
        annee: "Bac 2022 Polynésie J1",
        entree: "Les métamorphoses du moi",
        auteur: "Simone de Beauvoir, Mémoires d'une jeune fille rangée (1958)",
        interp: "Pourquoi le passage de l'enfance à l'âge adulte effraie-t-il Simone de Beauvoir ? (interprétation littéraire)",
        essai: "Est-on le même à tous les âges de la vie ? (essai philosophique)",
        targetSkills: [.problematisation, .transitions, .conclusion],
        difficulte: 1,
        repereLecture: "Distingue l'identité-mêmeté (ce qui reste pareil) et l'identité-ipséité (se reconnaître soi à travers ses changements, Ricœur)."
    ),

    // MARK: 4. Création, continuités et ruptures (3 sujets officiels / éduscol)
    SujetAnnale(
        code: "eduscol-sujet-zero-2-riviere",
        annee: "Sujet zéro n°2 (éduscol)",
        entree: "Création, continuités et ruptures",
        auteur: "Jacques Rivière, Lettre à Antonin Artaud (1924)",
        interp: "En quoi la réflexion de Jacques Rivière expose-t-elle les déchirements du moi et de l'acte créateur ? (interprétation littéraire)",
        essai: "Parvient-on jamais à être soi-même ? (essai philosophique)",
        targetSkills: [.interpretationFine, .profondeurArgumentation, .conclusion],
        difficulte: 3,
        repereLecture: "Appuie-toi sur la notion d'« intermittences de l'être » : la création naît parfois précisément d'une faille plutôt que d'une maîtrise."
    ),
    SujetAnnale(
        code: "2023-polynesie-j1-shelley",
        annee: "Bac 2023 Polynésie J1",
        entree: "Création, continuités et ruptures",
        auteur: "Mary Shelley, Frankenstein (1818)",
        interp: "Comment la conscience du personnage évolue-t-elle au fil de ses lectures ? (interprétation littéraire)",
        essai: "Les histoires que nous découvrons nous permettent-elles de nous construire ? (essai philosophique)",
        targetSkills: [.lienExempleThese, .transitions, .problematisation],
        difficulte: 1,
        repereLecture: "Montre le double tranchant des récits hérités : ils donnent un langage et des modèles, mais peuvent aussi créer illusion ou rupture."
    ),
    SujetAnnale(
        code: "2025-ce-marin",
        annee: "Bac 2025 Centres étrangers (repère)",
        entree: "Création, continuités et ruptures",
        auteur: "Claire Marin, Rupture(s) (2019)",
        interp: "En quoi l'épreuve de la rupture transforme-t-elle notre rapport à soi et au temps ? (interprétation philosophique)",
        essai: "La littérature et les arts peuvent-ils saisir le moi sans le figer ? (essai littéraire)",
        targetSkills: [.profondeurArgumentation, .lienExempleThese, .conclusion],
        difficulte: 2,
        repereLecture: "Explore la tension entre la forme fixe de l'œuvre (un livre, un tableau) et le mouvement vivant qu'elle tente de restituer."
    ),

    // MARK: 5. Histoire et violence (6 sujets officiels)
    SujetAnnale(
        code: "2025-metropole-j2-szymborska",
        annee: "Bac 2025 Métropole J2",
        entree: "Histoire et violence",
        auteur: "Wisława Szymborska, Vue avec grain de sable (1996)",
        interp: "Que dit ce poème des victimes de la guerre ? (interprétation littéraire)",
        essai: "Peut-on conserver son humanité dans des circonstances qui risquent de nous en dépouiller ? (essai philosophique)",
        targetSkills: [.problematisation, .profondeurArgumentation, .conclusion],
        difficulte: 2,
        repereLecture: "Définis ce qu'est « conserver son humanité » (dignité, mémoire, langage, solidarité) face aux violences extrêmes (Levi, Arendt)."
    ),
    SujetAnnale(
        code: "2024-metropole-j1-aragon",
        annee: "Bac 2024 Métropole J1",
        entree: "Histoire et violence",
        auteur: "Louis Aragon, Le Roman inachevé (1956)",
        interp: "Quelles violences ce poème dit-il ? (interprétation littéraire)",
        essai: "Peut-on perdre son humanité ? (essai philosophique)",
        targetSkills: [.problematisation, .transitions, .profondeurArgumentation],
        difficulte: 2,
        repereLecture: "Distingue l'humanité biologique (inaliénable) et l'humanité morale (fragile, mise à l'épreuve chez le bourreau comme chez la victime)."
    ),
    SujetAnnale(
        code: "2024-polynesie-j1-aragon",
        annee: "Bac 2024 Polynésie J1",
        entree: "Histoire et violence",
        auteur: "Louis Aragon, Le Roman inachevé (1956)",
        interp: "Quelle image le poète donne-t-il de ses camarades disparus ? (interprétation littéraire)",
        essai: "La violence efface-t-elle toute trace d'humanité ? (essai philosophique)",
        targetSkills: [.interpretationFine, .lienExempleThese, .conclusion],
        difficulte: 1,
        repereLecture: "Pense à la trace : témoignage, poésie, résistance et mémoire comme ripostes à la tentative d'effacement."
    ),
    SujetAnnale(
        code: "2023-polynesie-j2-russell",
        annee: "Bac 2023 Polynésie J2",
        entree: "Histoire et violence",
        auteur: "Bertrand Russell, Essais sceptiques",
        interp: "Selon Russell, en quoi la guerre est-elle une folie ? (interprétation philosophique)",
        essai: "La littérature et les arts éclairent-ils les mécanismes de la violence ? (essai littéraire)",
        targetSkills: [.lienExempleThese, .transitions, .profondeurArgumentation],
        difficulte: 2,
        repereLecture: "Montre comment les œuvres démasquent les ressorts de la violence (propagande, peur, banalité du mal) tout en se heurtant à ses limites."
    ),
    SujetAnnale(
        code: "2022-amnord-j2-diop",
        annee: "Bac 2022 Amérique du Nord J2",
        entree: "Histoire et violence",
        auteur: "David Diop, Coups de pilon (1956)",
        interp: "Comment ce poème exprime-t-il la violence de l'histoire ? (interprétation littéraire)",
        essai: "Peut-on surmonter les épreuves de l'histoire ? (essai philosophique)",
        targetSkills: [.interpretationFine, .transitions, .conclusion],
        difficulte: 2,
        repereLecture: "Distingue oublier, pardonner et surmonter : comment la mémoire et la justice permettent-elles de reconstruire sans effacer ?"
    ),
    SujetAnnale(
        code: "2022-ce-j1-weil",
        annee: "Bac 2022 Centres étrangers J1",
        entree: "Histoire et violence",
        auteur: "Simone Weil, Réflexions sur les causes de la liberté et de l'oppression sociale",
        interp: "Pourquoi Simone Weil en vient-elle à affirmer que « tout se résume dans la question du pouvoir » ? (interprétation philosophique)",
        essai: "La littérature permet-elle de comprendre la violence dont l'homme est capable ? (essai littéraire)",
        targetSkills: [.profondeurArgumentation, .lienExempleThese, .interpretationFine],
        difficulte: 3,
        repereLecture: "Croise l'analyse philosophique de la force/du pouvoir (Weil, Arendt) et la capacité du récit à explorer les mobiles humains."
    ),

    // MARK: 6. L'humain et ses limites (3 sujets officiels)
    SujetAnnale(
        code: "2023-ce-g1-barjavel",
        annee: "Bac 2023 Centres étrangers G1",
        entree: "L'humain et ses limites",
        auteur: "René Barjavel, Ravage (1943)",
        interp: "Quelle image de la science cet extrait propose-t-il ? (interprétation littéraire)",
        essai: "Doit-on attendre de la science qu'elle réponde à toutes nos questions ? (essai philosophique)",
        targetSkills: [.problematisation, .profondeurArgumentation, .transitions],
        difficulte: 1,
        repereLecture: "Distingue les questions de fait (« comment ? », domaine scientifique) et les questions de sens ou de valeurs (« pourquoi ? », philosophie/art)."
    ),
    SujetAnnale(
        code: "2023-amnord-popper",
        annee: "Bac 2023 Amérique du Nord",
        entree: "L'humain et ses limites",
        auteur: "Karl Popper, À la recherche d'un monde meilleur",
        interp: "Pensez-vous que Popper démontre ici que la société contemporaine est déshumanisante ? (interprétation philosophique)",
        essai: "La littérature peut-elle nous aider à bien vivre en société ? (essai littéraire)",
        targetSkills: [.lienExempleThese, .profondeurArgumentation, .conclusion],
        difficulte: 2,
        repereLecture: "Nuance : la littérature développe l'empathie et le débat critique, mais elle ne dicte pas un mode d'emploi moral uniforme."
    ),
    SujetAnnale(
        code: "2022-polynesie-j2-martindugard",
        annee: "Bac 2022 Polynésie J2",
        entree: "L'humain et ses limites",
        auteur: "Roger Martin du Gard, Les Thibault",
        interp: "Quelle vision de l'humanité Antoine développe-t-il dans cet extrait ? (interprétation littéraire)",
        essai: "Peut-on envisager un monde sans guerre ? (essai philosophique)",
        targetSkills: [.problematisation, .transitions, .conclusion],
        difficulte: 2,
        repereLecture: "Croise réalisme anthropologique (rivalité, passions) et idéal régulateur du droit international (Kant, Projet de paix perpétuelle)."
    )
]

/// Alias rétrocompatible utilisé par `PlanningView` et les vues existantes.
let SUJETS: [SujetAnnale] = ANNALES_BAC_HLP

/// Sélectionneur intelligent d'annales neuves (transfert sans répétition, #65 / #72).
enum AnnalesBank {
    static func allPapers(for subject: BacSubject) -> [SujetAnnale] {
        switch subject {
        case .hlp: return ANNALES_BAC_HLP
        case .philo: return ANNALES_BAC_PHILO
        }
    }

    static func papers(for theme: String, subject: BacSubject = .hlp) -> [SujetAnnale] {
        allPapers(for: subject).filter { $0.entree == theme }
    }

    static func paper(withCode code: String) -> SujetAnnale? {
        (ANNALES_BAC_HLP + ANNALES_BAC_PHILO).first { $0.code == code }
    }

    /// Choisit un sujet **jamais encore travaillé** (ou le plus ancien si tous ont été faits),
    /// en croisant matière active, compétence cible, thème/notion courant et difficulté adaptée.
    static func selectFreshPaper(
        for skill: HLPSkill,
        subject: BacSubject = .hlp,
        preferredTheme: String? = nil,
        excluding usedCodes: Set<String> = [],
        preferredDifficulty: Int = 2
    ) -> SujetAnnale {
        let bank = allPapers(for: subject)
        let unused = bank.filter { !usedCodes.contains($0.code) }
        let pool = unused.isEmpty ? bank : unused

        func score(_ paper: SujetAnnale) -> Int {
            var s = 0
            if paper.targetSkills.first == skill { s += 30 }
            else if paper.targetSkills.contains(skill) { s += 18 }
            if let theme = preferredTheme, !theme.isEmpty, paper.entree == theme {
                s += 40
            }
            let diffDelta = abs(paper.difficulte - preferredDifficulty)
            s += max(0, 8 - diffDelta * 4)
            return s
        }

        return pool.max { a, b in
            let sa = score(a)
            let sb = score(b)
            if sa != sb { return sa < sb }
            return a.code > b.code
        } ?? bank[0]
    }
}
