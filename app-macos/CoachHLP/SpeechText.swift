import Foundation

// MARK: - Détection situationnelle d'humeur (zéro latence, côté client)

enum CoachMood: String, Equatable {
    case decouragement   // frustration, agacement, perte de confiance
    case hesitation      // doute, peur de se tromper
    case reussite        // déclic, enthousiasme, soulagement
    case neutre

    /// Consigne éphémère transmise au coach pour ce tour afin d'adapter son empathie
    /// sans jamais céder sur le fond (règle 13).
    var promptHint: String? {
        switch self {
        case .decouragement:
            return "[Humeur détectée : frustration ou perte de confiance] Commence par 1 phrase humaine, sincère et déculpabilisante (« C'est normal de bloquer là-dessus, ça va venir… ») avant de proposer un tout petit pas faisable. Ne cède jamais sur la rigueur du fond (règle 13)."
        case .hesitation:
            return "[Humeur détectée : hésitation] Rassure brièvement et invite-la à tenter son idée sans crainte de se tromper : on évalue le fond avec bienveillance."
        case .reussite:
            return "[Humeur détectée : déclic / élan positif] Partage brièvement sa satisfaction avec une vraie chaleur (ou une pointe de jovialité légère) avant de passer à l'étape suivante."
        case .neutre:
            return nil
        }
    }

    /// Ajustement calibré de l'expressivité Voxtral 3 pour ce tour :
    /// plafonné à 1.55 pour garder une voix chaleureuse sans jamais déclencher d'hallucinations vocales (#79).
    func expressiveness(base: Double) -> Double {
        let delta: Double
        switch self {
        case .decouragement: delta = 0.14
        case .reussite: delta = 0.12
        case .hesitation: delta = 0.06
        case .neutre: delta = 0.0
        }
        return min(1.55, max(0.85, base + delta))
    }
}

enum DetecteurHumeurEleve {
    static func detecter(dans message: String) -> CoachMood {
        let m = message
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return .neutre }

        let decouragement = [
            "j'en ai marre", "marre de", "je comprends rien", "je ne comprends rien",
            "comprends pas", "j'y arrive pas", "je n'y arrive pas", "je suis nulle",
            "je suis nul", "c'est nul", "ça m'énerve", "m'énerve", "trop dur",
            "laisse tomber", "j'abandonne", "perdue", "encore raté", "c'est impossible",
            "pff", "ras le bol", "je galère", "horrible note", "catastrophe"
        ]
        if decouragement.contains(where: { m.contains($0) }) {
            return .decouragement
        }

        let reussite = [
            "j'ai compris", "ah oui", "trop bien", "génial", "super merci",
            "c'est clair", "j'ai réussi", "enfin compris", "chouette", "top merci", "bravo"
        ]
        if reussite.contains(where: { m.contains($0) }) {
            return .reussite
        }

        let hesitation = [
            "je sais pas trop", "je ne sais pas trop", "j'hésite", "j'ai peur de",
            "je suis pas sûre", "je ne suis pas sûre", "pas certaine", "peut-être que je me trompe"
        ]
        if hesitation.contains(where: { m.contains($0) }) {
            return .hesitation
        }

        return .neutre
    }
}

/// Une entrée de source extraite d'une réponse texte du coach (pour affichage
/// discret dans l'encadré « Sources » de la bulle, jamais lue à voix haute).
struct InlineSourceItem: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let url: URL?
}

