import Foundation
import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

struct FeedbackEntry: Codable, Equatable {
    let date: Date
    let categorie: String
    let onglet: String
    let texte: String
}

enum FeedbackError: LocalizedError {
    case http(Int, String)
    case encoding

    var errorDescription: String? {
        switch self {
        case .http(let code, let detail): return "GitHub API \(code) — \(detail)"
        case .encoding: return "Impossible d'encoder le contenu du retour."
        }
    }
}

enum FeedbackService {
    static let defaultRepo = "Alexis1537/Mistral_Terminale_Coach"
    static let defaultFilePath = "FEEDBACK_CLAUDIA.md"
    static let defaultBranch = "main"
    static let categories = ["Réponses du coach", "Voix", "Interface", "Bug", "Idée"]
    /// Zones sélectionnables dans le menu déroulant de feedback (issue #52).
    static let areas = [
        "Retour général",
        "Coach & chat",
        "Voix & micro",
        "Devoir & photos",
        "Session 45 min",
        "Carnet de bord",
        "Planning",
        "Méthode",
        "Manuels & photos",
        "Ressources",
        "Réglages & mises à jour"
    ]

    /// Associe l'onglet actif à une zone par défaut pertinente dans le menu déroulant.
    static func defaultArea(forTab tabName: String) -> String {
        switch tabName {
        case "Coach": return "Coach & chat"
        case "Session": return "Session 45 min"
        case "Carnet de bord": return "Carnet de bord"
        case "Planning": return "Planning"
        case "Méthode": return "Méthode"
        case "Manuels & photos": return "Manuels & photos"
        case "Ressources": return "Ressources"
        case "Réglages": return "Réglages & mises à jour"
        default: return "Retour général"
        }
    }
    private static let localStorageKey = "coachHLP.feedbackLog"

