import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct CoachView: View {
    @Environment(AppStore.self) var store: AppStore
    @State private var input = ""
    @State private var copiedPrompt = false
    @State private var copiedMessageID: UUID?
    @State private var activeMode: CoachComposerMode? = nil
    @State private var exportStatus = ""
    @State private var showClearConfirm = false
    @State private var pausedVoiceForPicker = false
    @State private var dictationBaseText = ""

    private var highlightUploadHint: Bool {
        guard store.pendingHomeworkPages.isEmpty,
              let last = store.chat.last,
              last.role == .assistant else { return false }
        return coachDemandeImportDocument(last.text)
    }

    var body: some View {
        @Bindable var bindableStore = store
        VStack(spacing: 0) {
            slimHeaderBar

            // Fil de conversation pleine hauteur (colonne de lecture confortable centrée)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if store.chat.isEmpty {
                            emptyWelcomeState
                        }
                        ForEach(store.chat) { message in
                            let isLatestAssistant = message.id == store.chat.last?.id && message.role == .assistant
                            messageBubble(message, isLatestAssistant: isLatestAssistant)
                        }
                        if store.isProcessingHomework && !store.homeworkProcessingMessage.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(store.homeworkProcessingMessage)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppTheme.accentDark)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(AppTheme.accentSoft.opacity(0.75))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else if store.chatSending && store.chat.last?.role != .assistant {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Le coach réfléchit…")
                                    .font(.subheadline)
                                    .foregroundColor(AppTheme.muted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        if !store.chatError.isEmpty {
                            Text(store.chatError)
                                .foregroundColor(AppTheme.warn)
                                .font(.footnote)
                                .padding(12)
                                .background(AppTheme.warnSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        Color.clear
                            .frame(height: 8)
                            .id("chatBottom")
                    }
                    .frame(maxWidth: 780, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            // Dock inférieur fixe : boîte d'interaction unifiée
            VStack(alignment: .leading, spacing: 8) {
                if !store.lastPromptForCopy.isEmpty {
                    noKeyFallbackBanner
                }

                CoachPromptBox(
                    input: $input,
                    attachedPages: $bindableStore.pendingHomeworkPages,
                    activeMode: $activeMode,
                    isBusy: store.chatSending || store.isProcessingHomework,
                    processingMessage: store.homeworkProcessingMessage,
                    warningMessage: store.homeworkWarningMessage,
                    voiceState: store.voice.state,
                    liveTranscript: store.voice.liveTranscript,
                    isDictating: store.speech.recognizer.isRecording,
                    dictationTranscript: store.speech.recognizer.transcript,
                    highlightUpload: highlightUploadHint,
                    onPickerOpening: {
                        if store.voice.state != .off {
                            pausedVoiceForPicker = true
                            store.voice.suspendForExternalSend()
                        }
                    },
                    onPickerClosed: {
                        if pausedVoiceForPicker {
                            pausedVoiceForPicker = false
                            store.voice.resumeAfterExternalSend()
                        }
                    },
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
                    onToggleDictation: {
                        toggleQuickDictation()
                    },
                    onCommitVoice: {
                        store.voice.commitCurrentUtterance()
                    },
                    onInterruptSpeech: {
                        store.speech.stop()
                    }
                )

                if !exportStatus.isEmpty {
                    Text(exportStatus)
                        .font(.caption)
                        .foregroundColor(AppTheme.ok)
                        .padding(.horizontal, 6)
                }
                if !store.voice.voiceError.isEmpty {
                    Text(store.voice.voiceError)
                        .font(.caption)
                        .foregroundColor(AppTheme.warn)
                        .padding(.horizontal, 6)
                }
                if !store.speech.recognizer.errorMessage.isEmpty {
                    Text(store.speech.recognizer.errorMessage)
                        .font(.caption)
                        .foregroundColor(AppTheme.warn)
                        .padding(.horizontal, 6)
                }
            }
            .frame(maxWidth: 780)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [AppTheme.bgBottom.opacity(0.0), AppTheme.bgBottom.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .onChange(of: store.speech.recognizer.transcript) { _, newValue in
            guard store.speech.recognizer.isRecording else { return }
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if dictationBaseText.isEmpty {
                input = trimmed
            } else {
                input = dictationBaseText + " " + trimmed
            }
        }
        .alert("Nouvelle conversation ?", isPresented: $showClearConfirm) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer le fil", role: .destructive) {
                store.clearChat()
                exportStatus = ""
            }
        } message: {
            Text("Le fil actuel sera vidé sur cet appareil (ton carnet de bord reste intact).")
        }
    }

    // MARK: - Barre supérieure fine (libère toute la hauteur de la fenêtre)

    private var slimHeaderBar: some View {
        HStack(spacing: 10) {
            CatMascotView(size: 34)
            Text("Coach HLP")
                .displayFont(17, .bold)
                .foregroundColor(AppTheme.ink)
            Text("Assistant IA")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(AppTheme.accentSoft)
                .foregroundColor(AppTheme.accentDark)
                .clipShape(Capsule())

            Spacer()

            // Bouton clair et bien identifié pour la Conversation vocale mains libres
            Button {
                if store.speech.recognizer.isRecording {
                    store.speech.recognizer.stop()
                }
                store.voice.toggle(store)
            } label: {
                HStack(spacing: 6) {
                    if store.voice.state != .off {
                        Circle()
                            .fill(store.voice.state == .listening ? AppTheme.ok : AppTheme.warn)
                            .frame(width: 7, height: 7)
                    }
                    Image(systemName: store.voice.state == .off ? "waveform" : "stop.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(store.voice.state == .off ? "Conversation vocale" : "Arrêter la conversation")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(store.voice.state == .off ? Color.white : AppTheme.warnSoft)
                .foregroundColor(store.voice.state == .off ? AppTheme.accentDark : AppTheme.warn)
                .overlay(
                    Capsule().stroke(
                        store.voice.state == .off ? AppTheme.accent.opacity(0.45) : AppTheme.warn.opacity(0.65),
                        lineWidth: 1.2
                    )
                )
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(store.voice.state == .off
                  ? "Mode mains libres continu : le coach t'écoute et te répond à voix haute"
                  : "Arrêter le mode conversation vocale mains libres")
            .accessibilityLabel(store.voice.state == .off ? "Conversation vocale" : "Arrêter la conversation")
            .accessibilityIdentifier("voiceToggle")

            if !store.chat.isEmpty {
                Button {
                    showClearConfirm = true
                } label: {
                    Label("Nouveau", systemImage: "square.and.pencil")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.85))
                        .foregroundColor(AppTheme.muted)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Démarrer une nouvelle conversation")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppTheme.card.opacity(0.86))
        .overlay(alignment: .bottom) {
            Divider().overlay(AppTheme.line)
        }
    }

    // MARK: - Accueil quand le fil est vide

    private var emptyWelcomeState: some View {
        VStack(spacing: 16) {
            CatMascotView(size: 72)
            VStack(spacing: 5) {
                Text("On travaille quoi aujourd'hui ?")
                    .displayFont(21, .bold)
                    .foregroundColor(AppTheme.ink)
                Text("Assistant IA pour ton bac HLP — importe les photos d'un devoir corrigé, pose une question ou lance un quiz.")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }
            HStack(spacing: 10) {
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
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    private func quickStarterChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Color.white)
                .foregroundColor(AppTheme.accentDark)
                .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1.2))
                .clipShape(Capsule())
                .shadow(color: AppTheme.accentDark.opacity(0.06), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(store.chatSending || store.isProcessingHomework)
    }

    private var noKeyFallbackBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Prompt à copier dans Le Chat (aucune clé API enregistrée)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                Spacer()
                Button(copiedPrompt ? "Copié !" : "Copier") {
                    copyToClipboard(store.lastPromptForCopy)
                    copiedPrompt = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedPrompt = false }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundColor(AppTheme.accentDark)
                Button("Ouvrir Le Chat") { openLeChat() }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundColor(AppTheme.accentDark)
                Button {
                    store.lastPromptForCopy = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(AppTheme.muted)
                }
                .buttonStyle(.plain)
            }
            Text(store.lastPromptForCopy)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(3)
                .foregroundColor(AppTheme.muted)
                .textSelection(.enabled)
        }
        .padding(10)
        .background(AppTheme.card)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Dictée rapide (remplit le champ sans envoyer automatiquement)

    private func toggleQuickDictation() {
        guard store.voice.state == .off else { return }
        Task {
            if store.speech.recognizer.isRecording {
                store.speech.recognizer.stop()
                let dictee = store.speech.recognizer.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                if !dictee.isEmpty {
                    input = dictationBaseText.isEmpty ? dictee : "\(dictationBaseText) \(dictee)"
                }
                dictationBaseText = ""
            } else {
                dictationBaseText = input.trimmingCharacters(in: .whitespacesAndNewlines)
                await store.speech.recognizer.start()
            }
        }
    }

    // MARK: - Import multi-pages (Photos iPhone / Fichiers / PDF / Glisser-déposer)

    private func importPhotosItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        store.homeworkWarningMessage = ""
        store.isProcessingHomework = true
        store.homeworkProcessingMessage = "Import de \(items.count) photo\(items.count > 1 ? "s" : "")…"
        let existingCount = store.pendingHomeworkPages.count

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
                store.isProcessingHomework = false
                store.homeworkProcessingMessage = ""
                if newPages.isEmpty {
                    store.homeworkWarningMessage = "Impossible de lire les photos sélectionnées."
                } else {
                    store.pendingHomeworkPages.append(contentsOf: newPages)
                    if activeMode == nil {
                        activeMode = .devoir
                    }
                }
            }
        }
    }

    #if os(macOS)
    private func importFilesPanel() {
        let wasVoiceActive = store.voice.state != .off
        if wasVoiceActive {
            store.voice.suspendForExternalSend()
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choisis une ou plusieurs photos ou un PDF de ton devoir."
        let result = panel.runModal()
        if wasVoiceActive {
            store.voice.resumeAfterExternalSend()
        }
        if result == .OK, !panel.urls.isEmpty {
            importFileURLs(panel.urls)
        }
    }
    #endif

    private func importFileURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        store.homeworkWarningMessage = ""
        store.isProcessingHomework = true
        store.homeworkProcessingMessage = "Préparation des fichiers…"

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
                store.isProcessingHomework = false
                store.homeworkProcessingMessage = ""
                if newPages.isEmpty {
                    store.homeworkWarningMessage = "Aucun document image ou PDF exploitable trouvé."
                } else {
                    store.pendingHomeworkPages.append(contentsOf: newPages)
                    if activeMode == nil {
                        activeMode = .devoir
                    }
                }
            }
        }
    }

    // MARK: - Envoi unifié (message texte / dictée / mode rapide / devoir multi-pages)

    private func submitComposer() {
        guard !store.isProcessingHomework, !store.chatSending else { return }
        if store.speech.recognizer.isRecording {
            store.speech.recognizer.stop()
            let dictee = store.speech.recognizer.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !dictee.isEmpty {
                input = dictationBaseText.isEmpty ? dictee : "\(dictationBaseText) \(dictee)"
            }
            dictationBaseText = ""
        }
        store.homeworkWarningMessage = ""
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // Cas 1 : au moins une page jointe → empaquetage PDF unique + Mistral OCR + Vision manuscrit
        if !store.pendingHomeworkPages.isEmpty {
            let note = trimmed
            input = ""
            activeMode = nil
            Task {
                _ = await store.submitPendingHomework(userNote: note)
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
                store.sendChat("Analyse ce devoir corrigé d'HLP (directement sans introduction, résumé court, points forts, 2–3 priorités et 1 action concrète) :\n\n\(trimmed)")
                return
            }
        }

        // Cas 3 : message texte standard
        guard !trimmed.isEmpty else { return }
        input = ""
        store.sendChat(trimmed)
    }

    // MARK: - Export & Bulles éditoriales (zéro étoile brute + Copier + Cartes de choix)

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

    func messageBubble(_ message: ChatMessage, isLatestAssistant: Bool) -> some View {
        let parsedSources = message.role == .assistant
            ? separerCorpsEtSources(message.text)
            : (corps: message.text, sources: [InlineSourceItem]())
        let parsedChoices = message.role == .assistant
            ? separerCorpsEtChoix(parsedSources.corps)
            : (corps: message.text, choix: [CoachChoiceOption]())
        let displayText = parsedChoices.corps.isEmpty ? parsedSources.corps : parsedChoices.corps
        let hasSources = message.role == .assistant && (!message.sources.isEmpty || !parsedSources.sources.isEmpty)
        let isStreamingThis = isLatestAssistant && store.chatSending

        return HStack(alignment: .top) {
            if message.role == .user { Spacer(minLength: 48) }
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 10) {
                    if message.role == .assistant {
                        MarkdownMessageView(
                            text: displayText,
                            confort: store.settings.confort,
                            isStreaming: isStreamingThis
                        )
                    } else {
                        Text(message.text)
                            .textSelection(.enabled)
                    }

                    if hasSources {
                        Divider().overlay(AppTheme.line)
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
                            ForEach(parsedSources.sources) { item in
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
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.accentSoft.opacity(0.45))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(.horizontal, message.role == .assistant ? 20 : 15)
                .padding(.vertical, message.role == .assistant ? 16 : 12)
                .background(message.role == .user ? AppTheme.accent : AppTheme.card)
                .foregroundColor(message.role == .user ? .white : AppTheme.ink)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(message.role == .user ? Color.clear : AppTheme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(
                    color: AppTheme.accentDark.opacity(message.role == .user ? 0.16 : 0.05),
                    radius: 10,
                    y: 3
                )
                .frame(maxWidth: message.role == .user ? 560 : 720, alignment: message.role == .user ? .trailing : .leading)

                // Cartes de choix cliquables (A, B, C…) sous la dernière réponse du Coach
                if isLatestAssistant && !isStreamingThis && !parsedChoices.choix.isEmpty {
                    CoachChoiceCardsView(
                        options: parsedChoices.choix,
                        disabled: store.chatSending || store.isProcessingHomework
                    ) { option in
                        store.sendChat("Option \(option.badge) : \(option.label)")
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                }

                // Barre d'actions discrète sous chaque réponse du Coach (Copier, Lire, Plus de détails, Exporter)
                if message.role == .assistant && !isStreamingThis {
                    HStack(spacing: 8) {
                        Button {
                            copyToClipboard(formatCoachAnswerForCopy(message))
                            copiedMessageID = message.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                                if copiedMessageID == message.id { copiedMessageID = nil }
                            }
                        } label: {
                            Label(
                                copiedMessageID == message.id ? "Copié !" : "Copier",
                                systemImage: copiedMessageID == message.id ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(copiedMessageID == message.id ? AppTheme.ok.opacity(0.14) : Color.white)
                            .foregroundColor(copiedMessageID == message.id ? AppTheme.ok : AppTheme.ink)
                            .overlay(Capsule().stroke(copiedMessageID == message.id ? AppTheme.ok : AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Copier cette réponse proprement (sans étoiles Markdown) pour tes notes")
                        .accessibilityIdentifier("coachCopyAnswer")

                        Button {
                            if store.speech.isSpeaking {
                                store.speech.stop()
                            } else {
                                store.speech.speak(message.text, settings: store.settings, apiKey: KeychainHelper.load())
                            }
                        } label: {
                            Label(
                                store.speech.isSpeaking ? "Arrêter" : "Lire à voix haute",
                                systemImage: store.speech.isSpeaking ? "stop.fill" : "speaker.wave.2"
                            )
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.white)
                            .foregroundColor(AppTheme.muted)
                            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.sendChat("Peux-tu aller plus dans le détail sur ta réponse précédente ?")
                        } label: {
                            Label("Plus de détails", systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.white)
                                .foregroundColor(AppTheme.accentDark)
                                .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.chatSending)
                        .accessibilityIdentifier("coachMoreDetail")

                        Menu {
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
                        } label: {
                            Label("Exporter", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.white)
                                .foregroundColor(AppTheme.muted)
                                .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        #if os(macOS)
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        #endif
                        .fixedSize()
                        .accessibilityIdentifier("coachExportMenu")
                    }
                    .padding(.leading, 4)
                }
            }
            if message.role == .assistant { Spacer(minLength: 24) }
        }
    }
}
