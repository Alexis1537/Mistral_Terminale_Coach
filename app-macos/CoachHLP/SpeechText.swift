import Foundation

/// Nettoie un texte markdown (sortie du modèle) pour la lecture à voix haute :
/// images, liens, gras/italique, titres et puces supprimés ; chaque élément de
/// liste se termine par une virgule (pause naturelle pour la synthèse).
func nettoyerPourLaVoix(_ texte: String) -> String {
    var t = texte
    // Les sources ne se lisent pas à voix haute : URLs supprimées, parenthèses
    // « (source : …) » supprimées, et toute la section finale « Sources : … » ignorée.
    t = t.replacingOccurrences(of: #"https?://[^\s)\]]+"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\((?:sources?|références?)\s*:[^)]*\)"#, with: "", options: [.regularExpression, .caseInsensitive])
    t = t.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(\*\*|__|~~|`|\*)"#, with: "", options: .regularExpression)
    var dansLesSources = false
    let lignes = t.components(separatedBy: .newlines).compactMap { ligne -> String? in
        var l = ligne.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
        if l.range(of: #"^\s*(sources|références|bibliographie|voir aussi)\s*:"#, options: [.regularExpression, .caseInsensitive]) != nil {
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
    t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    return t.trimmingCharacters(in: .whitespacesAndNewlines)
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
