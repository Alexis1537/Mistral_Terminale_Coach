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
        case .devoir: return "Ajoute ou dicte une question sur ce devoir, ou clique sur Envoyer…"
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

/// Bandeau compact pour la conversation vocale mains libres (coexiste avec les vignettes et la saisie).
private struct CompactLiveVoiceStrip: View {
    let state: VoiceConversationState
    let liveTranscript: String
    let hasAttachedPages: Bool
    let onCommitNow: () -> Void
    let onInterrupt: () -> Void

    @State private var startedAt = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TimelineView(.periodic(from: startedAt, by: 0.16)) { context in
                let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                let phase = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 8) {
                    Circle()
                        .fill(state == .listening ? AppTheme.warn : AppTheme.accent)
                        .frame(width: 8, height: 8)
                        .scaleEffect(1.0 + 0.22 * sin(phase * 5))
                    Text(state.label)
                        .font(.caption.weight(.bold))
                        .foregroundColor(AppTheme.ink)
                        .accessibilityIdentifier("voiceState")
                    Text(fmtTime(elapsed))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(AppTheme.muted)

                    HStack(alignment: .center, spacing: 2.5) {
                        ForEach(0..<10, id: \.self) { index in
                            let active = (state == .listening || state == .speaking)
                            let wave = active
                                ? 0.25 + 0.75 * abs(sin(phase * 4.0 + Double(index) * 0.55))
                                : 0.2
                            Capsule()
                                .fill(state == .listening ? AppTheme.accent.opacity(0.75) : AppTheme.accentDark.opacity(0.55))
                                .frame(width: 2.5, height: max(4, CGFloat(wave) * 16))
                        }
                    }
                    .frame(height: 18)

                    if hasAttachedPages && state == .listening {
                        Text("Parle : tes pages partiront avec ta question")
                            .font(.caption2)
                            .foregroundColor(AppTheme.accentDark)
                            .lineLimit(1)
                    }

                    Spacer()

                    if state == .speaking {
                        Button {
                            onInterrupt()
                        } label: {
                            Label("Interrompre", systemImage: "stop.circle.fill")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(AppTheme.warnSoft)
                                .foregroundColor(AppTheme.warn)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("voiceInterrupt")
                    }
                }
            }

