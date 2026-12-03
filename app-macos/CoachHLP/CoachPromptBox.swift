import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Modes rapides intégrés à la barre du Coach (inspirés de 21st.dev @jahed/ai-prompt-box,
/// adaptés au style StudyBloom / kawaii v3 et aux usages HLP de Claudia).
enum CoachComposerMode: String, Equatable {
    case devoir
    case quiz
    case plan

    var label: String {
        switch self {
        case .devoir: return "Devoir"
        case .quiz: return "Quiz"
        case .plan: return "Plan"
        }
    }

    var icon: String {
        switch self {
        case .devoir: return "doc.text.magnifyingglass"
        case .quiz: return "brain.head.profile"
        case .plan: return "list.bullet.indent"
        }
    }

    var tint: Color {
        switch self {
        case .devoir: return AppTheme.accent
        case .quiz: return Color(hex: 0x0ea5e9)
        case .plan: return Color(hex: 0xf97316)
        }
    }

    var placeholder: String {
        switch self {
        case .devoir: return "Ajoute une question sur ce devoir, ou envoie directement…"
        case .quiz: return "Sur quel thème ou notion veux-tu un quiz ? (ou envoie pour un quiz HLP)"
        case .plan: return "Colle ou décris ta problématique et ton plan à vérifier…"
        }
    }
}

/// Séparateur vertical dégradé signature du composant @jahed/ai-prompt-box.
private struct PromptBoxDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, AppTheme.accent.opacity(0.45), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1.5, height: 20)
            .clipShape(Capsule())
            .padding(.horizontal, 2)
    }
}

/// Visualiseur vocal intégré dans la boîte d'interaction pendant la conversation mains libres.
private struct PromptVoiceVisualizer: View {
    let state: VoiceConversationState
    let liveTranscript: String
    let onCommitNow: () -> Void
    let onInterrupt: () -> Void

    @State private var startedAt = Date()

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.periodic(from: startedAt, by: 0.14)) { context in
                let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                let phase = context.date.timeIntervalSinceReferenceDate
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(state == .listening ? AppTheme.warn : AppTheme.accent)
                            .frame(width: 8, height: 8)
                            .scaleEffect(1.0 + 0.25 * sin(phase * 5))
                        Text(state.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.ink)
                            .accessibilityIdentifier("voiceState")
                        Text(fmtTime(elapsed))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(AppTheme.muted)
                        Spacer()
                        if state == .speaking {
                            Button {
                                onInterrupt()
                            } label: {
                                Label("Interrompre", systemImage: "stop.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.warnSoft)
                                    .foregroundColor(AppTheme.warn)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("voiceInterrupt")
                        }
                    }

                    HStack(alignment: .center, spacing: 3) {
                        ForEach(0..<28, id: \.self) { index in
                            let active = (state == .listening || state == .speaking)
                            let wave = active
                                ? 0.25 + 0.75 * abs(sin(phase * 3.8 + Double(index) * 0.48))
                                : 0.18
                            Capsule()
                                .fill(
                                    state == .listening
                                        ? AppTheme.accent.opacity(0.65)
                                        : AppTheme.accentDark.opacity(0.55)
                                )
                                .frame(width: 3, height: max(5, CGFloat(wave) * 28))
                        }
                    }
                    .frame(height: 30)
                    .frame(maxWidth: .infinity)
                }
            }

            if !liveTranscript.isEmpty {
                HStack(spacing: 8) {
                    Text("« \(liveTranscript) »")
                        .font(.footnote)
                        .italic()
                        .foregroundColor(AppTheme.ink)
                        .lineLimit(3)
                        .accessibilityIdentifier("voiceLiveTranscript")
                    Spacer()
                    Button("Envoyer maintenant") {
                        onCommitNow()
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("voiceCommitNow")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AppTheme.accentSoft.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .onAppear { startedAt = Date() }
    }
}

/// Aperçu grand format d'une page jointe (équivalent SwiftUI d'`ImageViewDialog`).
private struct PagePreviewSheet: View {
    let page: PackagedPage
    let pageNumber: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Page \(pageNumber) — \(page.label)")
                    .displayFont(16, .semibold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(AppTheme.muted)
                }
                .buttonStyle(.plain)
            }
            Divider()
            ScrollView {
                pagePlatformImage(page.jpegData)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(16)
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 620)
        #endif
        .background(AppTheme.card)
    }
}

