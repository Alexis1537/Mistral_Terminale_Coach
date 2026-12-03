import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct CoachView: View {
    @Environment(AppStore.self) var store: AppStore
    @State private var input = ""
    @State private var copied = false
    @State private var attachedPages: [PackagedPage] = []
    @State private var activeMode: CoachComposerMode? = nil
    @State private var isProcessingPages = false
    @State private var processingMessage = ""
    @State private var warningMessage = ""
    @State private var exportStatus = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                CatMascotView(size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Coach HLP").displayFont(19, .bold)
                    Text("Pose une question, parle au micro ou importe les photos de ton devoir corrigé : Mistral lit tes pages et les annotations de ton professeur.")
                        .font(.footnote)
                        .foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if store.chat.isEmpty {
                                emptyWelcomeState
                            }
                            ForEach(store.chat) { message in
                                messageBubble(message)
                            }
                            if store.chatSending {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Le coach réfléchit…")
                                        .foregroundColor(AppTheme.muted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                            if !store.chatError.isEmpty {
                                Text(store.chatError)
                                    .foregroundColor(AppTheme.warn)
                                    .font(.footnote)
                                    .padding(12)
                                    .background(AppTheme.warnSoft)
                                    .cornerRadius(14)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("chatBottom")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                    .frame(minHeight: 300, maxHeight: 490)
                    .onAppear {
                        proxy.scrollTo("chatBottom", anchor: .bottom)
                    }
                    .onChange(of: store.chat.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("chatBottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: store.chat.last?.text.count) { _, _ in
                        proxy.scrollTo("chatBottom", anchor: .bottom)
                    }
                    .onChange(of: store.chatSending) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("chatBottom", anchor: .bottom)
                        }
                    }
                }

                // Boîte d'interaction unifiée (style 21st.dev @jahed/ai-prompt-box adapté StudyBloom)
                CoachPromptBox(
                    input: $input,
                    attachedPages: $attachedPages,
                    activeMode: $activeMode,
                    isBusy: store.chatSending || isProcessingPages,
                    processingMessage: processingMessage,
                    warningMessage: warningMessage,
                    voiceState: store.voice.state,
                    liveTranscript: store.voice.liveTranscript,
                    onAddPhotosItems: { items in
                        importPhotosItems(items)
                    },
                    onImportFiles: {
                        #if os(macOS)
                        importFilesPanel()
                        #endif
                    },
                    onDropURLs: { urls in
                        importFileURLs(urls)
                    },
                    onSubmit: {
                        submitComposer()
                    },
                    onToggleVoice: {
                        store.voice.toggle(store)
                    },
                    onCommitVoice: {
                        store.voice.commitCurrentUtterance()
                    },
                    onInterruptSpeech: {
                        store.speech.stop()
                    }
                )

                if !exportStatus.isEmpty {
                    Text(exportStatus).font(.footnote).foregroundColor(AppTheme.ok)
                }
                if !store.voice.voiceError.isEmpty {
                    Text(store.voice.voiceError).font(.footnote).foregroundColor(AppTheme.warn)
                }
                if !store.speech.recognizer.errorMessage.isEmpty {
                    Text(store.speech.recognizer.errorMessage).font(.footnote).foregroundColor(AppTheme.warn)
                }

                if !store.lastPromptForCopy.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Prompt à copier dans Le Chat").displayFont(17, .bold)
                        Text("Aucune clé API enregistrée : copie ce texte dans ton projet « Coach HLP » sur Le Chat (prompt système épinglé, voir PROMPT_SYSTEME.md).")
                            .font(.footnote)
                            .foregroundColor(AppTheme.muted)
                        Text(store.lastPromptForCopy)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 160)
                            .background(Color(hex: 0xfaf9f5))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
                            .cornerRadius(10)
                        HStack {
                            Button(copied ? "Copié !" : "Copier") {
                                copyToClipboard(store.lastPromptForCopy)
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                            }
                            .secondaryButton()
                            Button("Ouvrir Le Chat") { openLeChat() }.secondaryButton()
                        }
                    }
                    .padding(16)
                    .background(AppTheme.card)
                    .cornerRadius(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.line, lineWidth: 1))
                    .padding(.top, 12)
                }
            }
            .card()
        }
    }

    // MARK: - Accueil quand le fil est vide

    private var emptyWelcomeState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bonjour ! Je suis ton coach HLP — un assistant IA, pas un humain.\nAujourd'hui, on travaille quoi en 45 minutes ?")
                .padding(14)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.line, lineWidth: 1))
                .cornerRadius(16)

            HStack(spacing: 8) {
                quickStarterChip("Analyser un devoir corrigé", icon: "doc.text.magnifyingglass") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        activeMode = .devoir
                    }
                }
                quickStarterChip("Fais-moi un quiz", icon: "brain.head.profile") {
                    if let quizPrompt = CHIPS.first(where: { $0.0 == "quiz" })?.1 {
                        store.sendChat(quizPrompt, instructionSysteme: true)
                    }
                }
                quickStarterChip("Où j'en suis ?", icon: "chart.line.uptrend.xyaxis") {
                    if let notesPrompt = CHIPS.first(where: { $0.0 == "notes" })?.1 {
                        store.sendChat(notesPrompt, instructionSysteme: true)
                    }
                }
            }
        }
    }

    private func quickStarterChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(AppTheme.accentSoft.opacity(0.75))
                .foregroundColor(AppTheme.accentDark)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(store.chatSending || isProcessingPages)
    }

    // MARK: - Import multi-pages (Photos iPhone / Fichiers / PDF / Glisser-déposer)

    private func importPhotosItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        warningMessage = ""
        isProcessingPages = true
        processingMessage = "Import de \(items.count) photo\(items.count > 1 ? "s" : "")…"
        let existingCount = attachedPages.count

        Task {
            var newPages: [PackagedPage] = []
            for (idx, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let label = "Photo \(existingCount + idx + 1)"
                    let extracted = await Task.detached(priority: .userInitiated) {
                        DocumentPackager.extractPages(from: data, label: label)
                    }.value
                    newPages.append(contentsOf: extracted)
                }
            }
            await MainActor.run {
                isProcessingPages = false
                processingMessage = ""
                if newPages.isEmpty {
                    warningMessage = "Impossible de lire les photos sélectionnées."
                } else {
                    attachedPages.append(contentsOf: newPages)
                    if activeMode == nil {
                        activeMode = .devoir
                    }
                }
            }
        }
    }

    #if os(macOS)
    private func importFilesPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choisis une ou plusieurs photos ou un PDF de ton devoir."
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            importFileURLs(panel.urls)
        }
    }
    #endif

    private func importFileURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        warningMessage = ""
        isProcessingPages = true
        processingMessage = "Préparation des fichiers…"

        Task {
            var newPages: [PackagedPage] = []
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    let name = url.deletingPathExtension().lastPathComponent
                    let extracted = await Task.detached(priority: .userInitiated) {
                        DocumentPackager.extractPages(from: data, label: name)
                    }.value
                    newPages.append(contentsOf: extracted)
                }
            }
            await MainActor.run {
                isProcessingPages = false
                processingMessage = ""
                if newPages.isEmpty {
                    warningMessage = "Aucun document image ou PDF exploitable trouvé."
                } else {
                    attachedPages.append(contentsOf: newPages)
                    if activeMode == nil {
                        activeMode = .devoir
                    }
                }
            }
        }
    }

    // MARK: - Envoi unifié (message texte / mode rapide / devoir multi-pages)

    private func submitComposer() {
        guard !isProcessingPages, !store.chatSending else { return }
        warningMessage = ""
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Cas 1 : au moins une page jointe → empaquetage PDF unique + Mistral OCR + Vision manuscrit
        if !attachedPages.isEmpty {
            let pagesToProcess = attachedPages
            let note = trimmed
            isProcessingPages = true
            processingMessage = "Assemblage de \(pagesToProcess.count) page\(pagesToProcess.count > 1 ? "s" : "") en un document…"

            Task {
                let packaged = await Task.detached(priority: .userInitiated) {
                    DocumentPackager.package(pages: pagesToProcess)
                }.value

                guard let packaged else {
                    await MainActor.run {
                        isProcessingPages = false
                        processingMessage = ""
                        warningMessage = "Impossible d'assembler les pages en document PDF."
                    }
                    return
                }

                let key = APIMode.override != nil ? nil : KeychainHelper.load()
                let ocrResult = await OCRService.extractDocument(
                    packaged,
                    mode: store.settings.ocr,
                    apiKey: key,
                    visionModel: store.settings.model,
                    analyzeHandwriting: true
                ) { step in
                    await MainActor.run {
                        processingMessage = step
                    }
                }

                await MainActor.run {
                    isProcessingPages = false
                    processingMessage = ""
                    if !ocrResult.hasContent {
                        warningMessage = ocrResult.warning ?? "Aucun texte n'a pu être lu sur ces pages. Vérifie la netteté des photos."
                        return
                    }
                    if let warn = ocrResult.warning {
                        warningMessage = warn
                    }
                    input = ""
                    attachedPages = []
                    activeMode = nil
                    store.sendHomework(userNote: note, ocrResult: ocrResult)
                }
            }
            return
        }

        // Cas 2 : mode rapide sans page jointe
        if let mode = activeMode {
            switch mode {
            case .quiz:
                let prompt: String
                if trimmed.isEmpty {
                    prompt = CHIPS.first(where: { $0.0 == "quiz" })?.1 ?? "Fais-moi un quiz HLP en 8 questions courtes, une par une."
                } else {
                    prompt = "Mode quiz sur « \(trimmed) » : pose-moi des questions courtes une par une, évalue le fond sans me pénaliser sur la forme, corrige en 2 phrases max et donne mon score à la fin."
                }
                input = ""
                activeMode = nil
                store.sendChat(prompt, instructionSysteme: trimmed.isEmpty)
                return

            case .plan:
                guard !trimmed.isEmpty else { return }
                let prompt = "Vérifie mon plan et ma problématique ligne par ligne (sans rédiger à ma place) :\n\n\(trimmed)"
                input = ""
                activeMode = nil
                store.sendChat(prompt)
                return

            case .devoir:
                guard !trimmed.isEmpty else { return }
                input = ""
                activeMode = nil
                store.sendChat("Analyse ce devoir corrigé d'HLP (résumé court d'abord, points forts, 2–3 priorités et 1 action concrète) :\n\n\(trimmed)")
                return
            }
        }

        // Cas 3 : message texte standard
        guard !trimmed.isEmpty else { return }
        input = ""
        store.sendChat(trimmed)
    }

    // MARK: - Export & Bulles

    func exporterTexte(_ contenu: String, nomParDefaut: String, asMarkdown: Bool) {
        #if os(macOS)
        let panel = NSSavePanel()
        let mdType = UTType(filenameExtension: "md") ?? .plainText
        panel.allowedContentTypes = asMarkdown ? [mdType, .plainText] : [.plainText]
        panel.nameFieldStringValue = nomParDefaut
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try contenu.write(to: url, atomically: true, encoding: .utf8)
                exportStatus = "Exporté : \(url.lastPathComponent)"
            } catch {
                exportStatus = "Erreur d'export : \(error.localizedDescription)"
            }
        }
        #else
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent(nomParDefaut)
        do {
            try contenu.write(to: url, atomically: true, encoding: .utf8)
            exportStatus = "Exporté dans Documents : \(nomParDefaut)"
        } catch {
            exportStatus = "Erreur d'export : \(error.localizedDescription)"
        }
        #endif
    }

    func messageBubble(_ message: ChatMessage) -> some View {
        let parsed = message.role == .assistant
            ? separerCorpsEtSources(message.text)
            : (corps: message.text, sources: [InlineSourceItem]())
        let displayText = parsed.corps.isEmpty ? message.text : parsed.corps
        let hasSources = message.role == .assistant && (!message.sources.isEmpty || !parsed.sources.isEmpty)

        return HStack {
            if message.role == .user { Spacer() }
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(displayText)
                        .textSelection(.enabled)
                    if hasSources {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Sources")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(AppTheme.muted)
                            ForEach(message.sources) { ref in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("•").font(.caption).foregroundColor(AppTheme.muted)
                                    if let url = URL(string: ref.url) {
                                        Link("\(ref.title) (\(ref.sessionLabel))", destination: url)
                                            .font(.caption)
                                    } else {
                                        Text("\(ref.title) (\(ref.sessionLabel))")
                                            .font(.caption)
                                            .foregroundColor(AppTheme.muted)
                                    }
                                }
                            }
                            ForEach(parsed.sources) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("•").font(.caption).foregroundColor(AppTheme.muted)
                                    if let url = item.url {
                                        Link(item.label, destination: url)
                                            .font(.caption)
                                    } else {
                                        Text(item.label)
                                            .font(.caption)
                                            .foregroundColor(AppTheme.muted)
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.accentSoft.opacity(0.45))
                        .cornerRadius(8)
                    }
                }
                .padding(12)
                .background(message.role == .user ? AppTheme.accent : Color.white)
                .foregroundColor(message.role == .user ? .white : AppTheme.ink)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(message.role == .user ? Color.clear : AppTheme.line, lineWidth: 1)
                )
                .cornerRadius(14)
                .frame(maxWidth: 560, alignment: message.role == .user ? .trailing : .leading)
                if message.role == .assistant {
                    HStack(spacing: 8) {
                        Button(store.speech.isSpeaking ? "Arrêter la lecture" : "Lire à voix haute") {
                            if store.speech.isSpeaking {
                                store.speech.stop()
                            } else {
                                store.speech.speak(message.text, settings: store.settings, apiKey: KeychainHelper.load())
                            }
                        }
                        .secondaryButton()

                        Button("Plus de détails") {
                            store.sendChat("Peux-tu aller plus dans le détail sur ta réponse précédente ?")
                        }
                        .secondaryButton()
                        .disabled(store.chatSending)
                        .accessibilityIdentifier("coachMoreDetail")

                        Menu("Exporter") {
                            Button("Réponse en Markdown (.md)") {
                                exporterTexte(
                                    formatCoachAnswerForExport(message, asMarkdown: true),
                                    nomParDefaut: "reponse-coach-hlp.md",
                                    asMarkdown: true
                                )
                            }
                            Button("Réponse en texte (.txt)") {
                                exporterTexte(
                                    formatCoachAnswerForExport(message, asMarkdown: false),
                                    nomParDefaut: "reponse-coach-hlp.txt",
                                    asMarkdown: false
                                )
                            }
                            Divider()
                            Button("Toute la conversation (.md)") {
                                exporterTexte(
                                    formatConversationForExport(store.chat, asMarkdown: true),
                                    nomParDefaut: "conversation-coach-hlp.md",
                                    asMarkdown: true
                                )
                            }
                            Button("Toute la conversation (.txt)") {
                                exporterTexte(
                                    formatConversationForExport(store.chat, asMarkdown: false),
                                    nomParDefaut: "conversation-coach-hlp.txt",
                                    asMarkdown: false
                                )
                            }
                        }
                        .secondaryButton()
                        .accessibilityIdentifier("coachExportMenu")
                    }
                }
            }
            if message.role == .assistant { Spacer() }
        }
    }
}