            if !liveTranscript.isEmpty {
                HStack(spacing: 8) {
                    Text("« \(liveTranscript) »")
                        .font(.footnote)
                        .italic()
                        .foregroundColor(AppTheme.ink)
                        .lineLimit(2)
                        .accessibilityIdentifier("voiceLiveTranscript")
                    Spacer()
                    Button("Envoyer maintenant") {
                        onCommitNow()
                    }
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("voiceCommitNow")
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(AppTheme.accentSoft.opacity(0.72))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppTheme.accent.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
/// - Style 21st.dev @jahed/ai-prompt-box adapté StudyBloom ;
/// - Les vignettes multi-pages RESTENT TOUJOURS VISIBLES (même pendant la dictée ou la conversation vocale) ;
/// - Distinction nette entre **Dicter** (alternative à la saisie clavier, grisée en mode conversation)
///   et **Conversation vocale** (couche mains libres dans l'en-tête) ;
/// - Mise en valeur douce du bouton d'import quand le coach demande des pages ou photos.
struct CoachPromptBox: View {
    @Binding var input: String
    @Binding var attachedPages: [PackagedPage]
    @Binding var manualGradeText: String
    @Binding var activeMode: CoachComposerMode?
    let isBusy: Bool
    let processingMessage: String
    let warningMessage: String
    let voiceState: VoiceConversationState
    let liveTranscript: String
    let isDictating: Bool
    let dictationTranscript: String
    let highlightUpload: Bool
    let onPickerOpening: () -> Void
    let onPickerClosed: () -> Void
    let onAddPhotosItems: ([PhotosPickerItem]) -> Void
    let onImportFiles: () -> Void
    let onDropURLs: ([URL]) -> Void
    let onSubmit: () -> Void
    let onToggleDictation: () -> Void
    let onCommitVoice: () -> Void
    let onInterruptSpeech: () -> Void

    @State private var showPhotosPicker = false
    @State private var showAttachPopover = false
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
        if isDictating { return AppTheme.accent }
        if voiceState != .off { return AppTheme.warn.opacity(0.6) }
        if highlightUpload && attachedPages.isEmpty { return AppTheme.accent.opacity(0.75) }
        if let mode = activeMode { return mode.tint.opacity(0.55) }
        return AppTheme.line
    }

    private var placeholderText: String {
        if let mode = activeMode { return mode.placeholder }
        if !attachedPages.isEmpty {
            return "Écris ou dicte une question sur ces pages, ou clique sur la flèche pour analyser…"
        }
        return "Écris ta question, dicte-la ou importe les photos de ton devoir…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Bandeau de vignettes multi-pages — TOUJOURS VISIBLE même pendant la voix / dictée !
            if !attachedPages.isEmpty {
                attachedPagesStrip
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 2. Invitation contextuelle quand le coach demande des pages OU quand mode Devoir est actif
            if attachedPages.isEmpty && (activeMode == .devoir || highlightUpload) {
                HStack(spacing: 8) {
                    if highlightUpload && activeMode != .devoir {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.bold))
                            .foregroundColor(AppTheme.accentDark)
                        Text("Le coach attend tes pages :")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.accentDark)
                    }
                    Button {
                        onPickerOpening()
                        showPhotosPicker = true
                    } label: {
                        Label("Importer des photos (iPhone)", systemImage: "photo.on.rectangle.angled")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(AppTheme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("devoirPickPhotosButton")

                    #if os(macOS)
                    Button {
                        onImportFiles()
                    } label: {
                        Label("Importer un PDF…", systemImage: "doc.badge.plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AppTheme.accentSoft.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .transition(.opacity)
            }

            // 3. Bandeau compact de conversation vocale mains libres (coexiste avec le champ & les pages)
            if voiceState != .off {
                CompactLiveVoiceStrip(
                    state: voiceState,
                    liveTranscript: liveTranscript,
                    hasAttachedPages: !attachedPages.isEmpty,
                    onCommitNow: onCommitVoice,
                    onInterrupt: onInterruptSpeech
                )
                .transition(.opacity)
            }

            // 4. Champ de saisie texte (curseur et placeholder alignés au pixel près sur macOS & iOS)
            ZStack(alignment: .topLeading) {
                if input.isEmpty {
                    Text(placeholderText)
                        .font(.system(size: 15))
                        .foregroundColor(AppTheme.muted.opacity(0.75))
                        #if os(macOS)
                        .padding(.leading, 9)
                        .padding(.trailing, 8)
                        .padding(.top, 6)
                        #else
                        .padding(.leading, 9)
                        .padding(.trailing, 8)
                        .padding(.top, 10)
                        #endif
                        .allowsHitTesting(false)
                }
                TextEditor(text: $input)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 42, maxHeight: 120)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                    .disabled(isBusy)
            }

            // 5. Indicateur de dictée rapide en cours (remplit directement le champ ci-dessus)
            if isDictating {
                HStack(spacing: 8) {
                    Circle()
                        .fill(AppTheme.warn)
                        .frame(width: 8, height: 8)
                    Text(dictationTranscript.isEmpty
                         ? "Dictée active — parle pour remplir le champ, puis clique sur « Terminer » ou sur la flèche."
                         : "Dictée en cours : « \(dictationTranscript) »")
                        .font(.caption)
                        .foregroundColor(AppTheme.accentDark)
                        .lineLimit(2)
                    Spacer()
                    Button("Terminer") {
                        onToggleDictation()
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.accentSoft.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // 6. Progression Mistral (assemblage PDF / OCR / déchiffrage manuscrit) ou avertissement
            if !processingMessage.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(processingMessage)
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppTheme.accentDark)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AppTheme.accentSoft.opacity(0.65))
                .clipShape(Capsule())
            } else if !warningMessage.isEmpty {
                Text(warningMessage)
                    .font(.caption)
                    .foregroundColor(AppTheme.warn)
                    .padding(.horizontal, 6)
            }

            // 7. Barre d'actions inférieure (style @jahed/ai-prompt-box)
            HStack(spacing: 6) {
                // Trombone unifié (Button + Popover : toujours parfaitement visible sur macOS)
                Button {
                    showAttachPopover = true
                } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor((!attachedPages.isEmpty || highlightUpload) ? AppTheme.accentDark : AppTheme.ink.opacity(0.72))
                        .frame(width: 34, height: 34)
                        .background((!attachedPages.isEmpty || highlightUpload) ? AppTheme.accentSoft : AppTheme.accentSoft.opacity(0.45))
                        .overlay(
                            Circle().stroke(
                                highlightUpload && attachedPages.isEmpty ? AppTheme.accent : AppTheme.line,
                                lineWidth: highlightUpload && attachedPages.isEmpty ? 1.6 : 1
                            )
                        )
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(isBusy ? 0.45 : 1.0)
                .disabled(isBusy)
                .help("Joindre des photos depuis ta Photothèque (iPhone) ou un PDF")
                .accessibilityLabel("Joindre des photos ou un PDF")
                .accessibilityIdentifier("promptAttachMenu")
                .popover(isPresented: $showAttachPopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            showAttachPopover = false
                            onPickerOpening()
                            showPhotosPicker = true
                        } label: {
                            Label("Importer des photos (Photothèque / iPhone)", systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(AppTheme.accentSoft.opacity(0.45))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        #if os(macOS)
                        Button {
                            showAttachPopover = false
                            onImportFiles()
                        } label: {
                            Label("Importer un PDF ou des fichiers…", systemImage: "doc.badge.plus")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        #endif
                    }
                    .padding(10)
                    .frame(width: 300)
                    .background(AppTheme.card)
                }

                PromptBoxDivider()

                // 3 pilules de mode animées (Devoir | Quiz | Plan)
                modeToggleButton(.devoir)
                PromptBoxDivider()
                modeToggleButton(.quiz)
                PromptBoxDivider()
                modeToggleButton(.plan)

                Spacer()

                // Dictée rapide (alternative claire au clavier — grisée lorsque la Conversation vocale est active)
                Button {
                    onToggleDictation()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isDictating ? "stop.circle.fill" : "mic.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(isDictating ? "Arrêter" : "Dicter")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(
                        voiceState != .off
                            ? Color.gray.opacity(0.10)
                            : (isDictating ? AppTheme.warnSoft : AppTheme.accentSoft.opacity(0.7))
                    )
                    .foregroundColor(
                        voiceState != .off
                            ? AppTheme.muted.opacity(0.55)
                            : (isDictating ? AppTheme.warn : AppTheme.accentDark)
                    )
                    .overlay(
                        Capsule().stroke(
                            isDictating ? AppTheme.warn.opacity(0.65) : AppTheme.line,
                            lineWidth: 1
                        )
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isBusy || voiceState != .off)
                .help(voiceState != .off
                      ? "La conversation vocale mains libres utilise déjà le micro"
                      : "Dicter ta question dans le champ texte (compatible avec les photos jointes)")
                .accessibilityLabel(isDictating ? "Arrêter la dictée" : "Dicter dans le champ")
                .accessibilityIdentifier("voiceDictateButton")

                // Bouton circulaire Envoyer (⌘↩)
                Button {
                    onSubmit()
                } label: {
                    Group {
                        if isBusy {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(isBusy ? AppTheme.accent.opacity(0.75) : (hasContent ? AppTheme.accent : AppTheme.accent.opacity(0.35)))
                    .clipShape(Circle())
                    .shadow(color: AppTheme.accentDark.opacity(hasContent && !isBusy ? 0.28 : 0), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(isBusy || !hasContent)
                .help(attachedPages.isEmpty ? "Envoyer (⌘↩)" : "Envoyer tes pages et ta question à Mistral (⌘↩)")
                .accessibilityLabel("Envoyer")
                .accessibilityIdentifier("promptSendButton")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(borderColor, lineWidth: isDropTargeted || highlightUpload ? 1.8 : 1.35)
        )
        .shadow(
            color: AppTheme.accentDark.opacity(isDropTargeted ? 0.22 : 0.11),
            radius: isDropTargeted ? 18 : 14,
            y: 6
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: activeMode)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: attachedPages.count)
        .animation(.easeInOut(duration: 0.2), value: voiceState)
        .animation(.easeInOut(duration: 0.2), value: isDictating)
        .photosPicker(
            isPresented: $showPhotosPicker,
            selection: $pickerItems,
            maxSelectionCount: 20,
            selectionBehavior: .ordered,
            matching: .images
        )
        .onChange(of: showPhotosPicker) { _, isPresented in
            if !isPresented {
                onPickerClosed()
            }
        }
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
                        ZStack {
                            pagePlatformImage(page.jpegData)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 70, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(AppTheme.line, lineWidth: 1)
                                )
                                .onTapGesture {
                                    previewTarget = (page, idx)
                                }

                            VStack {
                                // Haut : numéro de page à gauche (jamais tronqué), bouton supprimer à droite
                                HStack {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(minWidth: 18, minHeight: 18)
                                        .padding(.horizontal, 4)
                                        .background(AppTheme.accent)
                                        .clipShape(Capsule())
                                    Spacer()
                                    Button {
                                        attachedPages.remove(at: idx)
                                        if attachedPages.isEmpty {
                                            manualGradeText = ""
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.white)
                                            .frame(width: 18, height: 18)
                                            .background(Color.black.opacity(0.68))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Retirer cette page")
                                }
                                Spacer()
                                // Bas : flèches d'ordre uniquement (centrées, bien espacées)
                                if attachedPages.count > 1 {
                                    HStack(spacing: 6) {
                                        if idx > 0 {
                                            Button {
                                                attachedPages.swapAt(idx, idx - 1)
                                            } label: {
                                                Image(systemName: "chevron.left")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .frame(width: 20, height: 20)
                                                    .background(Color.black.opacity(0.62))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Déplacer avant")
                                        }
                                        Spacer()
                                        if idx < attachedPages.count - 1 {
                                            Button {
                                                attachedPages.swapAt(idx, idx + 1)
                                            } label: {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .frame(width: 20, height: 20)
                                                    .background(Color.black.opacity(0.62))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Déplacer après")
                                        }
                                    }
                                }
                            }
                            .padding(4)
                            .frame(width: 70, height: 88)
                        }
                    }

                    Button {
                        onPickerOpening()
                        showPhotosPicker = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .semibold))
                            Text("Page")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundColor(AppTheme.accentDark)
                        .frame(width: 64, height: 88)
                        .background(AppTheme.accentSoft.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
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

            HStack(spacing: 8) {
                Text("\(attachedPages.count) page\(attachedPages.count > 1 ? "s" : "") jointe\(attachedPages.count > 1 ? "s" : "")")
                    .font(.caption.weight(.medium))
                    .foregroundColor(AppTheme.muted)

                // Champ discret et optionnel pour préciser sa note avant l'envoi (#90)
                let parsedManual = parseManualGradeInput(manualGradeText)
                HStack(spacing: 4) {
                    Text("Note")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(parsedManual != nil ? Color(hex: 0x15803d) : AppTheme.accentDark)
                    TextField("opt.", text: $manualGradeText)
                        .textFieldStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .frame(width: 40)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(parsedManual != nil ? Color(hex: 0x22c55e).opacity(0.65) : AppTheme.line, lineWidth: 1)
                        )
                        .disabled(isBusy)
                        .accessibilityIdentifier("homeworkManualGradeField")
                    Text("/20")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppTheme.muted)
                    if parsedManual != nil {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: 0x16a34a))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(parsedManual != nil ? Color(hex: 0xecfdf5) : AppTheme.accentSoft.opacity(0.55))
                .overlay(
                    Capsule().stroke(
                        parsedManual != nil ? Color(hex: 0x22c55e).opacity(0.45) : AppTheme.accent.opacity(0.25),
                        lineWidth: 1
                    )
                )
                .clipShape(Capsule())
                .help("Optionnel : indique ta note sur 20 si elle est peu lisible (sinon Mistral la lit automatiquement).")

                Spacer()
                Button("Tout retirer") {
                    attachedPages.removeAll()
                    manualGradeText = ""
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