    static func formatMarkdownEntry(_ entry: FeedbackEntry) -> String {
        let dateStr = dateHeureFormatter.string(from: entry.date)
        let propre = entry.texte.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        ### \(dateStr) — [\(entry.categorie)] (\(entry.onglet))

        \(propre)
        """
    }

    static func appendToMarkdown(existing: String?, entry: FeedbackEntry) -> String {
        let block = formatMarkdownEntry(entry)
        let base = (existing ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty {
            return "# Retours de Claudia — Coach HLP\n\n\(block)\n"
        }
        return "\(base)\n\n---\n\n\(block)\n"
    }

    static func saveLocally(_ entry: FeedbackEntry, defaults: UserDefaults = .standard) {
        var existing = loadLocal(defaults: defaults)
        existing.append(entry)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(existing) {
            defaults.set(data, forKey: localStorageKey)
        }
    }

    static func loadLocal(defaults: UserDefaults = .standard) -> [FeedbackEntry] {
        guard let data = defaults.data(forKey: localStorageKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([FeedbackEntry].self, from: data)) ?? []
    }

    static func githubIssueURL(for entry: FeedbackEntry, repo: String = defaultRepo) -> URL? {
        var comps = URLComponents(string: "https://github.com/\(repo)/issues/new")
        let title = "[Feedback Claudia — \(entry.categorie)] \(entry.onglet)"
        let body = formatMarkdownEntry(entry)
        comps?.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: body)
        ]
        return comps?.url
    }

    private struct GitHubContentResponse: Decodable {
        let sha: String
        let content: String?
    }

    private struct GitHubUpdatePayload: Encodable {
        let message: String
        let content: String
        let branch: String
        let sha: String?
    }

    /// Ajoute le retour dicté directement dans `FEEDBACK_CLAUDIA.md` sur le dépôt GitHub.
    static func submitToGitHub(
        entry: FeedbackEntry,
        token: String,
        repo: String = defaultRepo,
        filePath: String = defaultFilePath,
        branch: String = defaultBranch,
        session: URLSession = .shared
    ) async throws {
        guard let getURL = URL(string: "https://api.github.com/repos/\(repo)/contents/\(filePath)?ref=\(branch)"),
              let putURL = URL(string: "https://api.github.com/repos/\(repo)/contents/\(filePath)") else {
            throw FeedbackError.encoding
        }

        var existingText: String?
        var existingSHA: String?

        var getReq = URLRequest(url: getURL)
        getReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        getReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        getReq.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        let (getData, getResp) = try await session.data(for: getReq)
        if let http = getResp as? HTTPURLResponse {
            if http.statusCode == 200 {
                let decoded = try JSONDecoder().decode(GitHubContentResponse.self, from: getData)
                existingSHA = decoded.sha
                if let b64 = decoded.content {
                    let cleaned = b64.replacingOccurrences(of: "\n", with: "")
                    if let raw = Data(base64Encoded: cleaned) {
                        existingText = String(data: raw, encoding: .utf8)
                    }
                }
            } else if http.statusCode != 404 {
                let body = String(data: getData, encoding: .utf8) ?? ""
                throw FeedbackError.http(http.statusCode, String(body.prefix(160)))
            }
        }

        let updated = appendToMarkdown(existing: existingText, entry: entry)
        guard let updatedData = updated.data(using: .utf8) else {
            throw FeedbackError.encoding
        }

        let payload = GitHubUpdatePayload(
            message: "feedback(claudia): \(entry.categorie) (\(entry.onglet))",
            content: updatedData.base64EncodedString(),
            branch: branch,
            sha: existingSHA
        )

        var putReq = URLRequest(url: putURL)
        putReq.httpMethod = "PUT"
        putReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        putReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        putReq.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        putReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        putReq.httpBody = try JSONEncoder().encode(payload)

        let (putData, putResp) = try await session.data(for: putReq)
        guard let http = putResp as? HTTPURLResponse, (200...201).contains(http.statusCode) else {
            let code = (putResp as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: putData, encoding: .utf8) ?? ""
            throw FeedbackError.http(code, String(body.prefix(160)))
        }
    }
}

struct FeedbackSheetView: View {
    @Environment(AppStore.self) var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let ongletCourant: String

    @State private var zoneSelectionnee: String
    @State private var texte = ""
    @State private var dictationBaseText = ""
    @State private var sending = false
    @State private var statusMessage = ""
    @State private var isError = false
    @State private var lastSavedEntry: FeedbackEntry?
    @State private var recognizer = SpeechRecognizerController()

    init(ongletCourant: String) {
        self.ongletCourant = ongletCourant
        _zoneSelectionnee = State(initialValue: FeedbackService.defaultArea(forTab: ongletCourant))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.accentDark)
                Text("Donner mon avis")
                    .displayFont(15, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
                Button {
                    recognizer.stop()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AppTheme.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Fermer")
            }

            // Menu déroulant de zone concernée ou retour général
            HStack(spacing: 8) {
                Text("Zone")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppTheme.muted)
                Picker("Zone concernée", selection: $zoneSelectionnee) {
                    ForEach(FeedbackService.areas, id: \.self) { area in
                        Text(area).tag(area)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("feedbackAreaPicker")
            }

            // Boîte unifiée : saisie clavier OU dictée vocale en direct + bouton micro + envoyer
            VStack(spacing: 8) {
                ZStack(alignment: .topLeading) {
                    if texte.isEmpty {
                        Text("Écris ou dicte ce qui te gêne ou ton idée…")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.muted.opacity(0.75))
                            #if os(macOS)
                            .padding(.leading, 10)
                            .padding(.trailing, 8)
                            .padding(.top, 6)
                            #else
                            .padding(.leading, 10)
                            .padding(.trailing, 8)
                            .padding(.top, 10)
                            #endif
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $texte)
                        .font(.subheadline)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 88, maxHeight: 140)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 6)
                }

                HStack(spacing: 8) {
                    Button {
                        toggleDictation()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: recognizer.isRecording ? "stop.circle.fill" : "mic.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(recognizer.isRecording ? "Stop" : "Dicter")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(recognizer.isRecording ? AppTheme.warnSoft : AppTheme.accentSoft.opacity(0.8))
                        .foregroundColor(recognizer.isRecording ? AppTheme.warn : AppTheme.accentDark)
                        .overlay(
                            Capsule().stroke(
                                recognizer.isRecording ? AppTheme.warn.opacity(0.6) : AppTheme.accent.opacity(0.35),
                                lineWidth: 1
                            )
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(recognizer.isRecording ? "Arrêter la dictée vocale" : "Dicter ton retour au micro")
                    .accessibilityIdentifier("feedbackDictateButton")

                    if recognizer.isRecording {
                        HStack(spacing: 5) {
                            Circle().fill(AppTheme.warn).frame(width: 7, height: 7)
                            Text("Écoute…")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(AppTheme.warn)
                        }
                    }

                    Spacer()

                    Button {
                        envoyer()
                    } label: {
                        HStack(spacing: 5) {
                            if sending {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            Text(sending ? "Envoi…" : "Envoyer")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            (sending || texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                ? AppTheme.accent.opacity(0.35)
                                : AppTheme.accent
                        )
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(sending || texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("feedbackSubmitButton")
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(recognizer.isRecording ? AppTheme.warn.opacity(0.65) : AppTheme.line, lineWidth: 1.3)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !recognizer.errorMessage.isEmpty {
                Text(recognizer.errorMessage)
                    .font(.caption)
                    .foregroundColor(AppTheme.warn)
            }

            if !statusMessage.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundColor(isError ? AppTheme.warn : AppTheme.ok)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let entry = lastSavedEntry, let url = FeedbackService.githubIssueURL(for: entry) {
                        Button("GitHub") {
                            #if os(macOS)
                            NSWorkspace.shared.open(url)
                            #else
                            UIApplication.shared.open(url)
                            #endif
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.accentDark)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        #if os(macOS)
        .frame(width: 360)
        #endif
        .onChange(of: recognizer.transcript) { _, newValue in
            guard recognizer.isRecording else { return }
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            texte = dictationBaseText.isEmpty ? trimmed : "\(dictationBaseText) \(trimmed)"
        }
        .onDisappear {
            recognizer.stop()
        }
    }

    private func toggleDictation() {
        Task {
            if recognizer.isRecording {
                recognizer.stop()
                dictationBaseText = ""
            } else {
                if store.voice.state != .off {
                    store.voice.stop()
                }
                dictationBaseText = texte.trimmingCharacters(in: .whitespacesAndNewlines)
                await recognizer.start()
            }
        }
    }

    private func envoyer() {
        if recognizer.isRecording {
            recognizer.stop()
            dictationBaseText = ""
        }
        let contenu = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contenu.isEmpty else { return }

        let entry = FeedbackEntry(
            date: Date(),
            categorie: zoneSelectionnee,
            onglet: ongletCourant,
            texte: contenu
        )
        FeedbackService.saveLocally(entry)
        lastSavedEntry = entry

        guard let token = KeychainHelper.loadGitHubToken(), !token.isEmpty else {
            isError = false
            statusMessage = "Enregistré localement. Clique sur « GitHub » pour ouvrir le ticket."
            return
        }

        sending = true
        isError = false
        statusMessage = ""
        Task {
            do {
                try await FeedbackService.submitToGitHub(entry: entry, token: token)
                await MainActor.run {
                    sending = false
                    isError = false
                    texte = ""
                    statusMessage = "Merci ! Ton retour a bien été envoyé."
                }
            } catch {
                await MainActor.run {
                    sending = false
                    isError = true
                    statusMessage = "Enregistré localement (erreur GitHub : \(error.localizedDescription))."
                }
            }
        }
    }
}