/// Sépare le corps d'une réponse du coach de son éventuelle section finale
/// « Sources : » / « Source : » / « Références : », afin d'afficher les sources
/// dans un petit encadré dédié avec liens cliquables dans la bulle.
func separerCorpsEtSources(_ texte: String) -> (corps: String, sources: [InlineSourceItem]) {
    let motif = #"(?:^|\n)\s*(?:#{1,6}\s*)?(?:\*\*|__)?(?:sources?|références?|bibliographie|pour vérifier|voir aussi)\s*:?(?:\*\*|__)?\s*(?:\n|$)"#
    guard let plage = texte.range(of: motif, options: [.regularExpression, .caseInsensitive]) else {
        return (texte.trimmingCharacters(in: .whitespacesAndNewlines), [])
    }
    let corps = String(texte[..<plage.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    let blocSources = String(texte[plage.upperBound...])
    let items: [InlineSourceItem] = blocSources
        .components(separatedBy: .newlines)
        .compactMap { ligne -> InlineSourceItem? in
            var l = ligne.trimmingCharacters(in: .whitespacesAndNewlines)
            l = l.replacingOccurrences(of: #"^(?:[-*+•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
            l = l.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !l.isEmpty else { return nil }
            // Lien markdown [label](url)
            if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^\s)]+)\)"#),
               let match = regex.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)),
               let rLabel = Range(match.range(at: 1), in: l),
               let rURL = Range(match.range(at: 2), in: l) {
                let urlStr = String(l[rURL])
                let propre = l.replacingOccurrences(of: #"\[([^\]]+)\]\(https?://[^\s)]+\)"#, with: "$1", options: .regularExpression)
                    .replacingOccurrences(of: #"(\*\*|__)"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return InlineSourceItem(label: propre.isEmpty ? String(l[rLabel]) : propre, url: URL(string: urlStr))
            }
            // URL nue dans la ligne
            if let urlRange = l.range(of: #"https?://[^\s)\]]+"#, options: .regularExpression) {
                let urlStr = String(l[urlRange]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
                var label = l.replacingCharacters(in: urlRange, with: "")
                    .replacingOccurrences(of: #"(\*\*|__)"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " -–—:()"))
                if label.isEmpty { label = urlStr }
                return InlineSourceItem(label: label, url: URL(string: urlStr))
            }
            let propre = l.replacingOccurrences(of: #"(\*\*|__)"#, with: "", options: .regularExpression)
            return InlineSourceItem(label: propre, url: nil)
        }
    return (corps, items)
}

/// Proposition d'Atelier ciblé 45 min émise par le Coach via `[ATELIER:competence|theme]` (#68 / #72).
struct CoachAtelierSuggestion: Equatable {
    let subject: BacSubject
    let skill: HLPSkill
    let chapter: PrepabacChapter
    var theme: String { chapter.theme }
}

/// Sépare le corps de la réponse du Coach d'une éventuelle balise `[ATELIER:competence|theme]` (#68 / #72).
func separerCorpsEtAtelier(_ texte: String, defaultSubject: BacSubject = .hlp) -> (corps: String, suggestion: CoachAtelierSuggestion?) {
    let pattern = #"\[ATELIER\s*:\s*([^\|\]]+?)\s*(?:\|\s*([^\]]+))?\]"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        return (texte, nil)
    }
    let ns = texte as NSString
    let matches = regex.matches(in: texte, range: NSRange(location: 0, length: ns.length))
    guard let last = matches.last else {
        return (texte, nil)
    }

    let rawSkill = ns.substring(with: last.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    let rawTheme = last.numberOfRanges >= 3 && last.range(at: 2).location != NSNotFound
        ? ns.substring(with: last.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
        : ""

    let skill = parseHLPSkill(rawSkill) ?? .problematisation
    let (subject, chapter) = parseSubjectAndChapter(rawTheme, defaultSubject: defaultSubject)

    var cleaned = texte
    for match in matches.reversed() {
        if let swiftRange = Range(match.range, in: cleaned) {
            cleaned.removeSubrange(swiftRange)
        }
    }
    cleaned = cleaned.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)

    return (cleaned, CoachAtelierSuggestion(subject: subject, skill: skill, chapter: chapter))
}

private func parseHLPSkill(_ raw: String) -> HLPSkill? {
    if let direct = HLPSkill(rawValue: raw) { return direct }
    let lower = raw.lowercased()
    if let byCase = HLPSkill.allCases.first(where: { $0.rawValue.lowercased() == lower || $0.label.lowercased() == lower || $0.shortLabel.lowercased() == lower }) {
        return byCase
    }
    if lower.contains("interpr") || lower.contains("explic") { return .interpretationFine }
    if lower.contains("probl") { return .problematisation }
    if lower.contains("exempl") { return .lienExempleThese }
    if lower.contains("transit") { return .transitions }
    if lower.contains("conclu") { return .conclusion }
    if lower.contains("argum") || lower.contains("profond") { return .profondeurArgumentation }
    return nil
}

private func parseSubjectAndChapter(_ raw: String, defaultSubject: BacSubject) -> (BacSubject, PrepabacChapter) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return defaultSubject == .philo
            ? (.philo, PrepabacPhiloIndex.chapters[16])
            : (.hlp, PrepabacIndex.chapters[1])
    }
    let lower = trimmed.lowercased()

    // Respecte strictement la matière active (#88) : en Mode Philo, ne bascule JAMAIS sur un chapitre HLP
    // (et en Mode HLP, ne bascule jamais sur une notion Philo).
    let targetChapters = defaultSubject == .philo ? PrepabacPhiloIndex.chapters : PrepabacIndex.chapters
    if let exact = targetChapters.first(where: { $0.theme.lowercased() == lower || $0.titreLivre.lowercased() == lower }) {
        return (defaultSubject, exact)
    }
    for ch in targetChapters {
        if lower.contains("ch. \(ch.numero)") || lower.contains("chapitre \(ch.numero)") || lower == "\(ch.numero)" {
            return (defaultSubject, ch)
        }
    }
    if defaultSubject == .philo {
        return (.philo, PrepabacPhiloIndex.chapter(forNotion: trimmed))
    }
    return (.hlp, PrepabacIndex.chapter(forTheme: trimmed))
}

/// Nettoie un texte markdown (sortie du modèle) pour la lecture à voix haute :
/// images, liens, gras/italique, titres, puces et TOUTES les citations de sources
/// sont supprimés ; chaque élément de liste se termine par une virgule.
func nettoyerPourLaVoix(_ texte: String) -> String {
    var t = texte
    // Les balises interactives [ATELIER:...] et [CHOIX]...[/CHOIX] ne se lisent jamais à voix haute.
    t = t.replacingOccurrences(of: #"\[ATELIER\s*:[^\]]*\]"#, with: "", options: [.regularExpression, .caseInsensitive])
    if let choiceRange = t.range(of: #"\[CHOIX\][\s\S]*?(?:\[/CHOIX\]|$)"#, options: [.regularExpression, .caseInsensitive]) {
        t.removeSubrange(choiceRange)
    }
    // Les sources ne se lisent JAMAIS à voix haute : URLs, notes entre crochets,
    // parenthèses de citation/réglementation, et toute section finale « Sources : ».
    t = t.replacingOccurrences(of: #"https?://[^\s)\]]+"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(
        of: #"\([^)]*(?:sources?|références?|bulletin officiel|\bBO\b|éduscol|eduscol|note de service|arrêté|MENE[0-9A-Z]+|voir\s+http)[^)]*\)"#,
        with: "",
        options: [.regularExpression, .caseInsensitive]
    )
    t = t.replacingOccurrences(of: #"\[(?:\d+|sources?|réf\.?)\]"#, with: "", options: [.regularExpression, .caseInsensitive])
    t = t.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(\*\*|__|~~|`|\*)"#, with: "", options: .regularExpression)
    // Italiques Markdown au tiret bas (`_mot_`) sans casser d'éventuels identifiants internes
    t = t.replacingOccurrences(of: #"(?<!\p{L})_([^_\n]+)_(?!\p{L})"#, with: "$1", options: .regularExpression)
    // Remplace les sauts de paragraphe par une fin de phrase nette (JAMAIS de « … » nu,
    // qui pousse les modèles TTS neuronaux à halluciner des syllabes ou des mots parasites — #79).
    t = t.replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
    var dansLesSources = false
    let lignes = t.components(separatedBy: .newlines).compactMap { ligne -> String? in
        // Retire d'abord les préfixes de bloc citation Markdown (`> `, `>> `) AVANT les titres et puces
        // afin que `> - **Bel Ami**...` ne laisse JAMAIS de `>` ni de `-` parasites dans Voxtral TTS (#88).
        var l = ligne.replacingOccurrences(of: #"^\s*(?:>\s*)+"#, with: "", options: .regularExpression)
        // Ignore les filets horizontaux Markdown (`---`, `___`, `***`) qui sinon deviennent « ---. » à l'oral (#88).
        if l.range(of: #"^\s*[-_*—–]{3,}\s*$"#, options: .regularExpression) != nil {
            return nil
        }
        l = l.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
        // Ne coupe JAMAIS sur « Référence(s) : » (très fréquent en HLP/Philo pour les auteurs & œuvres) :
        // seules les sections bibliographiques/web finales (Sources, Sources vérifiées, Bibliographie…) sont tues (#79).
        if l.range(of: #"^\s*(?:sources?(?:\s+vérifiées?)?|bibliographie|pour vérifier|voir aussi)\s*:?"#, options: [.regularExpression, .caseInsensitive]) != nil {
            dansLesSources = true
            return nil
        }
        if dansLesSources { return nil }
        let etaitUneListe = l.range(of: #"^\s*(?:[-*+•]|\d+[.)])\s+"#, options: .regularExpression) != nil
        l = l.replacingOccurrences(of: #"^\s*(?:[-*+•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        l = l.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return nil }
        if etaitUneListe && !".,;:!?".contains(l.last!) {
            l += ","
        } else if !etaitUneListe && !".,;:!?".contains(l.last!) {
            l += "."
        }
        return l
    }
    t = lignes.joined(separator: " ")
    // Supprime les émojis et pictogrammes (⚠️, ✨, ✅, 💡…) qui perturbent l'ancrage linguistique français de Voxtral (#87).
    t = t.unicodeScalars.filter { scalar in
        if scalar.properties.isEmojiPresentation || scalar.properties.isEmoji && !scalar.isASCII && scalar.value >= 0x2000 {
            return false
        }
        // Variation selectors (FE0E / FE0F) & zero-width joiner
        if scalar.value == 0xFE0E || scalar.value == 0xFE0F || scalar.value == 0x200D {
            return false
        }
        return true
    }.map(String.init).joined()
    // Développement des abréviations françaises AVANT de remplacer les tirets (préserve « p. 10–29 » → « pages 10 à 29 » — #70 / #79).
    t = developperAbreviationsPourLaVoix(t)
    // Plages de notes AVANT le remplacement des tirets cadratins/demi-cadratins : sinon « 16–19/20 » deviendrait « 16, 19 sur 20 » (#88) !
    t = t.replacingOccurrences(of: #"(?<![/\d])(\d{1,2})\s*[-–—]\s*(\d{1,2})\s*/\s*20(?![/\d])"#, with: "$1 à $2 sur 20", options: .regularExpression)
    // Notes décimales avec point anglais (« 11.5/20 ») → virgule française (« 11,5 sur 20 »)
    t = t.replacingOccurrences(of: #"(?<![/\d])(\d{1,2})\.(\d{1,2})\s*/\s*20(?![/\d])"#, with: "$1,$2 sur 20", options: .regularExpression)
    // Ratios et notes : « Question 2/8 », « 14/20 », « 11,5/20 » → « 2 sur 8 », « 14 sur 20 », « 11,5 sur 20 » (sans toucher aux dates).
    t = t.replacingOccurrences(of: #"(?<![/\d])(\d{1,3})\s*/\s*(\d{1,3})(?![/\d])"#, with: "$1 sur $2", options: .regularExpression)
    // Nettoyage anti-hallucinations TTS (#79 / #88) : pas d'ellipses nues, de puces/barres/chevrons/crochets/(?) ni de tirets ambigus.
    t = t.replacingOccurrences(of: #"\(\?\)"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"…"#, with: ".", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\.{2,}"#, with: ".", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s*[•·|]\s*"#, with: ", ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s*&\s*"#, with: " et ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"~\s*(?=\d)"#, with: "environ ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"[<>\[\]#~]"#, with: " ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"«\s*«"#, with: "«", options: .regularExpression)
    t = t.replacingOccurrences(of: #"»\s*»"#, with: "»", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s+[—–]\s+"#, with: ", ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"[—–]"#, with: ", ", options: .regularExpression)
    // Parties de plan en chiffres romains : évite que Voxtral prononce « i », « ii », « iii ».
    t = t.replacingOccurrences(of: #"(?:^|(?<=\s))III\.\s*"#, with: "Troisième partie : ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(?:^|(?<=\s))II\.\s*"#, with: "Deuxième partie : ", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(?:^|(?<=\s))I\.\s*"#, with: "Première partie : ", options: .regularExpression)
    // Barres obliques entre mots : « littérature/philosophie », « juste / presque juste » → « ou » (évite « slash » à l'oral).
    while t.range(of: #"(?<=\p{L})\s*/\s*(?=\p{L})"#, options: .regularExpression) != nil {
        t = t.replacingOccurrences(of: #"(?<=\p{L})\s*/\s*(?=\p{L})"#, with: " ou ", options: .regularExpression)
    }
    t = t.replacingOccurrences(of: #"\s+([.,])"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"([.,])\s*[.,]+"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    return t.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Développe les abréviations françaises courantes (pages, chapitres, numéros, siècles, unités,
/// notations de copie) pour que Voxtral / la voix du Mac les prononcent en toutes lettres (#70).
func developperAbreviationsPourLaVoix(_ texte: String) -> String {
    var t = texte
    let regles: [(pattern: String, replacement: String, caseInsensitive: Bool)] = [
        // Plages de pages : « p. 10–29 », « p. 2-3 », « pp. 12–15 » → « pages 10 à 29 »
        (#"\bpp?\.\s*(\d+)\s*[-–—]\s*(\d+)\b"#, "pages $1 à $2", true),
        (#"\bpp\.\s*(\d+)\b"#, "pages $1", true),
        // Page unique : « p. 1 », « p. 20 », « p. 190 » → « page 20 »
        (#"\bp\.\s*(\d+)\b"#, "page $1", true),
        // Chapitres : « Ch. 1 », « ch. 5 », « chap. 2 » → « chapitre 1 »
        (#"\b(?:chap|ch)\.\s*(\d+)\b"#, "chapitre $1", true),
        // Numéros : « n° 1 », « n°2 » → « numéro 1 »
        (#"\bn[°º]\s*(\d+)\b"#, "numéro $1", true),
        // Multiplicateurs d'annotations : « ×2 », « x2 » → « deux fois »
        (#"(?<!\p{L})[×x]\s*2\b"#, "deux fois", true),
        (#"(?<!\p{L})[×x]\s*3\b"#, "trois fois", true),
        (#"(?<!\p{L})[×x]\s*(\d+)\b"#, "$1 fois", true),
        // Exemples & locutions latines/scolaires
        (#"\bpar\s+ex\."#, "par exemple", true),
        (#"\bex\.\s*:"#, "par exemple :", true),
        (#"\bex\."#, "par exemple", true),
        (#"\bc\.-à-d\."#, "c'est-à-dire", true),
        (#"\bcf\."#, "voir", true),
        (#"\betc\."#, "et cetera", true),
        (#"\bN\.B\."#, "nota bene", true),
        (#"\bvs\.?(?!\p{L})"#, "face à", true),
        (#"\b(?:éd|ed)\.\s*(\d{4})\b"#, "édition $1", true),
        (#"\béd\."#, "édition", true),
        (#"\btrad\."#, "traduction", true),
        (#"\blitt\."#, "littéraire", true),
        (#"\bphilo\."#, "philosophique", true),
        (#"\bMme\.?(?=\s+\p{Lu})"#, "Madame", false),
        (#"\bM\.(?=\s+\p{Lu})"#, "Monsieur", false),
        // Siècles en chiffres romains (sensible à la casse)
        (#"\bXXIe\b"#, "vingt-et-unième", false),
        (#"\bXXe\b"#, "vingtième", false),
        (#"\bXIXe\b"#, "dix-neuvième", false),
        (#"\bXVIIIe\b"#, "dix-huitième", false),
        (#"\bXVIIe\b"#, "dix-septième", false),
        (#"\bXVIe\b"#, "seizième", false),
        // Jours d'annales du bac : « J1 », « J2 »
        (#"\bJ1\b"#, "jour 1", false),
        (#"\bJ2\b"#, "jour 2", false),
        // Unités : « 45 min », « 1 min », « 10 pts », « 1 pt »
        (#"\b1\s*min\b"#, "1 minute", true),
        (#"\b(\d+)\s*min\b"#, "$1 minutes", true),
        (#"\b1\s*pt\b"#, "1 point", true),
        (#"\b(\d+)\s*pts\b"#, "$1 points", true),
        // Plages de fiches : « Fiches 25-27 », « Fiches 49–51 » → « Fiches 25 à 27 »
        (#"\b(fiches?)\s*(\d+)\s*[-–—]\s*(\d+)\b"#, "$1 $2 à $3", true),
        // Plages d'années : « 1751-1772 », « 1914–1918 » → « 1751 à 1772 » (évite les syllabes parasites sur le tiret)
        (#"(?<!\d)(\d{4})\s*[-–—]\s*(\d{4})(?!\d)"#, "$1 à $2", false),
        // Sigles / anglicismes techniques qui font basculer Voxtral vers l'anglais (#87)
        (#"\bl['’]OCR\b"#, "la lecture de la copie", true),
        (#"\bOCR\b"#, "lecture de la copie", true),
        (#"\bPDF\b"#, "document", true),
        (#"\bfeedbacks?\b"#, "retour", true),
        (#"\bprompts?\b"#, "consigne", true),
        (#"\bchecklist\b"#, "liste de vérification", true),
        // Flèches : « → » / « -> » en transition orale douce
        (#"\s*(?:→|->)\s*"#, ", ", false),
        // Filet de sécurité : « p. » orphelin en fin de segment
        (#"\bp\.(?=\s|$)"#, "page", true)
    ]

    for rule in regles {
        let opts: String.CompareOptions = rule.caseInsensitive ? [.regularExpression, .caseInsensitive] : [.regularExpression]
        t = t.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: opts)
    }
    return t
}

/// Découpe un flux de texte généré en temps réel en phrases parlables dès qu'une
/// fin de phrase arrive, pour lancer la synthèse vocale sans attendre la fin
/// complète de la réponse. Ignore automatiquement la section « Sources : ».
struct DecoupeurFluxParole {
    private var tampon = ""
    private var dansLesSources = false
    private var aDejaEmis = false

    mutating func ajouter(_ delta: String) -> [String] {
        guard !dansLesSources, !delta.isEmpty else { return [] }
        tampon += delta
        return extraire(final: false)
    }

    mutating func terminer() -> [String] {
        guard !dansLesSources else {
            tampon = ""
            return []
        }
        return extraire(final: true)
    }

    private mutating func extraire(final: Bool) -> [String] {
        // Coupe dès qu'une balise [ATELIER:...], [CHOIX] ou un titre de section Sources apparaît.
        if let plageChoix = tampon.range(of: #"\[(?:CHOIX|ATELIER\s*:)"#, options: [.regularExpression, .caseInsensitive]) {
            let avant = String(tampon[..<plageChoix.lowerBound])
            tampon = ""
            dansLesSources = true
            let propre = nettoyerPourLaVoix(avant)
            if !propre.isEmpty { aDejaEmis = true }
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        // Coupe uniquement sur un vrai titre de section Sources finale — JAMAIS sur « Références : »
        // (qui désigne très souvent les auteurs/œuvres littéraires ou philosophiques au milieu de la réponse — #79).
        if let plage = tampon.range(of: #"(?:^|\n)\s*(?:#{1,6}\s*)?(?:\*\*|__)?(?:sources?(?:\s+vérifiées?)?|bibliographie|pour vérifier|voir aussi)\s*:(?:\*\*|__)?"#,
                                    options: [.regularExpression, .caseInsensitive]) {
            let avant = String(tampon[..<plage.lowerBound])
            tampon = ""
            dansLesSources = true
            let propre = nettoyerPourLaVoix(avant)
            if !propre.isEmpty { aDejaEmis = true }
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        if final {
            let reste = tampon
            tampon = ""
            let propre = nettoyerPourLaVoix(reste)
            if !propre.isEmpty { aDejaEmis = true }
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        var prets: [String] = []
        while let fin = trouverCoupure(dans: tampon, premierSegment: !aDejaEmis) {
            let morceau = String(tampon[..<fin])
            tampon = String(tampon[fin...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let propre = nettoyerPourLaVoix(morceau)
            if !propre.isEmpty {
                aDejaEmis = true
                prets.append(contentsOf: texteParlable(propre))
            }
        }
        return prets
    }

    private func trouverCoupure(dans texte: String, premierSegment: Bool) -> String.Index? {
        // Ne pas couper à l'intérieur d'une parenthèse de source ou d'un lien markdown incomplet.
        let ouverts = texte.filter { $0 == "(" }.count
        let fermes = texte.filter { $0 == ")" }.count
        if ouverts > fermes { return nil }

        // 1er segment : démarrage rapide (>= 36 car.) ; suivants : regroupement prosodique (>= 115 car.)
        // pour laisser Voxtral construire un vrai arc intonatif naturel sans hacher phrase par phrase.
        let seuilMinimum = premierSegment ? 36 : 115
        var idx = texte.startIndex
        var count = 0
        while idx < texte.endIndex {
            let ch = texte[idx]
            let next = texte.index(after: idx)
            count += 1
            if count >= seuilMinimum, ".!?…".contains(ch), next < texte.endIndex {
                let apres = texte[next]
                if apres == " " || apres == "\n" || apres == "\r" {
                    // Ne jamais couper une phrase sur le point d'une abréviation (« p. 20 », « Ch. 1 », « ex. », « J. S. Mill » — #70).
                    if ch == "." && estPointDAbreviation(dans: texte, pointIndex: idx) {
                        idx = next
                        continue
                    }
                    return next
                }
            }
            idx = next
        }
        // Saut de paragraphe (\n\n) : coupe naturelle uniquement si le tampon est assez long
        // (évite d'envoyer un mini-titre isolé de 2 mots qui fait halluciner Voxtral — #79).
        let seuilParagraphe = premierSegment ? 45 : 80
        if let para = texte.range(of: "\n\n"), texte.distance(from: texte.startIndex, to: para.lowerBound) >= seuilParagraphe {
            return para.upperBound
        }
        return nil
    }

    /// Vrai si le point à `pointIndex` termine une abréviation française (« p. », « Ch. », « ex. », « cf. », initiale…)
    /// afin d'éviter de scinder « p. 20 » entre deux segments de synthèse vocale (#70).
    private func estPointDAbreviation(dans texte: String, pointIndex: String.Index) -> Bool {
        var debut = pointIndex
        while debut > texte.startIndex {
            let prev = texte.index(before: debut)
            let c = texte[prev]
            if c.isLetter || c == "-" {
                debut = prev
            } else {
                break
            }
        }
        let mot = String(texte[debut..<pointIndex])
        guard !mot.isEmpty else { return false }
        // Initiale d'auteur (« J. », « V. », « H. », « M. ») ou abréviation d'une lettre (« p. »)
        if mot.count == 1 { return true }
        let abrevCourantes: Set<String> = [
            "pp", "ch", "chap", "ex", "cf", "éd", "ed", "trad", "litt", "philo",
            "vs", "mme", "mlle", "dr", "vol", "art", "fig", "etc", "nb", "c-à-d"
        ]
        return abrevCourantes.contains(mot.lowercased())
    }
}

/// Vérifie et normalise un segment juste avant l'envoi au modèle TTS :
/// rejette les fragments purement ponctués/vides et garantit une ponctuation finale propre
/// pour éviter que Voxtral n'improvise ou n'hallucine des mots de fin (#79).
func preparerSegmentPourTTS(_ brut: String) -> String? {
    let clean = brut.trimmingCharacters(in: .whitespacesAndNewlines)
    let alnumCount = clean.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
    guard alnumCount >= 2 else { return nil }
    if let last = clean.last, ".!?".contains(last) {
        return clean
    }
    let sansPonctuationPendante = clean.trimmingCharacters(in: CharacterSet(charactersIn: ",;:—–- "))
    guard !sansPonctuationPendante.isEmpty else { return nil }
    return sansPonctuationPendante + "."
}

/// Découpe un texte en segments parlables (≤ tailleMax caractères), en priorité
/// sur les fins de phrase, puis sur les espaces — en fusionnant les queues minuscules
/// (< 24 caractères) pour éviter les hallucinations TTS sur micro-fragments (#79).
func texteParlable(_ texte: String, tailleMax: Int = 320) -> [String] {
    let propre = nettoyerPourLaVoix(texte)
    guard propre.count > tailleMax else {
        guard let pret = preparerSegmentPourTTS(propre) else { return [] }
        return [pret]
    }
    var segments: [String] = []
    var reste = propre[propre.startIndex...]
    while reste.count > tailleMax {
        let fenetre = reste[..<reste.index(reste.startIndex, offsetBy: tailleMax)]
        if let fin = fenetre.lastIndex(where: { ".!?".contains($0) }) {
            let cut = reste.index(after: fin)
            segments.append(String(reste[..<cut]).trimmingCharacters(in: .whitespaces))
            reste = reste[cut...]
        } else if let espace = fenetre.lastIndex(of: " ") {
            let cut = reste.index(after: espace)
            segments.append(String(reste[..<cut]).trimmingCharacters(in: .whitespaces))
            reste = reste[cut...]
        } else {
            segments.append(String(reste[..<fenetre.endIndex]))
            reste = reste[fenetre.endIndex...]
        }
        reste = reste.drop(while: { $0 == " " })
    }
    if !reste.isEmpty {
        let tail = String(reste).trimmingCharacters(in: .whitespaces)
        if tail.count < 24, let last = segments.last, last.count + tail.count + 1 <= tailleMax + 40 {
            segments[segments.count - 1] = last + " " + tail
        } else {
            segments.append(tail)
        }
    }
    return segments.compactMap { preparerSegmentPourTTS($0) }
}
