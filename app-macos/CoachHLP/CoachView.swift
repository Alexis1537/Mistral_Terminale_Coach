import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct CoachView: View {
    @Environment(AppStore.self) var store: AppStore
    /// Action optionnelle affichant un bouton `✕` en haut à droite pour revenir à la grille de widgets (#59).
    var onCollapseToWidgets: (() -> Void)? = nil
    @State private var input = ""
    @State private var copiedPrompt = false
    @State private var copiedMessageID: UUID?
    @State private var copiedThreadID: UUID?
    @State private var copiedWholeThread = false
    @State private var showHistory = false
    @State private var historySearch = ""
    @State private var historyOnlyActiveSubject = true
    @State private var showHeaderExportPopover = false
    @State private var exportPopoverThreadID: UUID?
    @State private var activeMode: CoachComposerMode? = nil
    @State private var exportStatus = ""
    @State private var pausedVoiceForPicker = false
    @State private var dictationBaseText = ""
    @State private var gradePopoverMessageID: UUID? = nil
    @State private var gradeCorrectionDraft = ""

    private var highlightUploadHint: Bool {
        guard store.pendingHomeworkPages.isEmpty,
              let last = store.chat.last,
              last.role == .assistant else { return false }
        return coachDemandeImportDocument(last.text)
    }

    var body: some View {
        @Bindable var bindableStore = store
        HStack(spacing: 0) {
            if showHistory {
                historySidebarPanel
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Divider().overlay(AppTheme.line)
            }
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
                                .id(message.id)
                        }
                        if store.isProcessingHomework && !store.homeworkProcessingMessage.isEmpty {
                            FlippingBookMagnifierView(message: store.homeworkProcessingMessage)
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
                            .frame(height: 24)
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
                .onChange(of: store.chat.count) { oldCount, newCount in
                    guard newCount > oldCount, let last = store.chat.last else { return }
                    // Défilement apaisé aligné sur le rythme de lecture/écoute (#70) :
                    // on ancre le début du nouveau tour en haut de la fenêtre puis on laisse
                    // la réponse du Coach se dérouler doucement vers le bas sans jamais tirer
                    // le haut du texte hors de l'écran pendant le streaming.
                    if last.role == .user {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(last.id, anchor: .top)
                        }
                    } else if store.chat.count >= 2, store.chat[store.chat.count - 2].role == .user {
                        let userMsgID = store.chat[store.chat.count - 2].id
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(userMsgID, anchor: .top)
                        }
                    } else {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(last.id, anchor: .top)
                        }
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
                    manualGradeText: $bindableStore.pendingHomeworkGradeText,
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
    }

    // MARK: - Panneau latéral d'historique des conversations (issue #49)

    private var filteredConversations: [ConversationThread] {
        let base = historyOnlyActiveSubject ? store.activeConversations : store.conversations
        return base.filter { $0.matches(query: historySearch) }
    }

    private func historySectionLabel(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Aujourd'hui" }
        if cal.isDateInYesterday(date) { return "Hier" }
        if let weekAgo = cal.date(byAdding: .day, value: -7, to: Date()), date >= weekAgo {
            return "Cette semaine"
        }
        return "Plus ancien"
    }

    private var groupedConversations: [(String, [ConversationThread])] {
        let order = ["Aujourd'hui", "Hier", "Cette semaine", "Plus ancien"]
        let dict = Dictionary(grouping: filteredConversations) { historySectionLabel(for: $0.updatedAt) }
        return order.compactMap { key in
            guard let items = dict[key], !items.isEmpty else { return nil }
            return (key, items)
        }
    }

    private var historySidebarPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.accentDark)
                Text("Historique")
                    .displayFont(15, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
                Button {
                    store.startNewConversation()
                    exportStatus = ""
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.accentDark)
                        .frame(width: 26, height: 26)
                        .background(AppTheme.accentSoft.opacity(0.8))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Nouvelle conversation")
                .accessibilityLabel("Nouvelle conversation")

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showHistory = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AppTheme.muted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Fermer l'historique")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(AppTheme.card.opacity(0.95))

            Divider().overlay(AppTheme.line)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.muted)
                TextField("Rechercher une question…", text: $historySearch)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .foregroundColor(AppTheme.ink)
                if !historySearch.isEmpty {
                    Button { historySearch = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            SlidingPillSwitch(
                options: [
                    SlidingPillOption(
                        value: true,
                        label: store.settings.activeSubject.modeLabel,
                        gradient: store.settings.activeSubject == .philo
                            ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                            : [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
                    ),
                    SlidingPillOption(value: false, label: "Tout (\(store.conversations.count))")
                ],
                selection: $historyOnlyActiveSubject,
                compact: true
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if groupedConversations.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 24))
                        .foregroundColor(AppTheme.accent.opacity(0.55))
                    Text(historySearch.isEmpty ? "Tes questions apparaîtront ici." : "Aucun échange trouvé.")
                        .font(.caption)
                        .foregroundColor(AppTheme.muted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(groupedConversations, id: \.0) { sectionTitle, items in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(sectionTitle.uppercased())
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(AppTheme.muted)
                                    .padding(.horizontal, 6)

                                ForEach(items) { thread in
                                    historyThreadRow(thread)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(width: 288)
        .background(AppTheme.card.opacity(0.92))
        .accessibilityIdentifier("coachHistoryPanel")
    }

    private func historyThreadRow(_ thread: ConversationThread) -> some View {
        let isActive = store.activeConversationID == thread.id
        let isCopied = copiedThreadID == thread.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                store.openConversation(thread.id)
                exportStatus = ""
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(thread.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(isActive ? AppTheme.accentDark : AppTheme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !thread.previewText.isEmpty {
                        Text(thread.previewText)
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.muted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                SubjectBadgePill(subject: thread.subject)
                Text("\(thread.questionCount) question\(thread.questionCount > 1 ? "s" : "") · \(heureString(thread.updatedAt))")
                    .font(.system(size: 10))
                    .foregroundColor(AppTheme.muted)

                Spacer()

                Button {
                    let txt = formatConversationForExport(
                        thread.messages,
                        asMarkdown: false,
                        title: thread.title,
                        date: thread.updatedAt
                    )
                    copyToClipboard(txt)
                    copiedThreadID = thread.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copiedThreadID == thread.id { copiedThreadID = nil }
                    }
                } label: {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isCopied ? AppTheme.ok : AppTheme.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Copier tout l'échange")

                Button {
                    exportPopoverThreadID = thread.id
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AppTheme.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Exporter cet échange")
                .popover(isPresented: Binding(
                    get: { exportPopoverThreadID == thread.id },
                    set: { if !$0 { exportPopoverThreadID = nil } }
                ), arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            exportPopoverThreadID = nil
                            exporterTexte(
                                formatConversationForExport(thread.messages, asMarkdown: true, title: thread.title, date: thread.updatedAt),
                                nomParDefaut: "conversation-coach-hlp.md",
                                asMarkdown: true
                            )
                        } label: {
                            Label("Exporter en Markdown (.md)", systemImage: "doc.richtext")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Button {
                            exportPopoverThreadID = nil
                            exporterTexte(
                                formatConversationForExport(thread.messages, asMarkdown: false, title: thread.title, date: thread.updatedAt),
                                nomParDefaut: "conversation-coach-hlp.txt",
                                asMarkdown: false
                            )
                        } label: {
                            Label("Exporter en texte brut (.txt)", systemImage: "doc.plaintext")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .frame(width: 215)
                }

                Button {
                    store.deleteConversation(thread.id)
                    store.showToast("Conversation supprimée", icon: "trash.fill", style: .info)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.muted.opacity(0.8))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Supprimer de l'historique")
            }
        }
        .padding(10)
        .background(isActive ? AppTheme.accentSoft.opacity(0.65) : Color.white.opacity(0.85))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isActive ? AppTheme.accent.opacity(0.55) : AppTheme.line, lineWidth: isActive ? 1.3 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Barre supérieure fine (libère toute la hauteur de la fenêtre)

    private var slimHeaderBar: some View {
        HStack(spacing: 10) {
            CatMascotView(size: 34)
            HStack(spacing: 6) {
                Text("Coach HLP et Philo")
                    .displayFont(17, .bold)
                    .foregroundColor(AppTheme.ink)
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: store.settings.activeSubject == .philo ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)] : [AppTheme.accent, Color(hex: 0xec4899)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .help("Propulsé par intelligence artificielle")
                    .accessibilityLabel("Assistant IA")
                SubjectBadgePill(subject: store.settings.activeSubject)
            }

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
            .popPill(
                accent: store.voice.state == .off ? AppTheme.accent : AppTheme.warn,
                secondaryAccent: store.voice.state == .off ? Color(hex: 0xec4899) : Color(hex: 0xf97316)
            )
            .help(store.voice.state == .off
                  ? "Mode mains libres continu : le coach t'écoute et te répond à voix haute"
                  : "Arrêter le mode conversation vocale mains libres")
            .accessibilityLabel(store.voice.state == .off ? "Conversation vocale" : "Arrêter la conversation")
            .accessibilityIdentifier("voiceToggle")

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showHistory.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Historique")
                        .font(.caption.weight(.semibold))
                    if !store.conversations.isEmpty {
                        Text("\(store.conversations.count)")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(showHistory ? Color.white.opacity(0.28) : AppTheme.accentSoft)
                            .foregroundColor(showHistory ? .white : AppTheme.accentDark)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(showHistory ? AppTheme.accent : Color.white.opacity(0.9))
                .foregroundColor(showHistory ? .white : AppTheme.ink)
                .overlay(Capsule().stroke(showHistory ? AppTheme.accentDark : AppTheme.line, lineWidth: 1))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .popPill(isFilled: showHistory)
            .help("Afficher ou masquer l'historique des conversations")
            .accessibilityIdentifier("coachHistoryToggle")

            if !store.chat.isEmpty {
                Button {
                    let active = store.activeConversation
                    copyToClipboard(
                        formatConversationForExport(
                            store.chat,
                            asMarkdown: false,
                            title: active?.title,
                            date: active?.updatedAt ?? Date()
                        )
                    )
                    copiedWholeThread = true
                    store.showToast("Conversation copiée", icon: "doc.on.doc.fill", style: .success)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedWholeThread = false
                    }
                } label: {
                    Label(copiedWholeThread ? "Copié" : "Copier", systemImage: copiedWholeThread ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(copiedWholeThread ? AppTheme.ok.opacity(0.14) : Color.white.opacity(0.85))
                        .foregroundColor(copiedWholeThread ? AppTheme.ok : AppTheme.muted)
                        .overlay(Capsule().stroke(copiedWholeThread ? AppTheme.ok.opacity(0.4) : AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill(accent: copiedWholeThread ? AppTheme.ok : AppTheme.accent)
                .help("Copier toute la conversation")

                Button {
                    showHeaderExportPopover.toggle()
                } label: {
                    Label("Exporter", systemImage: "square.and.arrow.up")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.85))
                        .foregroundColor(AppTheme.muted)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill()
                .help("Exporter toute la conversation (.md ou .txt)")
                .popover(isPresented: $showHeaderExportPopover, arrowEdge: .bottom) {
                    let active = store.activeConversation
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            showHeaderExportPopover = false
                            exporterTexte(
                                formatConversationForExport(store.chat, asMarkdown: true, title: active?.title, date: active?.updatedAt ?? Date()),
                                nomParDefaut: "conversation-coach-hlp.md",
                                asMarkdown: true
                            )
                        } label: {
                            Label("Conversation en Markdown (.md)", systemImage: "doc.richtext")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Button {
                            showHeaderExportPopover = false
                            exporterTexte(
                                formatConversationForExport(store.chat, asMarkdown: false, title: active?.title, date: active?.updatedAt ?? Date()),
                                nomParDefaut: "conversation-coach-hlp.txt",
                                asMarkdown: false
                            )
                        } label: {
                            Label("Conversation en texte brut (.txt)", systemImage: "doc.plaintext")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .frame(width: 230)
                }

                Button {
                    store.startNewConversation()
                    exportStatus = ""
                    store.showToast(
                        "Nouvelle conversation prête",
                        subtitle: "L'échange précédent est conservé dans l'Historique.",
                        icon: "sparkles",
                        style: .accent
                    )
                } label: {
                    Label("Nouveau", systemImage: "square.and.pencil")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.85))
                        .foregroundColor(AppTheme.accentDark)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill()
                .help("Démarrer une nouvelle conversation (celle-ci reste dans l'Historique)")
            }

            if let onCollapseToWidgets {
                Button {
                    onCollapseToWidgets()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppTheme.ink)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.95))
                        .overlay(Circle().stroke(AppTheme.line, lineWidth: 1.2))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .popPill(cornerRadius: 15)
                .help("Revenir à la grille de widgets")
                .accessibilityLabel("Fermer le Coach et revenir aux widgets")
                .accessibilityIdentifier("coachCollapseToWidgets")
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
                Text(store.settings.activeSubject == .philo
                     ? "Mode Philosophie (Tronc commun · coeff. 8) — importe une copie corrigée, pose une question sur une notion ou lance un quiz de repères."
                     : "Mode Spécialité HLP (coeff. 16) — importe les photos d'un devoir corrigé, pose une question ou lance un quiz.")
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
                quickStarterChip(store.settings.activeSubject == .philo ? "Quiz Philo" : "Fais-moi un quiz", icon: "brain.head.profile") {
                    if store.settings.activeSubject == .philo {
                        store.sendChat(
                            "Mode quiz Philosophie Tronc commun (notion « \(store.settings.notionPhilo) ») : pose-moi 6 questions courtes une par une (définitions, repères conceptuels, distinctions et auteurs du programme), évalue le fond sans me pénaliser sur la forme, corrige en 2 phrases max et donne mon score à la fin.",
                            instructionSysteme: true
                        )
                    } else if let quizPrompt = CHIPS.first(where: { $0.0 == "quiz" })?.1 {
                        store.sendChat(quizPrompt, instructionSysteme: true)
                    }
                }
                quickStarterChip("Où j'en suis ?", icon: "chart.line.uptrend.xyaxis") {
                    if let notesPrompt = CHIPS.first(where: { $0.0 == "notes" })?.1 {
                        store.sendChat(notesPrompt, instructionSysteme: true)
                    }
                }
            }

            if !store.activeConversations.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Questions récentes (\(store.settings.activeSubject.shortBadge))", systemImage: "clock.arrow.circlepath")
                            .font(.caption.weight(.bold))
                            .foregroundColor(AppTheme.accentDark)
                        Spacer()
                        Button("Voir tout (\(store.activeConversations.count))") {
                            withAnimation(.easeInOut(duration: 0.2)) { showHistory = true }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.accent)
                        .buttonStyle(.plain)
                    }

                    ForEach(store.activeConversations.prefix(3)) { thread in
                        Button {
                            store.openConversation(thread.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.accent)
                                    .frame(width: 28, height: 28)
                                    .background(AppTheme.accentSoft.opacity(0.75))
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(thread.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(AppTheme.ink)
                                        .lineLimit(1)
                                    if !thread.previewText.isEmpty {
                                        Text(thread.previewText)
                                            .font(.caption)
                                            .foregroundColor(AppTheme.muted)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.muted.opacity(0.7))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.92))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .popRow(cornerRadius: 14)
                    }
                }
                .frame(maxWidth: 540)
                .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    private func quickStarterChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.white)
                .foregroundColor(AppTheme.accentDark)
                .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1.2))
                .clipShape(Capsule())
                .shadow(color: AppTheme.accentDark.opacity(0.06), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
        .popPill()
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
                    if store.settings.activeSubject == .philo {
                        prompt = "Mode quiz Philosophie Tronc commun (notion « \(store.settings.notionPhilo) ») : pose-moi 6 questions courtes une par une (définitions, repères conceptuels et auteurs du programme), évalue le fond sans me pénaliser sur la forme, corrige en 2 phrases max et donne mon score à la fin."
                    } else {
                        prompt = CHIPS.first(where: { $0.0 == "quiz" })?.1 ?? "Fais-moi un quiz HLP en 8 questions courtes, une par une."
                    }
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
                let matiere = store.settings.activeSubject == .philo ? "de Philosophie" : "d'HLP"
                store.sendChat("Analyse ce devoir corrigé \(matiere) (directement sans introduction, résumé court, points forts, 2–3 priorités et 1 action concrète) :\n\n\(trimmed)")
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
                store.showToast("Conversation exportée", subtitle: url.lastPathComponent, icon: "square.and.arrow.up.fill", style: .success)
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

    /// Affiche la bulle utilisateur avec une pastille contrastée à coche VERTE
    /// lorsque le message confirme l'envoi ou la lecture de pages jointes (#56).
    @ViewBuilder
    private func userBubbleContent(_ rawText: String) -> some View {
        let split = Self.splitUserAttachmentStatus(rawText)
        VStack(alignment: .leading, spacing: 8) {
            if !split.body.isEmpty {
                Text(split.body)
                    .textSelection(.enabled)
            }
            if let badge = split.statusBadge {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: 0x16a34a))
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Color(hex: 0x14532d))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(hex: 0xecfdf3))
                .overlay(Capsule().stroke(Color(hex: 0x86efac), lineWidth: 1))
                .clipShape(Capsule())
            }
        }
    }

    static func splitUserAttachmentStatus(_ text: String) -> (body: String, statusBadge: String?) {
        let lines = text.components(separatedBy: "\n")
        guard let lastNonEmptyIdx = lines.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return (text, nil)
        }
        let candidate = lines[lastNonEmptyIdx].trimmingCharacters(in: .whitespaces)
        guard candidate.hasPrefix("(") && candidate.hasSuffix(")"),
              (candidate.contains("✓") || candidate.contains("envoyée") || candidate.contains("lue")) else {
            return (text, nil)
        }
        var inner = String(candidate.dropFirst().dropLast())
            .replacingOccurrences(of: "✓", with: "")
            .trimmingCharacters(in: .whitespaces)
        if inner.isEmpty { return (text, nil) }
        inner = inner.prefix(1).uppercased() + inner.dropFirst()
        let remaining = lines[..<lastNonEmptyIdx]
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (remaining, inner)
    }

    func messageBubble(_ message: ChatMessage, isLatestAssistant: Bool) -> some View {
        let parsedSources = message.role == .assistant
            ? separerCorpsEtSources(message.text)
            : (corps: message.text, sources: [InlineSourceItem]())
        let parsedChoices = message.role == .assistant
            ? separerCorpsEtChoix(parsedSources.corps)
            : (corps: message.text, choix: [CoachChoiceOption]())
        let parsedAtelier = message.role == .assistant
            ? separerCorpsEtAtelier(parsedChoices.corps, defaultSubject: store.settings.activeSubject)
            : (corps: message.text, suggestion: nil as CoachAtelierSuggestion?)
        let displayText = parsedAtelier.corps.isEmpty ? parsedSources.corps : parsedAtelier.corps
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
                        userBubbleContent(message.text)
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

                // Bouton 1-clic de création d'Atelier ciblé 45 min proposé par le Coach (#68 / #72)
                if message.role == .assistant && !isStreamingThis, let suggestion = parsedAtelier.suggestion {
                    Button {
                        if store.settings.activeSubject != suggestion.subject {
                            store.settings.activeSubject = suggestion.subject
                            store.saveSettings()
                        }
                        store.startTargetedAtelier(
                            for: suggestion.skill,
                            subject: suggestion.subject,
                            theme: suggestion.theme,
                            openSessionWidget: true
                        )
                        store.showToast(
                            "Atelier \(suggestion.subject.shortBadge) prêt !",
                            subtitle: "Ch. \(suggestion.chapter.numero) — \(suggestion.chapter.titreLivre) · Prépabac p. \(suggestion.chapter.pageMemoVisuel)",
                            icon: "sparkles",
                            style: .accent
                        )
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: suggestion.subject.icon)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.white)
                                .frame(width: 32, height: 32)
                                .background(
                                    LinearGradient(
                                        colors: suggestion.subject == .philo
                                            ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                                            : [AppTheme.accent, Color(hex: 0x0284c7)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    SubjectBadgePill(subject: suggestion.subject)
                                    Text("Lancer l'Atelier 45 min : Ch. \(suggestion.chapter.numero) — \(suggestion.chapter.titreLivre)")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(AppTheme.ink)
                                }
                                Text("Axe : \(suggestion.skill.label) · Prépabac Hatier : Mémo p. \(suggestion.chapter.pageMemoVisuel) · Sujets p. \(suggestion.chapter.pageExercicesSujets)")
                                    .font(.caption2)
                                    .foregroundColor(AppTheme.muted)
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.title3)
                                .foregroundColor(AppTheme.accent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: 0xf5f0ff), Color(hex: 0xf0f9ff)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.2))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .popRow(cornerRadius: 14)
                    .frame(maxWidth: 720, alignment: .leading)
                    .accessibilityIdentifier("coachLaunchAtelierButton")
                }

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

                        // Pastille de correction rapide de la note (/20) sous une analyse de devoir (#90)
                        let activeHomework = store.latestHomeworkRecordForActiveConversation
                        let isHomeworkReply = activeHomework != nil
                            || message.text.contains("plutôt que 15/20")
                            || message.text.contains("n'est pas encore à 15/20")
                        if isLatestAssistant && isHomeworkReply {
                            let currentGrade = activeHomework?.grade
                            Button {
                                if let g = currentGrade {
                                    gradeCorrectionDraft = formatGradeOutOf20(g).replacingOccurrences(of: "/20", with: "")
                                } else {
                                    gradeCorrectionDraft = ""
                                }
                                gradePopoverMessageID = message.id
                            } label: {
                                Label(
                                    currentGrade.map { "Note : \(formatGradeOutOf20($0))" } ?? "Corriger la note",
                                    systemImage: "pencil"
                                )
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color(hex: 0xfefce8))
                                .foregroundColor(Color(hex: 0x92400e))
                                .overlay(Capsule().stroke(Color(hex: 0xf59e0b).opacity(0.45), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.chatSending || store.isProcessingHomework)
                            .help("Corriger la note si l'écriture du professeur était ambiguë")
                            .accessibilityIdentifier("coachCorrectGradeChip")
                            .popover(isPresented: Binding(
                                get: { gradePopoverMessageID == message.id },
                                set: { if !$0 { gradePopoverMessageID = nil } }
                            ), arrowEdge: .top) {
                                let parsedCorrection = parseManualGradeInput(gradeCorrectionDraft)
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Corriger la note du devoir")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(AppTheme.ink)
                                    HStack(spacing: 6) {
                                        TextField("ex. 9 ou 11,5", text: $gradeCorrectionDraft)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.subheadline.weight(.semibold))
                                            .frame(width: 110)
                                            .onSubmit {
                                                if let val = parseManualGradeInput(gradeCorrectionDraft) {
                                                    gradePopoverMessageID = nil
                                                    store.correctLatestHomeworkGrade(val)
                                                }
                                            }
                                            .accessibilityIdentifier("coachCorrectGradeInput")
                                        Text("/ 20")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(AppTheme.muted)
                                        Spacer()
                                        Button("Valider") {
                                            if let val = parsedCorrection {
                                                gradePopoverMessageID = nil
                                                store.correctLatestHomeworkGrade(val)
                                            }
                                        }
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(parsedCorrection != nil ? AppTheme.accent : AppTheme.accent.opacity(0.35))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)
                                        .disabled(parsedCorrection == nil)
                                        .accessibilityIdentifier("coachCorrectGradeSubmit")
                                    }
                                    Text("Met à jour ta courbe de progression et recale brièvement le bilan du Coach.")
                                        .font(.caption2)
                                        .foregroundColor(AppTheme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(12)
                                .frame(width: 265)
                                .background(AppTheme.card)
                            }
                        }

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
