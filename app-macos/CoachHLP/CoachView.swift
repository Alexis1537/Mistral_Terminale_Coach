import SwiftUI

struct CoachView: View {
    @Environment(AppStore.self) var store: AppStore
    @State private var input = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Coach HLP").displayFont(19, .bold)
                    Text("Un assistant IA qui te questionne et te corrige — il ne fait jamais le devoir à ta place.")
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
                .frame(minHeight: 220, maxHeight: 420)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 8) {
                    ForEach(CHIPS, id: \.0) { label, text in
                        Button(label == "quiz" ? "Fais-moi un quiz"
                               : label == "plan" ? "Vérifie mon plan"
                               : label == "devoir" ? "Analyse mon dernier devoir"
                               : "Où j'en suis dans mes notes ?") {
                            store.sendChat(text)
                        }
                        .secondaryButton()
                    }
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextEditor(text: $input)
                        .frame(minHeight: 52, maxHeight: 120)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
                    Button {
                        Task {
                            if store.speech.recognizer.isRecording {
                                store.speech.recognizer.stop()
                                let dictée = store.speech.recognizer.transcript
                                if !dictée.isEmpty {
                                    input = dictée
                                    if store.settings.mode == "vocal" {
                                        input = ""
                                        store.sendChat(dictée)
                                    }
                                }
                            } else {
                                await store.speech.recognizer.start()
                            }
                        }
                    } label: {
                        Label(store.speech.recognizer.isRecording ? "Stop" : "Parler", systemImage: "mic.fill")
                    }
                    .secondaryButton(store.speech.recognizer.isRecording ? AppTheme.warn : AppTheme.accent)
                    Button("Envoyer") {
                        store.sendChat(input)
                        input = ""
                    }
                    .primaryButton()
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.chatSending)
                }
                if !store.speech.recognizer.errorMessage.isEmpty {
                    Text(store.speech.recognizer.errorMessage).font(.footnote).foregroundColor(AppTheme.warn)
                }

                if !store.lastPromptForCopy.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Prompt à copier dans Le Chat").font(.system(size: 17, weight: .bold))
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
                    Button("Lire à voix haute") {
                        store.speech.speak(message.text, settings: store.settings, apiKey: KeychainHelper.load())
                    }
                    .font(.footnote)
                    .secondaryButton()
                }
            }
            if message.role == .assistant { Spacer() }
        }
    }
}
