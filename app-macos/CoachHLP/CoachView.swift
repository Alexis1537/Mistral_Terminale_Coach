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
    @State private var pickerItem: PhotosPickerItem?
    @State private var pieceJointeNom = ""
    @State private var pieceJointeTexte = ""
    @State private var ocrStatus = ""
    @State private var exportStatus = ""
    @State private var showCamera = false

    var pieceJointe: (nom: String, texte: String)? {
        pieceJointeTexte.isEmpty ? nil : (pieceJointeNom, pieceJointeTexte)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Coach HLP").displayFont(19, .bold)
                    Text("Un assistant IA qui te questionne et te corrige — il ne fait jamais le devoir à ta place. Barre du bas : message, « + » pour joindre une photo/scan de ton manuel (OCR local), micro pour parler.")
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
                                Text("Bonjour ! Je suis ton coach HLP — un assistant IA, pas un humain.\nAujourd'hui, on travaille quoi en 45 minutes ?")
                                    .padding(12)
                                    .background(Color.white)
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.line, lineWidth: 1))
                                    .cornerRadius(14)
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
                    .frame(minHeight: 280, maxHeight: 460)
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

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(CHIPS, id: \.0) { label, text in
                        Button {
                            store.sendChat(text, instructionSysteme: true)
                        } label: {
                            Text(label == "quiz" ? "Fais-moi un quiz"
                                 : label == "plan" ? "Vérifie mon plan"
                                 : label == "devoir" ? "Analyse mon dernier devoir"
                                 : "Où j'en suis dans mes notes ?")
                                .frame(maxWidth: .infinity)
                        }
                        .secondaryButton()
                        .disabled(store.chatSending)
                    }
                }

                if let pj = pieceJointe {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text")
                            .foregroundColor(AppTheme.accent)
                        Text("Pièce jointe OCR : \(pj.nom.isEmpty ? "page" : pj.nom) — \(pj.texte.count) caractères (texte extrait localement, envoyé au coach)")
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            pieceJointeTexte = ""
                            pieceJointeNom = ""
                            ocrStatus = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(AppTheme.warn)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(AppTheme.accentSoft)
                    .cornerRadius(12)
                }
                if !ocrStatus.isEmpty {
                    HStack(spacing: 8) {
                        if ocrStatus == "OCR en cours…" {
                            ProgressView().controlSize(.small)
                        }
                        Text(ocrStatus).font(.footnote).foregroundColor(AppTheme.muted)
                    }
                }

                // Zone de saisie repensée : champ confortable + barre d'actions lisible avec libellés et retour visuel.
                VStack(alignment: .leading, spacing: 8) {
                    ZStack(alignment: .topLeading) {
                        if input.isEmpty {
                            Text("Écris ta question ou ta réponse ici… (⌘↩ pour envoyer)")
                                .font(.body)
                                .foregroundColor(AppTheme.muted.opacity(0.75))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $input)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 54, maxHeight: 110)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                    }

                    Divider()

                    HStack(spacing: 8) {
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Photo", systemImage: "photo.badge.plus")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.accentSoft)
                                .foregroundColor(AppTheme.accentDark)
                                .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                        .help("Joindre une photo de ton manuel ou devoir (OCR local)")
                        .accessibilityLabel("Ajouter une photo")

                        #if os(iOS)
                        Button {
                            showCamera = true
                        } label: {
                            Label("Caméra", systemImage: "camera")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.accentSoft)
                                .foregroundColor(AppTheme.accentDark)
                                .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Prendre une photo")
                        #endif

                        #if os(macOS)
                        Button {
                            importerScan()
                        } label: {
                            Label("Scan", systemImage: "doc.viewfinder")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.accentSoft)
                                .foregroundColor(AppTheme.accentDark)
                                .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                        .help("Importer un scan ou une image depuis le Mac (OCR local)")
                        .accessibilityLabel("Importer un scan")
                        #endif

                        Button {
                            Task {
                                if store.speech.recognizer.isRecording {
                                    store.speech.recognizer.stop()
                                    let dictée = store.speech.recognizer.transcript
                                    if !dictée.isEmpty {
                                        input = dictée
                                        if store.settings.mode == "vocal" {
                                            input = ""
                                            store.sendChat(dictée, pieceJointe: pieceJointe)
                                        }
                                    }
                                } else {
                                    await store.speech.recognizer.start()
                                }
                            }
                        } label: {
                            Label(
                                store.speech.recognizer.isRecording ? "Arrêter la dictée" : "Dicter",
                                systemImage: store.speech.recognizer.isRecording ? "stop.circle.fill" : "mic.fill"
                            )
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(store.speech.recognizer.isRecording ? AppTheme.warnSoft : AppTheme.accentSoft)
                            .foregroundColor(store.voice.state != .off ? AppTheme.muted : (store.speech.recognizer.isRecording ? AppTheme.warn : AppTheme.accentDark))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                        .disabled(store.voice.state != .off)
                        .help(store.voice.state != .off ? "La conversation vocale mains libres utilise déjà le micro" : "Dicter un message au micro puis l'envoyer")
                        .accessibilityLabel("Dicter un message")

                        Spacer()

                        Button {
                            store.sendChat(input, pieceJointe: pieceJointe)
                            input = ""
                            pieceJointeTexte = ""
                            pieceJointeNom = ""
                            ocrStatus = ""
                        } label: {
                            HStack(spacing: 6) {
                                if store.chatSending {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                }
                                Text(store.chatSending ? "Envoi…" : "Envoyer")
                            }
                        }
                        .primaryButton()
                        .keyboardShortcut(.return, modifiers: .command)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(store.chatSending || (input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pieceJointe == nil))
                    }
                }
                .padding(10)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.line, lineWidth: 1.5))
                .cornerRadius(14)

                if store.speech.recognizer.isRecording {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(AppTheme.warn)
                            .frame(width: 8, height: 8)
                        Text(store.speech.recognizer.transcript.isEmpty
                             ? "Dictée en cours… parle puis clique sur « Arrêter la dictée »."
                             : "Dictée : « \(store.speech.recognizer.transcript) »")
                            .font(.footnote)
                            .foregroundColor(AppTheme.warn)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warnSoft)
                    .cornerRadius(10)
                }

                // Couche vocale mains libres (compatible Quiz, Plan, Devoir).
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            store.voice.toggle(store)
                        } label: {
                            Label(
                                store.voice.state == .off ? "Conversation vocale" : "Arrêter la conversation",
                                systemImage: store.voice.state == .off ? "waveform" : "stop.circle.fill"
                            )
                        }
                        .secondaryButton(store.voice.state == .off ? AppTheme.accent : AppTheme.warn)
                        .accessibilityIdentifier("voiceToggle")
                        if store.voice.state == .speaking {
                            Button {
                                store.speech.stop()
                            } label: {
                                Label("Interrompre la parole", systemImage: "stop.circle.fill")
                            }
                            .secondaryButton(AppTheme.warn)
                            .accessibilityIdentifier("voiceInterrupt")
                        }
                        if store.voice.state != .off {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(store.voice.state == .listening ? AppTheme.ok : AppTheme.accent)
                                    .frame(width: 8, height: 8)
                                Text(store.voice.state.label)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(AppTheme.ink)
                                    .accessibilityIdentifier("voiceState")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white)
                            .cornerRadius(999)
                        } else {
                            Text("Couche vocale mains libres (compatible Quiz, Plan, Devoir)")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        }
                    }
                    if !store.voice.liveTranscript.isEmpty {
                        HStack(spacing: 8) {
                            Text("« \(store.voice.liveTranscript) »")
                                .font(.footnote)
                                .italic()
                                .foregroundColor(AppTheme.ink)
                                .accessibilityIdentifier("voiceLiveTranscript")
                            Spacer()
                            Button("Envoyer maintenant") {
                                store.voice.commitCurrentUtterance()
                            }
                            .secondaryButton()
                            .accessibilityIdentifier("voiceCommitNow")
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(store.voice.state == .off ? AppTheme.accentSoft.opacity(0.45) : AppTheme.accentSoft)
                .cornerRadius(12)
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
        .onChange(of: pickerItem) { _, newItem in
            Task {
                guard let data = try? await newItem?.loadTransferable(type: Data.self) else { return }
                ocrStatus = "OCR en cours…"
                let texte = await OCRService.extract(data: data, mode: store.settings.ocr, apiKey: KeychainHelper.load())
                await MainActor.run {
                    if texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ocrStatus = "Aucun texte reconnu sur cette image."
                    } else {
                        pieceJointeTexte = texte
                        pieceJointeNom = "photo du \(dateHeureFormatter.string(from: Date()))"
                        ocrStatus = "OCR OK : \(texte.count) caractères."
                    }
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showCamera) {
            CameraPicker { data in
                showCamera = false
                ocrStatus = "OCR en cours…"
                Task {
                    let texte = await OCRService.extract(data: data, mode: store.settings.ocr, apiKey: KeychainHelper.load())
                    await MainActor.run {
                        if texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ocrStatus = "Aucun texte reconnu sur cette photo."
                        } else {
                            pieceJointeTexte = texte
                            pieceJointeNom = "photo du \(dateHeureFormatter.string(from: Date()))"
                            ocrStatus = "OCR OK : \(texte.count) caractères."
                        }
                    }
                }
            }
        }
        #endif
    }

    #if os(macOS)
    func importerScan() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            ocrStatus = "OCR en cours…"
            Task {
                let texte = await OCRService.extract(data: data, mode: store.settings.ocr, apiKey: KeychainHelper.load())
                await MainActor.run {
                    if texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ocrStatus = "Aucun texte reconnu sur ce scan."
                    } else {
                        pieceJointeTexte = texte
                        pieceJointeNom = url.lastPathComponent
                        ocrStatus = "OCR OK : \(texte.count) caractères."
                    }
                }
            }
        }
    }
    #endif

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