/// Convertit un JPEG normalisé en `Image` SwiftUI (macOS & iOS).
func pagePlatformImage(_ data: Data) -> Image {
    #if os(macOS)
    if let ns = NSImage(data: data) {
        return Image(nsImage: ns)
    }
    #elseif os(iOS)
    if let ui = UIImage(data: data) {
        return Image(uiImage: ui)
    }
    #endif
    return Image(systemName: "doc.text.image")
}

/// Boîte d'interaction unifiée du Coach HLP :
/// réplique la structure épurée de 21st.dev (@jahed/ai-prompt-box) dans la palette StudyBloom,
/// avec import multi-pages ordonné depuis Photos (iPhone synchronisé via iCloud) ou fichiers/PDF,
/// glisser-déposer, modes animés (Devoir / Quiz / Plan) et conversation vocale intégrée.
struct CoachPromptBox: View {
    @Binding var input: String
    @Binding var attachedPages: [PackagedPage]
    @Binding var activeMode: CoachComposerMode?
    let isBusy: Bool
    let processingMessage: String
    let warningMessage: String
    let voiceState: VoiceConversationState
    let liveTranscript: String
    let onAddPhotosItems: ([PhotosPickerItem]) -> Void
    let onImportFiles: () -> Void
    let onDropURLs: ([URL]) -> Void
    let onSubmit: () -> Void
    let onToggleVoice: () -> Void
    let onCommitVoice: () -> Void
    let onInterruptSpeech: () -> Void

    @State private var showPhotosPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isDropTargeted = false
    @State private var previewTarget: (page: PackagedPage, index: Int)?

