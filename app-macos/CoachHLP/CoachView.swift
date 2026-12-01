import SwiftUI
import PhotosUI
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

            VStack(alignment: .leading, spacing: 10) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if store.chat.isEmpty {
                            Text("👋 Bonjour ! Je suis ton coach HLP — un assistant IA, pas un humain.\nAujourd'hui, on travaille quoi en 45 minutes ? 🎯")
                                .padding(12)
                                .background(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.line, lineWidth: 1))
                                .cornerRadius(14)
                        }
                        ForEach(store.chat) { message in
                            messageBubble(message)
                        }
                        if store.chatSending {
                            Text("Le coach réfléchit…")
                                .foregroundColor(AppTheme.muted)
                                .padding(12)
                        }
                        if !store.chatError.isEmpty {
                            Text(store.chatError)
                                .foregroundColor(AppTheme.warn)
                                .font(.footnote)
                                .padding(12)
                                .background(AppTheme.warnSoft)
                                .cornerRadius(14)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(minHeight: 200, maxHeight: 400)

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
                    Text(ocrStatus).font(.footnote).foregroundColor(AppTheme.muted)
                }

                HStack(alignment: .center, spacing: 10) {
                    TextEditor(text: $input)
                        .frame(minHeight: 44, maxHeight: 120)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundColor(AppTheme.accent)
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ajouter une photo ou un scan")
                    #if os(iOS)
                    Button {
                        showCamera = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.title3)
                            .foregroundColor(AppTheme.accent)
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Prendre une photo")
                    #endif
                    #if os(macOS)
                    Button {
                        importerScan()
                    } label: {
                        Image(systemName: "doc.viewfinder.fill")
                            .font(.title3)
                            .foregroundColor(AppTheme.accent)
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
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
                        Image(systemName: store.speech.recognizer.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.title2)
                            .foregroundColor(store.speech.recognizer.isRecording ? AppTheme.warn : AppTheme.accent)
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Parler")
                    Button("Envoyer") {
                        store.sendChat(input, pieceJointe: pieceJointe)
                        input = ""
                        pieceJointeTexte = ""
                        pieceJointeNom = ""
                        ocrStatus = ""
                    }
                    .primaryButton()
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pieceJointe == nil && !store.chatSending)
                }
                // Conversation vocale libre (brief #38) : un tap écoute en continu,
                // l'énoncé part dans le chat, la réponse est dite à voix haute, puis réécoute.
                HStack(spacing: 8) {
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
                        Text(store.voice.state.label)
                            .font(.footnote)
                            .foregroundColor(AppTheme.muted)
                            .accessibilityIdentifier("voiceState")
                    }
                }
                if !store.voice.liveTranscript.isEmpty {
                    Text("« \(store.voice.liveTranscript) »")
                        .font(.footnote)
                        .italic()
                        .foregroundColor(AppTheme.muted)
                        .accessibilityIdentifier("voiceLiveTranscript")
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

    func messageBubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer() }
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
                Text(message.text)
                    .padding(12)
                    .background(message.role == .user ? AppTheme.accent : Color.white)
                    .foregroundColor(message.role == .user ? .white : AppTheme.ink)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(message.role == .user ? Color.clear : AppTheme.line, lineWidth: 1)
                    )
                    .cornerRadius(14)
                    .frame(maxWidth: 520, alignment: message.role == .user ? .trailing : .leading)
                if message.role == .assistant {
                    if !message.sources.isEmpty {
                        DisclosureGroup("Sources vérifiées (\(message.sources.count))") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(message.sources) { ref in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(ref.title) — \(ref.sessionLabel)")
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(AppTheme.ink)
                                        Text("« \(ref.excerpt) »")
                                            .font(.caption)
                                            .foregroundColor(AppTheme.muted)
                                        if let url = URL(string: ref.url) {
                                            Link(ref.url, destination: url)
                                                .font(.caption2)
                                        }
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.accentSoft.opacity(0.6))
                                    .cornerRadius(10)
                                }
                            }
                            .padding(.top, 4)
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundColor(AppTheme.accentDark)
                        .frame(maxWidth: 520, alignment: .leading)
                    }
                    Button(store.speech.isSpeaking ? "Arrêter la lecture" : "Lire à voix haute") {
                        if store.speech.isSpeaking {
                            store.speech.stop()
                        } else {
                            store.speech.speak(message.text, settings: store.settings, apiKey: KeychainHelper.load())
                        }
                    }
                    .secondaryButton()
                }
            }
            if message.role == .assistant { Spacer() }
        }
    }
}
