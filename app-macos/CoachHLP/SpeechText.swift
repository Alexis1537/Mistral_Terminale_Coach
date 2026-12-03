import Foundation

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

/// Nettoie un texte markdown (sortie du modèle) pour la lecture à voix haute :
/// images, liens, gras/italique, titres, puces et TOUTES les citations de sources
/// sont supprimés ; chaque élément de liste se termine par une virgule.
func nettoyerPourLaVoix(_ texte: String) -> String {
    var t = texte
    // Les blocs de choix interactifs [CHOIX]...[/CHOIX] ne se lisent jamais comme des balises brutes.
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
    var dansLesSources = false
    let lignes = t.components(separatedBy: .newlines).compactMap { ligne -> String? in
        var l = ligne.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
        if l.range(of: #"^\s*(sources?|références?|bibliographie|pour vérifier|voir aussi)\s*:?"#, options: [.regularExpression, .caseInsensitive]) != nil {
            dansLesSources = true
            return nil
        }
        if dansLesSources { return nil }
        let etaitUneListe = l.range(of: #"^\s*(?:[-*+]|\d+[.)])\s+"#, options: .regularExpression) != nil
        l = l.replacingOccurrences(of: #"^\s*(?:[-*+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        l = l.trimmingCharacters(in: .whitespaces)
        if etaitUneListe && !l.isEmpty && !".,;:!?".contains(l.last!) {
            l += ","
        }
        return l
    }
    t = lignes.joined(separator: " ")
    // Ratios et notes : « Question 2/8 », « 14/20 » → « 2 sur 8 », « 14 sur 20 » (sans toucher aux dates).
    t = t.replacingOccurrences(of: #"(?<![/\d])(\d{1,3})\s*/\s*(\d{1,3})(?![/\d])"#, with: "$1 sur $2", options: .regularExpression)
    // Barres obliques entre mots : « littérature/philosophie », « juste / presque juste » → « ou » (évite « slash » à l'oral).
    while t.range(of: #"(?<=\p{L})\s*/\s*(?=\p{L})"#, options: .regularExpression) != nil {
        t = t.replacingOccurrences(of: #"(?<=\p{L})\s*/\s*(?=\p{L})"#, with: " ou ", options: .regularExpression)
    }
    t = t.replacingOccurrences(of: #"\s+([.,])"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    return t.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Découpe un flux de texte généré en temps réel en phrases parlables dès qu'une
/// fin de phrase arrive, pour lancer la synthèse vocale sans attendre la fin
/// complète de la réponse. Ignore automatiquement la section « Sources : ».
struct DecoupeurFluxParole {
    private var tampon = ""
    private var dansLesSources = false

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
        // Coupe dès qu'un bloc [CHOIX] ou un titre de section Sources apparaît.
        if let plageChoix = tampon.range(of: #"\[CHOIX\]"#, options: [.regularExpression, .caseInsensitive]) {
            let avant = String(tampon[..<plageChoix.lowerBound])
            tampon = ""
            dansLesSources = true
            let propre = nettoyerPourLaVoix(avant)
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        // Coupe dès qu'un titre de section Sources apparaît (avec ou sans gras/markdown).
        if let plage = tampon.range(of: #"(?:^|\n)\s*(?:#{1,6}\s*)?(?:\*\*|__)?(?:sources?|références?|bibliographie|pour vérifier|voir aussi)\s*:(?:\*\*|__)?"#,
                                    options: [.regularExpression, .caseInsensitive]) {
            let avant = String(tampon[..<plage.lowerBound])
            tampon = ""
            dansLesSources = true
            let propre = nettoyerPourLaVoix(avant)
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        if final {
            let reste = tampon
            tampon = ""
            let propre = nettoyerPourLaVoix(reste)
            return propre.isEmpty ? [] : texteParlable(propre)
        }
        var prets: [String] = []
        while let fin = trouverCoupure(dans: tampon) {
            let morceau = String(tampon[..<fin])
            tampon = String(tampon[fin...]).trimmingCharacters(in: .whitespaces)
            let propre = nettoyerPourLaVoix(morceau)
            if !propre.isEmpty {
                prets.append(contentsOf: texteParlable(propre))
            }
        }
        return prets
    }

    private func trouverCoupure(dans texte: String) -> String.Index? {
        // Ne pas couper à l'intérieur d'une parenthèse de source ou d'un lien markdown incomplet.
        let ouverts = texte.filter { $0 == "(" }.count
        let fermes = texte.filter { $0 == ")" }.count
        if ouverts > fermes { return nil }

        // Fin de phrase (. ! ? …) suivie d'un espace ou retour ligne, après au moins 24 caractères.
        var idx = texte.startIndex
        var count = 0
        while idx < texte.endIndex {
            let ch = texte[idx]
            let next = texte.index(after: idx)
            count += 1
            if count >= 24, ".!?…".contains(ch), next < texte.endIndex {
                let apres = texte[next]
                if apres == " " || apres == "\n" || apres == "\r" {
                    return next
                }
            }
            idx = next
        }
        // Saut de paragraphe (\n\n) même sans ponctuation finale.
        if let para = texte.range(of: "\n\n"), texte.distance(from: texte.startIndex, to: para.lowerBound) >= 12 {
            return para.upperBound
        }
        return nil
    }
}

/// Découpe un texte en segments parlables (≤ tailleMax caractères), en priorité
/// sur les fins de phrase, puis sur les espaces — pour une lecture segmentée,
/// avec des pauses naturelles et interruptible entre deux segments.
func texteParlable(_ texte: String, tailleMax: Int = 240) -> [String] {
    let propre = nettoyerPourLaVoix(texte)
    guard propre.count > tailleMax else {
        return propre.isEmpty ? [] : [propre]
    }
    var segments: [String] = []
    var reste = propre[propre.startIndex...]
    while reste.count > tailleMax {
        let fenetre = reste[..<reste.index(reste.startIndex, offsetBy: tailleMax)]
        if let fin = fenetre.lastIndex(where: { ".!?…".contains($0) }) {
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
        segments.append(String(reste).trimmingCharacters(in: .whitespaces))
    }
    return segments.filter { !$0.isEmpty }
}