    private var hasContent: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !attachedPages.isEmpty
            || activeMode == .quiz
    }

    private var borderColor: Color {
        if isDropTargeted { return AppTheme.accent }
        if voiceState != .off { return AppTheme.warn.opacity(0.65) }
        if let mode = activeMode { return mode.tint.opacity(0.55) }
        return AppTheme.line
    }

    private var placeholderText: String {
        if let mode = activeMode { return mode.placeholder }
        if !attachedPages.isEmpty {
            return "Ajoute une question sur ces pages, ou clique sur la flèche pour analyser…"
        }
        return "Pose ta question ou importe les photos de ton devoir…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Bandeau de vignettes multi-pages (visible dès qu'au moins une page est jointe)
            if !attachedPages.isEmpty && voiceState == .off {
                attachedPagesStrip
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 2. Aide directe si mode Devoir actif et aucune page encore importée
            if activeMode == .devoir && attachedPages.isEmpty && voiceState == .off {
                HStack(spacing: 8) {
                    Button {
                        showPhotosPicker = true
                    } label: {
                        Label("Choisir les photos du devoir", systemImage: "photo.on.rectangle.angled")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.accentSoft)
                            .foregroundColor(AppTheme.accentDark)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("devoirPickPhotosButton")

                    #if os(macOS)
                    Button {
                        onImportFiles()
                    } label: {
                        Label("Importer un PDF…", systemImage: "doc.badge.plus")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Color(hex: 0xfaf9f5))
                            .foregroundColor(AppTheme.ink)
                            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("devoirImportPDFButton")
                    #endif

                    Spacer()
                }
                .padding(.horizontal, 4)
                .transition(.opacity)
            }

            // 3. Zone centrale : champ texte auto-extensible OU visualiseur vocal en place
            if voiceState != .off {
                PromptVoiceVisualizer(
                    state: voiceState,
                    liveTranscript: liveTranscript,
                    onCommitNow: onCommitVoice,
                    onInterrupt: onInterruptSpeech
                )
                .transition(.opacity)
            } else {
                ZStack(alignment: .topLeading) {
                    if input.isEmpty {
                        Text(placeholderText)
                            .font(.system(size: 15))
                            .foregroundColor(AppTheme.muted.opacity(0.75))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $input)
                        .font(.system(size: 15))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 44, maxHeight: 128)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .disabled(isBusy)
                }
            }

            // 4. Progression Mistral (assemblage PDF / OCR / déchiffrage manuscrit) ou avertissement
            if !processingMessage.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(processingMessage)
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppTheme.accentDark)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AppTheme.accentSoft.opacity(0.65))
                .clipShape(Capsule())
            } else if !warningMessage.isEmpty {
                Text(warningMessage)
                    .font(.caption)
                    .foregroundColor(AppTheme.warn)
                    .padding(.horizontal, 6)
            }

            // 5. Barre d'actions inférieure (style @jahed/ai-prompt-box)
            HStack(spacing: 6) {
                if voiceState == .off {
                    // Trombone unifié : Photos iPhone (multi-sélection ordonnée) ou PDF/Fichiers
                    Menu {
                        Button {
                            showPhotosPicker = true
                        } label: {
                            Label("Importer des photos (Photothèque / iPhone)", systemImage: "photo.on.rectangle.angled")
                        }
                        #if os(macOS)
                        Button {
                            onImportFiles()
                        } label: {
                            Label("Importer un PDF ou des fichiers…", systemImage: "doc.badge.plus")
                        }
                        #endif
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(attachedPages.isEmpty ? AppTheme.muted : AppTheme.accentDark)
                            .frame(width: 34, height: 34)
                            .background(attachedPages.isEmpty ? Color.clear : AppTheme.accentSoft)
                            .clipShape(Circle())
                    }
                    #if os(macOS)
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    #endif
                    .fixedSize()
                    .disabled(isBusy)
                    .help("Joindre des photos depuis ta Photothèque (iPhone) ou un PDF")
                    .accessibilityLabel("Joindre des photos ou un PDF")
                    .accessibilityIdentifier("promptAttachMenu")

                    PromptBoxDivider()

                    // 3 pilules de mode animées (Devoir | Quiz | Plan)
                    modeToggleButton(.devoir)
                    PromptBoxDivider()
                    modeToggleButton(.quiz)
                    PromptBoxDivider()
                    modeToggleButton(.plan)
                } else {
                    Text("Conversation vocale active")
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppTheme.muted)
                        .padding(.leading, 6)
                }

                Spacer()

                // Bouton micro toujours accessible (et combiné au bouton circulaire quand le champ est vide)
                if voiceState != .off {
                    Button {
                        onToggleVoice()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(AppTheme.warn)
                            .frame(width: 36, height: 36)
                            .background(AppTheme.warnSoft)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Arrêter la conversation vocale")
                    .accessibilityLabel("Arrêter la conversation")
                    .accessibilityIdentifier("voiceToggle")
                } else {
                    if hasContent {
                        Button {
                            onToggleVoice()
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(AppTheme.muted)
                                .frame(width: 34, height: 34)
                                .background(AppTheme.accentSoft.opacity(0.6))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        .help("Parler avec le coach")
                        .accessibilityLabel("Conversation vocale")
                        .accessibilityIdentifier("voiceToggle")

                        Button {
                            onSubmit()
                        } label: {
                            Group {
                                if isBusy {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(.white)
                                }
                            }
                            .frame(width: 36, height: 36)
                            .background(AppTheme.accent)
                            .clipShape(Circle())
                            .shadow(color: AppTheme.accentDark.opacity(0.28), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(isBusy)
                        .help(attachedPages.isEmpty ? "Envoyer (⌘↩)" : "Analyser ces pages avec Mistral (⌘↩)")
                        .accessibilityLabel("Envoyer")
                        .accessibilityIdentifier("promptSendButton")
                    } else {
                        Button {
                            onToggleVoice()
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(AppTheme.accent)
                                .clipShape(Circle())
                                .shadow(color: AppTheme.accentDark.opacity(0.28), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        .help("Démarrer la conversation vocale mains libres")
                        .accessibilityLabel("Conversation vocale")
                        .accessibilityIdentifier("voiceToggle")
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(borderColor, lineWidth: isDropTargeted ? 2 : 1.35)
        )
        .shadow(
            color: AppTheme.accentDark.opacity(isDropTargeted ? 0.22 : 0.11),
            radius: isDropTargeted ? 18 : 14,
            y: 6
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: activeMode)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: attachedPages.count)
        .animation(.easeInOut(duration: 0.2), value: voiceState)
        .photosPicker(
            isPresented: $showPhotosPicker,
            selection: $pickerItems,
            maxSelectionCount: 20,
            selectionBehavior: .ordered,
            matching: .images
        )
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            pickerItems = []
            onAddPhotosItems(picked)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .sheet(isPresented: Binding(
            get: { previewTarget != nil },
            set: { if !$0 { previewTarget = nil } }
        )) {
            if let target = previewTarget {
                PagePreviewSheet(page: target.page, pageNumber: target.index + 1)
            }
        }
    }

    // MARK: - Sous-vues

    private func modeToggleButton(_ mode: CoachComposerMode) -> some View {
        let isSelected = activeMode == mode
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                activeMode = isSelected ? nil : mode
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: mode.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(isSelected ? mode.tint : AppTheme.muted)
                if isSelected {
                    Text(mode.label)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(mode.tint)
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale(scale: 0.88)))
                }
            }
            .padding(.horizontal, isSelected ? 10 : 7)
            .frame(height: 32)
            .background(isSelected ? mode.tint.opacity(0.13) : Color.clear)
            .overlay(
                Capsule().stroke(isSelected ? mode.tint.opacity(0.85) : Color.clear, lineWidth: 1.2)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .help(mode.label)
        .accessibilityLabel(mode.label)
        .accessibilityIdentifier("mode_\(mode.rawValue)")
    }

    private var attachedPagesStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(attachedPages.enumerated()), id: \.element.id) { idx, page in
                        ZStack(alignment: .topTrailing) {
                            pagePlatformImage(page.jpegData)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 66, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(AppTheme.line, lineWidth: 1)
                                )
                                .onTapGesture {
                                    previewTarget = (page, idx)
                                }

                            // Bouton supprimer
                            Button {
                                attachedPages.remove(at: idx)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 18, height: 18)
                                    .background(Color.black.opacity(0.68))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(4)
                            .help("Retirer cette page")

                            // Numéro de page + flèches d'ordre en bas
                            VStack {
                                Spacer()
                                HStack(spacing: 2) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.accent)
                                        .clipShape(Capsule())
                                    Spacer()
                                    if attachedPages.count > 1 {
                                        if idx > 0 {
                                            Button {
                                                attachedPages.swapAt(idx, idx - 1)
                                            } label: {
                                                Image(systemName: "chevron.left")
                                                    .font(.system(size: 8, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .frame(width: 16, height: 16)
                                                    .background(Color.black.opacity(0.6))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Déplacer avant")
                                        }
                                        if idx < attachedPages.count - 1 {
                                            Button {
                                                attachedPages.swapAt(idx, idx + 1)
                                            } label: {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 8, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .frame(width: 16, height: 16)
                                                    .background(Color.black.opacity(0.6))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Déplacer après")
                                        }
                                    }
                                }
                                .padding(4)
                            }
                            .frame(width: 66, height: 84)
                        }
                    }

                    // Tuile "+" pour ajouter d'autres pages
                    Button {
                        showPhotosPicker = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Page")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundColor(AppTheme.accentDark)
                        .frame(width: 62, height: 84)
                        .background(AppTheme.accentSoft.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4]))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .help("Ajouter d'autres pages depuis Photos")
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }

            HStack {
                Text("\(attachedPages.count) page\(attachedPages.count > 1 ? "s" : "") prête\(attachedPages.count > 1 ? "s" : "") — Mistral assemblera le document et lira les annotations du professeur.")
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
                Spacer()
                Button("Tout retirer") {
                    attachedPages.removeAll()
                }
                .font(.caption.weight(.medium))
                .foregroundColor(AppTheme.warn)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Glisser-déposer

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !matching.isEmpty else { return false }
        Task {
            var urls: [URL] = []
            for provider in matching {
                if let url = await loadFileURL(from: provider) {
                    urls.append(url)
                }
            }
            if !urls.isEmpty {
                await MainActor.run {
                    onDropURLs(urls)
                }
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
