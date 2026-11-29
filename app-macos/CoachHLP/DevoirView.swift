import SwiftUI

struct DevoirView: View {
    @Environment(AppStore.self) var store: AppStore
    var navigate: (Onglet) -> Void

    @State private var enonce = ""
    @State private var texte = ""
    @State private var copie = ""
    @State private var correction = ""
    @State private var note = ""
    @State private var prompt = ""
    @State private var copied = false

    var generatedPrompt: String {
        promptDevoir(enonce: enonce, texte: texte, copie: copie, correction: correction, note: note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                Text("Analyser un devoir corrigé")
                    .displayFont(19, .bold)
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                field("Énoncé du devoir", text: $enonce, height: 80)
                field("Texte étudié (si interprétation / explication de texte)", text: $texte, height: 100)
                field("Ma copie", text: $copie, height: 140)
                field("Correction / annotations du professeur", text: $correction, height: 100)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Note obtenue (sur 20)").foregroundColor(AppTheme.muted).font(.subheadline)
                    TextField("ex. 10", text: $note)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                }
                HStack(spacing: 10) {
                    Button("Générer le prompt") {
                        prompt = generatedPrompt
                    }
                    .primaryButton()
                    Button(copied ? "Copié !" : "Copier") {
                        let text = prompt.isEmpty ? generatedPrompt : prompt
                        prompt = text
                        copyToClipboard(text)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    }
                    .secondaryButton()
                    Button("Envoyer au Coach") {
                        let text = prompt.isEmpty ? generatedPrompt : prompt
                        prompt = text
                        navigate(.coach)
                        store.sendChat(text)
                    }
                    .primaryButton(AppTheme.ok, dark: Color(hex: 0x4a7038))
                }
                if !prompt.isEmpty {
                    Text("Prompt généré").foregroundColor(AppTheme.muted).font(.subheadline)
                    Text(prompt)
                        .font(.system(size: 13, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 200)
                        .background(Color(hex: 0xfaf9f5))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
                        .cornerRadius(10)
                }
            }
            .card()
        }
    }

    func field(_ label: String, text: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).foregroundColor(AppTheme.muted).font(.subheadline)
            TextEditor(text: text)
                .frame(height: height)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
        }
    }
}
