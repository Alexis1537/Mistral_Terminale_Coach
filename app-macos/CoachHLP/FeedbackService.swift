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

    @State private var categorie = FeedbackService.categories[0]
    @State private var texte = ""
    @State private var sending = false
    @State private var statusMessage = ""
    @State private var isError = false
    @State private var lastSavedEntry: FeedbackEntry?
    @State private var recognizer = SpeechRecognizerController()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Donner mon avis sur l'app", systemImage: "megaphone.fill")
                    .displayFont(18, .bold)
                Spacer()
                Button("Fermer") {
                    recognizer.stop()
                    dismiss()
                }
                .secondaryButton()
            }

            Text("Dicte ou écris ce qui te gêne ou ce que tu aimerais améliorer. Ton retour est enregistré dans le fichier FEEDBACK_CLAUDIA.md du dépôt GitHub.")
                .font(.footnote)
                .foregroundColor(AppTheme.muted)

            Picker("Sujet", selection: $categorie) {
                ForEach(FeedbackService.categories, id: \.self) { cat in
                    Text(cat).tag(cat)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                Button {
                    Task {
                        if recognizer.isRecording {
                            recognizer.stop()
                            let dictee = recognizer.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !dictee.isEmpty {
                                texte = texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? dictee
                                    : "\(texte.trimmingCharacters(in: .whitespacesAndNewlines)) \(dictee)"
                            }
                        } else {
                            if store.voice.state != .off {
                                store.voice.stop()
                            }
                            await recognizer.start()
                        }
                    }
                } label: {
                    Label(
                        recognizer.isRecording ? "Arrêter la dictée" : "Dicter mon avis",
                        systemImage: recognizer.isRecording ? "stop.circle.fill" : "mic.fill"
                    )
                }
                .secondaryButton(recognizer.isRecording ? AppTheme.warn : AppTheme.accent)
                .accessibilityIdentifier("feedbackDictateButton")

                if recognizer.isRecording {
                    HStack(spacing: 6) {
                        Circle().fill(AppTheme.warn).frame(width: 8, height: 8)
                        Text(recognizer.transcript.isEmpty ? "Écoute en cours…" : "« \(recognizer.transcript) »")
                            .font(.footnote)
                            .foregroundColor(AppTheme.warn)
                            .lineLimit(2)
                    }
                }
            }

            if !recognizer.errorMessage.isEmpty {
                Text(recognizer.errorMessage)
                    .font(.footnote)
                    .foregroundColor(AppTheme.warn)
            }

            ZStack(alignment: .topLeading) {
                if texte.isEmpty {
                    Text("Ex. « Le coach m'a coupée trop vite pendant le quiz… »")
                        .font(.body)
                        .foregroundColor(AppTheme.muted.opacity(0.75))
                        .padding(10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $texte)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 110, maxHeight: 180)
                    .padding(6)
            }
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.line, lineWidth: 1.5))
            .cornerRadius(12)

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundColor(isError ? AppTheme.warn : AppTheme.ok)
            }

            HStack(spacing: 10) {
                Button {
                    envoyer()
                } label: {
                    HStack(spacing: 6) {
                        if sending { ProgressView().controlSize(.small) }
                        Text(sending ? "Envoi…" : "Envoyer le retour")
                    }
                }
                .primaryButton()
                .disabled(sending || texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("feedbackSubmitButton")

                if let entry = lastSavedEntry, let url = FeedbackService.githubIssueURL(for: entry) {
                    Button("Ouvrir sur GitHub") {
                        #if os(macOS)
                        NSWorkspace.shared.open(url)
                        #else
                        UIApplication.shared.open(url)
                        #endif
                    }
                    .secondaryButton()
                }
                Spacer()
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 360)
        #endif
        .onDisappear {
            recognizer.stop()
        }
    }

    private func envoyer() {
        if recognizer.isRecording {
            recognizer.stop()
        }
        let contenu = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contenu.isEmpty else { return }

        let entry = FeedbackEntry(
            date: Date(),
            categorie: categorie,
            onglet: ongletCourant,
            texte: contenu
        )
        FeedbackService.saveLocally(entry)
        lastSavedEntry = entry

        guard let token = KeychainHelper.loadGitHubToken(), !token.isEmpty else {
            isError = false
            statusMessage = "Retour enregistré localement. Ajoute un jeton GitHub dans Réglages pour l'écrire directement dans FEEDBACK_CLAUDIA.md, ou clique sur « Ouvrir sur GitHub »."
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
                    statusMessage = "Merci ! Ton retour a bien été ajouté à FEEDBACK_CLAUDIA.md sur GitHub."
                }
            } catch {
                await MainActor.run {
                    sending = false
                    isError = true
                    statusMessage = "Enregistré localement, mais l'envoi GitHub a échoué : \(error.localizedDescription)"
                }
            }
        }
    }
}
