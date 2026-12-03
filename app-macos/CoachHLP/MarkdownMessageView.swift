import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Choix cliquables proposés par le Coach (A, B, C…)

struct CoachChoiceOption: Identifiable, Equatable {
    let id: String
    let badge: String
    let label: String
}

/// Sépare un éventuel bloc `[CHOIX] ... [/CHOIX]` (ou des options explicites `Option A / B` en fin de message)
/// du corps de la réponse du coach, afin de les afficher sous forme de cartes cliquables.
func separerCorpsEtChoix(_ texte: String) -> (corps: String, choix: [CoachChoiceOption]) {
    let trimmed = texte.trimmingCharacters(in: .whitespacesAndNewlines)

    // 1. Format structuré [CHOIX] ... [/CHOIX] (ou [CHOIX] non fermé pendant le streaming)
    if let startRange = trimmed.range(of: #"\[CHOIX\]"#, options: [.regularExpression, .caseInsensitive]) {
        let avant = String(trimmed[..<startRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let apresTag = String(trimmed[startRange.upperBound...])
        let contenuChoix: String
        let apresFin: String
        if let endRange = apresTag.range(of: #"\[/CHOIX\]"#, options: [.regularExpression, .caseInsensitive]) {
            contenuChoix = String(apresTag[..<endRange.lowerBound])
            apresFin = String(apresTag[endRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            contenuChoix = apresTag
            apresFin = ""
        }
        let options = parserLignesChoix(contenuChoix)
        let corpsFinal = [avant, apresFin].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return (corpsFinal, options)
    }

    // 2. Repli doux : détecte des options explicites `Option A : ...` / `A) ...` à la fin de la réponse.
    let lignes = trimmed.components(separatedBy: .newlines)
    var tailOptions: [CoachChoiceOption] = []
    var cutIndex = lignes.count
    let pattern = #"^\s*(?:[-*+•]\s*)?(?:\*\*|__)?(?:Option\s+)?([A-D])(?:\s*[:.)\-–—]|(?:\*\*|__)\s*[:.)\-–—]?)\s*(.+)$"#
    let regex = try? NSRegularExpression(pattern: pattern, options: [])

    var idx = lignes.count - 1
    while idx >= 0 {
        let raw = lignes[idx].trimmingCharacters(in: .whitespaces)
        if raw.isEmpty {
            if tailOptions.isEmpty {
                idx -= 1
                continue
            } else {
                break
            }
        }
        if let regex,
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let rLetter = Range(match.range(at: 1), in: raw),
           let rLabel = Range(match.range(at: 2), in: raw) {
            let letter = String(raw[rLetter]).uppercased()
            let label = nettoyerLibelleChoix(String(raw[rLabel]))
            if !label.isEmpty {
                tailOptions.insert(CoachChoiceOption(id: "\(letter)-\(tailOptions.count)", badge: letter, label: label), at: 0)
                cutIndex = idx
                idx -= 1
                continue
            }
        }
        break
    }

    if tailOptions.count >= 2 && tailOptions.first?.badge == "A" {
        let corps = lignes[..<cutIndex].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (corps, tailOptions)
    }

    return (trimmed, [])
}

private func parserLignesChoix(_ bloc: String) -> [CoachChoiceOption] {
    let lettres = ["A", "B", "C", "D", "E", "F"]
    var result: [CoachChoiceOption] = []
    for ligne in bloc.components(separatedBy: .newlines) {
        var l = ligne.trimmingCharacters(in: .whitespacesAndNewlines)
        l = l.replacingOccurrences(of: #"^(?:[-*+•])\s+"#, with: "", options: .regularExpression)
        guard !l.isEmpty else { continue }

        let badge: String
        let label: String
        if let pipe = l.firstIndex(of: "|") {
            let b = String(l[..<pipe]).trimmingCharacters(in: .whitespacesAndNewlines)
            let t = String(l[l.index(after: pipe)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            badge = b.isEmpty ? lettres[min(result.count, lettres.count - 1)] : String(b.prefix(2)).uppercased()
            label = nettoyerLibelleChoix(t)
        } else if let regex = try? NSRegularExpression(pattern: #"^(?:Option\s+)?([A-F])\s*[:.)\-–—]\s*(.+)$"#),
                  let match = regex.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)),
                  let rB = Range(match.range(at: 1), in: l),
                  let rL = Range(match.range(at: 2), in: l) {
            badge = String(l[rB]).uppercased()
            label = nettoyerLibelleChoix(String(l[rL]))
        } else {
            badge = lettres[min(result.count, lettres.count - 1)]
            label = nettoyerLibelleChoix(l)
        }
        if !label.isEmpty {
            result.append(CoachChoiceOption(id: "\(badge)-\(result.count)", badge: badge, label: label))
        }
    }
    return result
}

private func nettoyerLibelleChoix(_ brut: String) -> String {
    brut
        .replacingOccurrences(of: #"(\*\*|__|~~|`)"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?<!\w)\*([^*\n]+)\*(?!\w)"#, with: "$1", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Détecte si la dernière réponse du coach invite Claudia à importer/montrer des pages ou photos.
func coachDemandeImportDocument(_ texte: String) -> Bool {
    let lower = texte.lowercased()
    let indices = [
        "montre-moi les pages",
        "montre-moi la page",
        "montre-moi ton manuel",
        "montre-moi ta copie",
        "envoie-moi les photos",
        "envoie-moi la photo",
        "importe les photos",
        "importe ton devoir",
        "importe les pages",
        "photographier les pages",
        "prends en photo",
        "partage les pages"
    ]
    return indices.contains { lower.contains($0) }
}

// MARK: - Parseur Markdown léger et sans étoiles brutes

enum MarkdownBlock: Identifiable, Equatable {
    case heading(id: Int, level: Int, text: String)
    case paragraph(id: Int, text: String)
    case bulletList(id: Int, items: [String])
    case numberedList(id: Int, items: [(number: String, text: String)])
    case blockquote(id: Int, text: String)
    case divider(id: Int)

    var id: Int {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .bulletList(let id, _),
             .numberedList(let id, _),
             .blockquote(let id, _),
             .divider(let id):
            return id
        }
    }

    static func == (lhs: MarkdownBlock, rhs: MarkdownBlock) -> Bool {
        switch (lhs, rhs) {
        case (.heading(let a, let b, let c), .heading(let d, let e, let f)):
            return a == d && b == e && c == f
        case (.paragraph(let a, let b), .paragraph(let c, let d)):
            return a == c && b == d
        case (.bulletList(let a, let b), .bulletList(let c, let d)):
            return a == c && b == d
        case (.numberedList(let a, let b), .numberedList(let c, let d)):
            return a == c && b.count == d.count && zip(b, d).allSatisfy { $0.number == $1.number && $0.text == $1.text }
        case (.blockquote(let a, let b), .blockquote(let c, let d)):
            return a == c && b == d
        case (.divider(let a), .divider(let b)):
            return a == b
        default:
            return false
        }
    }
}

enum MarkdownBlockParser {
    /// Nettoie les délimiteurs incomplets en fin de flux pendant le streaming pour éviter
    /// tout scintillement d'étoiles brutes (`**`, `*`, `` ` ``).
    static func sanitizeStreamingLine(_ line: String) -> String {
        var s = line
        // Retire une éventuelle balise partielle [CHOIX en cours de frappe
        if let r = s.range(of: #"\[/?CHOI[X]?\]?$"#, options: [.regularExpression, .caseInsensitive]) {
            s = String(s[..<r.lowerBound])
        }
        // Si nombre impair de **, supprime la dernière occurrence non fermée
        let boldCount = s.components(separatedBy: "**").count - 1
        if boldCount % 2 == 1, let last = s.range(of: "**", options: .backwards) {
            s.removeSubrange(last)
        }
        // Si nombre impair de backticks, supprime le dernier
        let codeCount = s.filter { $0 == "`" }.count
        if codeCount % 2 == 1, let last = s.lastIndex(of: "`") {
            s.remove(at: last)
        }
        return s
    }

    static func parse(_ markdown: String, isStreaming: Bool = false) -> [MarkdownBlock] {
        let source = isStreaming ? sanitizeStreamingLine(markdown) : markdown
        let rawLines = source.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var nextID = 0

        var paragraphBuffer: [String] = []
        var bulletBuffer: [String] = []
        var numberedBuffer: [(number: String, text: String)] = []
        var quoteBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID, text: joined))
                nextID += 1
            }
            paragraphBuffer.removeAll()
        }

        func flushBullets() {
            guard !bulletBuffer.isEmpty else { return }
            blocks.append(.bulletList(id: nextID, items: bulletBuffer))
            nextID += 1
            bulletBuffer.removeAll()
        }

        func flushNumbered() {
            guard !numberedBuffer.isEmpty else { return }
            blocks.append(.numberedList(id: nextID, items: numberedBuffer))
            nextID += 1
            numberedBuffer.removeAll()
        }

        func flushQuote() {
            guard !quoteBuffer.isEmpty else { return }
            let joined = quoteBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.blockquote(id: nextID, text: joined))
                nextID += 1
            }
            quoteBuffer.removeAll()
        }

        func flushAll() {
            flushParagraph()
            flushBullets()
            flushNumbered()
            flushQuote()
        }

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushAll()
                continue
            }

            // Séparateur horizontal --- ou ***
            if trimmed.range(of: #"^([-*_])\1{2,}$"#, options: .regularExpression) != nil {
                flushAll()
                blocks.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            // Titre # .. ######
            if let regex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+(.+)$"#),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let rHashes = Range(match.range(at: 1), in: trimmed),
               let rTitle = Range(match.range(at: 2), in: trimmed) {
                flushAll()
                let level = trimmed[rHashes].count
                let title = String(trimmed[rTitle])
                    .replacingOccurrences(of: #"(\*\*|__)"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(id: nextID, level: level, text: title))
                nextID += 1
                continue
            }

            // Citation > ...
            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushBullets()
                flushNumbered()
                let content = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                quoteBuffer.append(content)
                continue
            }

            // Liste à puces (- , * , + , • )
            if let regex = try? NSRegularExpression(pattern: #"^(?:[-*+•])\s+(.+)$"#),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let rItem = Range(match.range(at: 1), in: trimmed) {
                flushParagraph()
                flushNumbered()
                flushQuote()
                bulletBuffer.append(String(trimmed[rItem]))
                continue
            }

            // Liste numérotée (1. , 2) )
            if let regex = try? NSRegularExpression(pattern: #"^(\d+)[.)]\s+(.+)$"#),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let rNum = Range(match.range(at: 1), in: trimmed),
               let rItem = Range(match.range(at: 2), in: trimmed) {
                flushParagraph()
                flushBullets()
                flushQuote()
                numberedBuffer.append((number: String(trimmed[rNum]), text: String(trimmed[rItem])))
                continue
            }

            // Paragraphe normal
            flushBullets()
            flushNumbered()
            flushQuote()
            paragraphBuffer.append(trimmed)
        }

        flushAll()
        return blocks
    }

    /// Convertit un segment inline Markdown en `AttributedString` propre, sans jamais
    /// laisser d'étoiles `**` ou `*` brutes visibles même si le markdown est mal équilibré.
    static func inlineAttributed(_ text: String) -> AttributedString {
        let cleaned = sanitizeStreamingLine(text)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let attr = try? AttributedString(markdown: cleaned, options: options) {
            return attr
        }
        return AttributedString(stripMarkdownForPlainText(cleaned))
    }
}

// MARK: - Vue éditoriale SwiftUI pour les réponses du Coach

struct MarkdownMessageView: View {
    let text: String
    let confort: Bool
    let isStreaming: Bool

    private var bodySize: CGFloat { confort ? 19 : 16.5 }

    var body: some View {
        let blocks = MarkdownBlockParser.parse(text, isStreaming: isStreaming)
        VStack(alignment: .leading, spacing: confort ? 12 : 9) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let title):
                    sectionHeadingView(title: title, level: level)

                case .paragraph(_, let content):
                    Text(MarkdownBlockParser.inlineAttributed(content))
                        .font(confort ? confortFont : appBodyFont(size: bodySize))
                        .foregroundColor(AppTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                case .bulletList(_, let items):
                    VStack(alignment: .leading, spacing: confort ? 8 : 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Circle()
                                    .fill(AppTheme.accent)
                                    .frame(width: 6, height: 6)
                                    .offset(y: -2)
                                Text(MarkdownBlockParser.inlineAttributed(item))
                                    .font(confort ? confortFont : appBodyFont(size: bodySize))
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.leading, 4)

                case .numberedList(_, let items):
                    VStack(alignment: .leading, spacing: confort ? 8 : 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(item.number).")
                                    .font(.system(size: bodySize - 1, weight: .bold, design: .rounded))
                                    .foregroundColor(AppTheme.accentDark)
                                    .frame(minWidth: 20, alignment: .trailing)
                                Text(MarkdownBlockParser.inlineAttributed(item.text))
                                    .font(confort ? confortFont : appBodyFont(size: bodySize))
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                case .blockquote(_, let content):
                    HStack(alignment: .top, spacing: 10) {
                        Capsule()
                            .fill(AppTheme.accent)
                            .frame(width: 3.5)
                        Text(MarkdownBlockParser.inlineAttributed(content))
                            .font(confort ? confortFont : appBodyFont(size: bodySize - 0.5))
                            .foregroundColor(AppTheme.ink.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.accentSoft.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                case .divider:
                    Divider()
                        .overlay(AppTheme.line)
                        .padding(.vertical, 2)
                }
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func sectionHeadingView(title: String, level: Int) -> some View {
        let lower = title.lowercased()
        let isPositive = lower.contains("fonctionne") || lower.contains("points forts") || lower.contains("réussi")
        let isAnnotations = lower.contains("annotation") || lower.contains("professeur") || lower.contains("remarque")
        let isPriority = lower.contains("priorité") || lower.contains("action") || lower.contains("prochaine")

        if isPositive || isAnnotations || isPriority {
            let tint: Color = isPositive ? AppTheme.ok : AppTheme.accentDark
            let bg: Color = isPositive ? AppTheme.ok.opacity(0.11) : AppTheme.accentSoft.opacity(0.75)
            let icon: String = isPositive ? "checkmark.circle.fill" : (isAnnotations ? "pencil.and.outline" : "flag.fill")
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(tint)
                Text(title)
                    .displayFont(bodySize + 0.5, .bold)
                    .foregroundColor(tint)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(bg)
            .clipShape(Capsule())
            .padding(.top, 6)
        } else {
            Text(title)
                .displayFont(level <= 2 ? bodySize + 2.5 : bodySize + 1, .bold)
                .foregroundColor(AppTheme.ink)
                .padding(.top, 4)
        }
    }
}

// MARK: - Cartes de choix cliquables (A, B, C…)

struct CoachChoiceCardsView: View {
    let options: [CoachChoiceOption]
    let disabled: Bool
    let onSelect: (CoachChoiceOption) -> Void

    @State private var hoveredID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choisis une piste pour continuer")
                .font(.caption.weight(.semibold))
                .foregroundColor(AppTheme.muted)
                .padding(.leading, 2)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 240), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(options) { option in
                    let isHovered = hoveredID == option.id
                    Button {
                        onSelect(option)
                    } label: {
                        HStack(alignment: .center, spacing: 11) {
                            Text(option.badge)
                                .displayFont(14, .bold)
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                                .background(AppTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                            Text(option.label)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundColor(AppTheme.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 4)

                            Image(systemName: "arrow.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(isHovered ? AppTheme.accentDark : AppTheme.muted)
                                .offset(x: isHovered ? 3 : 0)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isHovered ? AppTheme.accentSoft.opacity(0.68) : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(
                                    isHovered
                                        ? AnyShapeStyle(LinearGradient(colors: [AppTheme.accent, Color(hex: 0xec4899)], startPoint: .leading, endPoint: .trailing))
                                        : AnyShapeStyle(AppTheme.line),
                                    lineWidth: isHovered ? 1.5 : 1
                                )
                        )
                        .shadow(color: AppTheme.accentDark.opacity(isHovered ? 0.16 : 0.05), radius: isHovered ? 10 : 4, y: isHovered ? 4 : 2)
                        .offset(y: isHovered ? -2 : 0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.74), value: isHovered)
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .onHover { inside in
                        let wasHovered = (hoveredID == option.id)
                        hoveredID = inside ? option.id : nil
                        #if os(macOS)
                        if inside && !wasHovered {
                            NSCursor.pointingHand.push()
                        } else if !inside && wasHovered {
                            NSCursor.pop()
                        }
                        #endif
                    }
                    .onDisappear {
                        #if os(macOS)
                        if hoveredID == option.id {
                            hoveredID = nil
                            NSCursor.pop()
                        }
                        #endif
                    }
                    .accessibilityIdentifier("coachChoice_\(option.badge)")
                }
            }
        }
        .padding(.top, 4)
    }
}
