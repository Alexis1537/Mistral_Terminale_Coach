import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

func fmtTime(_ seconds: Int) -> String {
    String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

func copyToClipboard(_ text: String) {
    #if os(macOS)
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    #else
    UIPasteboard.general.string = text
    #endif
}

func openLeChat() {
    guard let url = URL(string: "https://chat.mistral.ai") else { return }
    #if os(macOS)
    NSWorkspace.shared.open(url)
    #else
    UIApplication.shared.open(url)
    #endif
}

func maskKey(_ key: String) -> String {
    guard !key.isEmpty else { return "(vide)" }
    let head = String(key.prefix(7))
    let tail = String(key.suffix(4))
    return "\(head)…\(tail)"
}

let heureFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f
}()

func dateFromHeure(_ s: String) -> Date {
    heureFormatter.date(from: s) ?? Date()
}

func heureString(_ d: Date) -> String {
    heureFormatter.string(from: d)
}

let dateHeureFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.dateStyle = .medium
    f.timeStyle = .short
    return f
}()

/// Formate une réponse du coach pour l'export en Markdown (.md) ou texte brut (.txt),
/// en retirant les balises techniques `[CHOIX]` et en incluant les éventuelles sources vérifiées.
func formatCoachAnswerForExport(_ message: ChatMessage, asMarkdown: Bool) -> String {
    let sansChoix = separerCorpsEtChoix(message.text).corps
    let corps: String
    if asMarkdown {
        corps = sansChoix.trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
        corps = stripMarkdownForPlainText(sansChoix)
    }
    guard !message.sources.isEmpty else { return corps + "\n" }
    let entete = asMarkdown ? "\n\n## Sources vérifiées\n" : "\n\nSources vérifiées :\n"
    let lignes = message.sources.map { ref -> String in
        if asMarkdown {
            return "- **\(ref.title)** (\(ref.sessionLabel)) — \(ref.url)\n  > \(ref.excerpt)"
        } else {
            return "- \(ref.title) (\(ref.sessionLabel)) : \(ref.url)\n  « \(ref.excerpt) »"
        }
    }.joined(separator: "\n")
    return corps + entete + lignes + "\n"
}

/// Formate une réponse du coach pour le bouton « Copier » : texte propre sans étoiles brutes
/// ni balises `[CHOIX]`, prêt à être collé dans un document de travail.
func formatCoachAnswerForCopy(_ message: ChatMessage) -> String {
    let sansSources = separerCorpsEtSources(message.text).corps
    let sansChoix = separerCorpsEtChoix(sansSources).corps
    let sansAtelier = separerCorpsEtAtelier(sansChoix).corps
    return stripMarkdownForPlainText(sansAtelier)
}

/// Formate toute la conversation du coach pour l'export en Markdown (.md) ou texte brut (.txt).
func formatConversationForExport(
    _ messages: [ChatMessage],
    asMarkdown: Bool,
    title: String? = nil,
    date: Date? = nil
) -> String {
    var sections: [String] = []
    let headerTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        ? title!.trimmingCharacters(in: .whitespacesAndNewlines)
        : "Conversation Coach HLP"
    if asMarkdown {
        var header = "# \(headerTitle)"
        if let date {
            header += "\n\n_\(dateHeureFormatter.string(from: date))_"
        }
        sections.append(header)
    } else {
        var header = headerTitle
        if let date {
            header += " (\(dateHeureFormatter.string(from: date)))"
        }
        sections.append(header)
    }
    for msg in messages {
        let auteur = msg.role == .user ? "Élève" : "Coach HLP"
        let sansChoix = msg.role == .assistant ? separerCorpsEtChoix(msg.text).corps : msg.text
        let corps = asMarkdown
            ? sansChoix.trimmingCharacters(in: .whitespacesAndNewlines)
            : stripMarkdownForPlainText(sansChoix)
        var bloc = asMarkdown ? "## \(auteur)\n\n\(corps)" : "\(auteur) :\n\(corps)"
        if msg.role == .assistant && !msg.sources.isEmpty {
            let refs = msg.sources.map { "- \($0.title) (\($0.sessionLabel)) : \($0.url)" }.joined(separator: "\n")
            bloc += asMarkdown ? "\n\n### Sources vérifiées\n\(refs)" : "\n\nSources vérifiées :\n\(refs)"
        }
        sections.append(bloc)
    }
    return sections.joined(separator: "\n\n") + "\n"
}

/// Convertit un texte Markdown en texte brut lisible (conserve les retours à la ligne et puces).
func stripMarkdownForPlainText(_ markdown: String) -> String {
    var t = markdown
    t = t.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\[([^\]]+)\]\(([^)]*)\)"#, with: "$1 ($2)", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(\*\*|__|~~|`)"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"(?<!\w)\*([^*\n]+)\*(?!\w)"#, with: "$1", options: .regularExpression)
    let lignes = t.components(separatedBy: .newlines).map { ligne in
        ligne.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
    }
    return lignes.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}
