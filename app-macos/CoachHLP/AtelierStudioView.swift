import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Studio plein écran « Atelier guidé 45 min » — parcours mono-colonne ultra-clair (1 écran = 1 action) (#65 / #72 / #75 / #77) :
/// 1. Préparer (Pourquoi + Ce que tu sauras faire + Sujet) → 2. Réfléchir (1 seule zone Coach + 3 pastilles de progression)
/// → 3. Rédiger (grande feuille calme + indice discret) → 4. Corriger (note /20 + micro-exercice + clôture).
struct AtelierStudioView: View {
    @Environment(AppStore.self) var store: AppStore
    let atelier: AtelierSession
    let onCollapseToWidgets: () -> Void
    let onSwitchToFreeSession: () -> Void

    @State private var prepabacPickerItems: [PhotosPickerItem] = []
    @State private var prepabacAppendPickerItems: [PhotosPickerItem] = []
    @State private var handwrittenPickerItems: [PhotosPickerItem] = []
    @State private var selectedPillID: String? = nil
    @State private var coachDraftInput = ""
    @State private var atelierBilanInput = ""
    @State private var showHandwrittenOCRPreview = false
    @State private var showAnnalePicker = false
    @State private var showPrepabacSectionStep1 = false
    @State private var showPrepabacPopover = false
    @State private var showEditablePrepNotes = false
    @State private var showPlanInStep3 = true

    private var timer: SessionTimer { store.sessionTimer }

    private var isPhilo: Bool { atelier.subject == .philo }

    private var accentPrimary: Color {
        isPhilo ? Color(hex: 0x4f46e5) : AppTheme.accent
    }

    private var accentDark: Color {
        isPhilo ? Color(hex: 0x3730a3) : AppTheme.accentDark
    }

    private var accentGradient: [Color] {
        isPhilo ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)] : [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
    }

    private var wordCount: Int {
        atelier.draftText.split { $0.isWhitespace || $0.isNewline }.count
    }

    private var recommendation: PrepabacRecommendation {
        atelier.prepabacRecommendation
    }

    private var selectedPill: PrepabacQuickPill? {
        let pills = recommendation.quickPills
        if let id = selectedPillID, let match = pills.first(where: { $0.id == id }) {
            return match
        }
        return pills.first
    }

    var body: some View {
        VStack(spacing: 0) {
            studioTopBar
            Divider().overlay(AppTheme.line.opacity(0.8))

            // Contenu principal plein écran en colonne centrale unique (1 écran = 1 action)
            Group {
                switch atelier.currentStep {
                case .preparer:
                    step1PrepareView
                case .reflechir:
                    step2WarmupView
                case .rediger:
                    step3WriteView
                case .debriefer:
                    step4DebriefView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !store.atelierStatusMessage.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(store.atelierStatusMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(accentDark)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.95))
                .overlay(Capsule().stroke(accentPrimary.opacity(0.35), lineWidth: 1))
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.06), radius: 8, y: 3)
                .padding(.bottom, 10)
            }
        }
        .background(
            LinearGradient(
                colors: [AppTheme.bgTop, AppTheme.bgMid, AppTheme.bgBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .onAppear {
            if atelierBilanInput.isEmpty, let next = atelier.evaluation?.nextMethodStep {
                atelierBilanInput = next
            }
            if atelier.prepabacAttachment != nil {
                showPrepabacSectionStep1 = true
            }
        }
        .onChange(of: atelier.evaluation?.nextMethodStep) { _, newValue in
            if atelierBilanInput.isEmpty, let newValue, !newValue.isEmpty {
                atelierBilanInput = newValue
            }
        }
        .onChange(of: store.speech.recognizer.transcript) { _, newValue in
            guard store.speech.recognizer.isRecording else { return }
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                coachDraftInput = trimmed
            }
        }
        .onChange(of: prepabacPickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            prepabacPickerItems = []
            let source = selectedPill?.suggestedSource ?? ""
            Task {
                var pages: [PackagedPage] = []
                for (idx, item) in picked.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: "Prépabac \(idx + 1)"))
                    }
                }
                if !pages.isEmpty {
                    showPrepabacSectionStep1 = true
                    await store.attachPrepabacPages(pages, sourceLabel: source, append: false)
                }
            }
        }
        .onChange(of: prepabacAppendPickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            prepabacAppendPickerItems = []
            let source = atelier.prepabacAttachment?.sourceLabel ?? selectedPill?.suggestedSource ?? ""
            Task {
                var pages: [PackagedPage] = []
                for (idx, item) in picked.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: "Prépabac suite \(idx + 1)"))
                    }
                }
                if !pages.isEmpty {
                    await store.attachPrepabacPages(pages, sourceLabel: source, append: true)
                }
            }
        }
        .onChange(of: handwrittenPickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            handwrittenPickerItems = []
            Task {
                var pages: [PackagedPage] = []
                for (idx, item) in picked.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: "Copie \(idx + 1)"))
                    }
                }
                if !pages.isEmpty {
                    await store.attachAtelierHandwrittenPages(pages)
                }
            }
        }
        .sheet(isPresented: $showAnnalePicker) {
            AnnalePickerSheet(
                subject: atelier.subject,
                currentCode: atelier.annale.code,
                completedCodes: Set(store.completedAtelierAnnaleCodes),
                preferredTheme: isPhilo ? store.settings.notionPhilo : store.settings.theme
            ) { chosen in
                store.swapActiveAtelierAnnale(to: chosen)
                showAnnalePicker = false
            }
        }
    }

    // MARK: - Barre supérieure épurée (Accueil · 4 étapes · Chrono doux · Menu ⋯)

    private var studioTopBar: some View {
        HStack(spacing: 8) {
            Button {
                store.speech.stop()
                onCollapseToWidgets()
            } label: {
                Label("Accueil", systemImage: "chevron.left")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.92))
                    .foregroundColor(accentDark)
                    .overlay(Capsule().stroke(accentPrimary.opacity(0.32), lineWidth: 1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .popPill()
            .fixedSize()
            .accessibilityIdentifier("atelierBackHomeButton")

            HStack(spacing: 5) {
                SubjectBadgePill(subject: atelier.subject)
                Text(atelier.skill.shortLabel)
                    .font(.caption.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .layoutPriority(0.5)

            Spacer(minLength: 4)

            // 4 étapes claires, compactes et jamais coupées
            HStack(spacing: 4) {
                ForEach(AtelierStep.allCases) { step in
                    let isCurrent = atelier.currentStep == step
                    let isDone = step.rawValue < atelier.currentStep.rawValue
                        || (step == .debriefer && atelier.evaluation != nil && atelier.currentStep == .debriefer)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            store.setActiveAtelierStep(step)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if isDone && !isCurrent {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .heavy))
                            } else {
                                Text("\(step.numero)")
                                    .font(.system(size: 10, weight: .heavy))
                                    .frame(width: 15, height: 15)
                                    .background(isCurrent ? Color.white.opacity(0.24) : accentPrimary.opacity(0.12))
                                    .clipShape(Circle())
                            }
                            Text(step.shortTitle)
                                .font(.caption.weight(isCurrent ? .bold : .semibold))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            isCurrent
                                ? AnyShapeStyle(LinearGradient(colors: accentGradient, startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(isDone ? Color(hex: 0xecfdf3) : Color.white.opacity(0.82))
                        )
                        .foregroundColor(isCurrent ? .white : (isDone ? Color(hex: 0x15803d) : AppTheme.ink))
                        .overlay(
                            Capsule().stroke(
                                isCurrent ? Color.clear : (isDone ? Color(hex: 0x86efac) : AppTheme.line),
                                lineWidth: 1
                            )
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()

                    if step != .debriefer {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(AppTheme.muted.opacity(0.55))
                    }
                }
            }
            .layoutPriority(2)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    timer.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: timer.running ? "pause.fill" : "play.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(timer.running ? accentPrimary : AppTheme.muted)
                        Text(fmtTime(timer.remaining))
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(AppTheme.ink)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.92))
                    .overlay(Capsule().stroke(timer.running ? accentPrimary.opacity(0.45) : AppTheme.line, lineWidth: 1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(timer.running ? "Mettre le chrono en pause" : "Lancer le chrono 45 min")
                .accessibilityIdentifier("sessionStartPauseButton")

                Menu {
                    Section("Sujet & exercice") {
                        Button {
                            showAnnalePicker = true
                        } label: {
                            Label("Choisir une autre annale…", systemImage: "books.vertical")
                        }

                        Button {
                            store.swapActiveAtelierAnnale()
                        } label: {
                            Label("Proposer un autre sujet neuf", systemImage: "shuffle")
                        }

                        Menu("Format d'exercice (\(atelier.exercisePart.shortLabel(for: atelier.subject)))") {
                            ForEach(AtelierExercisePart.allCases) { part in
                                Button {
                                    store.setActiveAtelierExercisePart(part)
                                } label: {
                                    if part == atelier.exercisePart {
                                        Label(part.label(for: atelier.subject), systemImage: "checkmark")
                                    } else {
                                        Text(part.label(for: atelier.subject))
                                    }
                                }
                            }
                        }
                    }

                    Section("Chrono & mode") {
                        Button {
                            timer.reset()
                        } label: {
                            Label("Réinitialiser le chrono", systemImage: "arrow.counterclockwise")
                        }

                        Button {
                            store.startTargetedAtelier(openSessionWidget: true)
                            store.showToast("Nouvel atelier proposé", subtitle: store.activeAtelier?.annale.annee, icon: "sparkles", style: .accent)
                        } label: {
                            Label("Nouvel atelier", systemImage: "arrow.clockwise")
                        }

                        Button {
                            onSwitchToFreeSession()
                        } label: {
                            Label("Passer en séance libre (chrono)", systemImage: "timer")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .foregroundColor(AppTheme.ink)
                        .frame(width: 28, height: 26)
                        .background(Color.white.opacity(0.92))
                        .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Circle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Options de l'atelier (changer de sujet, format, séance libre)")
                .accessibilityIdentifier("atelierOverflowMenu")
            }
            .layoutPriority(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.78))
    }

    // MARK: - ÉTAPE 1 : Préparer (Pourquoi + Ce que tu sauras faire + Sujet + Prépabac discret + Commencer)

    private var step1PrepareView: some View {
        let entry = store.skillProfile.entry(for: atelier.skill)

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 1. Le sens de l'exercice : Pourquoi (X) & Ce que tu sauras faire à la fin (Y) (#77)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        CatMascotView(size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text("Atelier · \(atelier.skill.label)")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(AppTheme.ink)
                                MasteryLevelBadge(level: entry.level)
                            }
                            Text("Séance guidée en 4 étapes (~45 min) menée par ton Coach")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        }
                    }

                    Divider().overlay(AppTheme.line.opacity(0.7))

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "target")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(accentPrimary)
                                .frame(width: 20)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pourquoi cet atelier ?")
                                    .font(.caption.weight(.heavy))
                                    .textCase(.uppercase)
                                    .foregroundColor(accentDark)
                                Text(atelier.whyThisAtelier)
                                    .font(store.settings.confort ? .body : .callout)
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(Color(hex: 0x15803d))
                                .frame(width: 20)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("À la fin de ces 45 minutes, tu sauras :")
                                    .font(.caption.weight(.heavy))
                                    .textCase(.uppercase)
                                    .foregroundColor(Color(hex: 0x15803d))
                                Text(atelier.learningOutcome)
                                    .font(store.settings.confort ? .body.weight(.medium) : .callout.weight(.medium))
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(accentPrimary.opacity(0.24), lineWidth: 1.2))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                // 2. Le sujet officiel du jour (grand, limpide)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("LE SUJET D'AUJOURD'HUI")
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(accentDark)
                        Text("·")
                            .foregroundColor(AppTheme.muted)
                        Text(atelier.annale.annee)
                            .font(.caption2.weight(.bold))
                            .foregroundColor(AppTheme.muted)
                        Text("·")
                            .foregroundColor(AppTheme.muted)
                        Text(atelier.exercisePart.shortLabel(for: atelier.subject))
                            .font(.caption2.weight(.bold))
                            .foregroundColor(accentDark)
                        Spacer()
                    }

                    Text(atelier.activeQuestion)
                        .font(.system(size: store.settings.confort ? 22 : 20, weight: .bold, design: .rounded))
                        .foregroundColor(AppTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 2)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(accentPrimary.opacity(0.32), lineWidth: 1.4))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: accentPrimary.opacity(0.07), radius: 14, y: 6)

                // 3. Tiroir Prépabac (discret, replié par défaut tant qu'aucune page n'est scannée)
                prepabacStep1Drawer

                // 4. Un seul bouton principal évident
                HStack {
                    Button {
                        showAnnalePicker = true
                    } label: {
                        Label("Changer de sujet", systemImage: "books.vertical")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.92))
                            .foregroundColor(AppTheme.muted)
                            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            store.setActiveAtelierStep(.reflechir, autoStartTimer: true)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text("Commencer avec le Coach")
                                .font(.callout.weight(.bold))
                            Image(systemName: "arrow.right")
                                .font(.callout.weight(.bold))
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 13)
                        .background(LinearGradient(colors: accentGradient, startPoint: .leading, endPoint: .trailing))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .shadow(color: accentPrimary.opacity(0.26), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .popPill(isFilled: true)
                    .accessibilityIdentifier("atelierStartStep2Button")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    private var prepabacStep1Drawer: some View {
        let pills = recommendation.quickPills
        let targetPill = selectedPill
        let firstRange = pills.first?.pageLabel ?? ""

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    showPrepabacSectionStep1.toggle()
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "book.pages.fill")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: 0x0284c7))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ajouter des pages de ton Prépabac (facultatif)")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(Color(hex: 0x0369a1))
                        if !showPrepabacSectionStep1 && atelier.prepabacAttachment == nil && !firstRange.isEmpty {
                            Text("Pages conseillées pour ce sujet : \(firstRange) · clique ici si tu as ton livre")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        }
                    }
                    Spacer()
                    if let prep = atelier.prepabacAttachment {
                        Label(
                            prep.containsModelAnswer
                                ? "Corrigé caché"
                                : "\(prep.pageCount) page\(prep.pageCount > 1 ? "s" : "") intégrée\(prep.pageCount > 1 ? "s" : "")",
                            systemImage: prep.containsModelAnswer ? "lock.fill" : "checkmark.circle.fill"
                        )
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(prep.containsModelAnswer ? Color(hex: 0xfffbeb) : Color(hex: 0xecfdf3))
                        .foregroundColor(prep.containsModelAnswer ? Color(hex: 0xb45309) : Color(hex: 0x15803d))
                        .clipShape(Capsule())
                    }
                    Image(systemName: showPrepabacSectionStep1 ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Color(hex: 0x0369a1))
                }
            }
            .buttonStyle(.plain)

            if showPrepabacSectionStep1 {
                Text("Choisis une fiche puis photographie **toutes les pages de la leçon** (par exemple les 2 pages d'une double-page, pas seulement la première) pour que le Coach ait le cours complet.")
                    .font(.caption)
                    .foregroundColor(AppTheme.ink.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(pills) { pill in
                        let isSelected = targetPill?.id == pill.id
                        Button {
                            selectedPillID = pill.id
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(pill.pageLabel)
                                        .font(.caption2.weight(.heavy))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(isSelected ? Color.white.opacity(0.24) : Color(hex: 0xe0f2fe))
                                        .foregroundColor(isSelected ? .white : Color(hex: 0x0369a1))
                                        .clipShape(Capsule())
                                    if pill.expectedPages > 1 {
                                        Text("\(pill.expectedPages) pages")
                                            .font(.system(size: 10, weight: .bold))
                                            .opacity(isSelected ? 0.92 : 0.72)
                                    }
                                    Spacer(minLength: 2)
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundColor(.white)
                                    }
                                }
                                Text(pill.label)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(isSelected ? Color(hex: 0x0284c7) : Color.white)
                            .foregroundColor(isSelected ? .white : AppTheme.ink)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(isSelected ? Color(hex: 0x0284c7) : Color(hex: 0x7dd3fc), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 10) {
                    let ctaText: String = {
                        if let p = targetPill, p.expectedPages > 1 {
                            return "Photographier les \(p.expectedPages) pages (\(p.pageLabel))"
                        } else if let p = targetPill {
                            return "Photographier \(p.pageLabel)"
                        }
                        return "Photographier les pages Prépabac"
                    }()

                    PhotosPicker(
                        selection: $prepabacPickerItems,
                        maxSelectionCount: 10,
                        selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        Label(ctaText, systemImage: "camera.viewfinder")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color(hex: 0x0284c7))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isScanningPrepabac)

                    #if os(macOS)
                    Button {
                        importFiles(forPrepabac: true, append: false)
                    } label: {
                        Label("PDF / Fichier", systemImage: "doc.badge.plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Color.white)
                            .foregroundColor(AppTheme.ink)
                            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isScanningPrepabac)
                    #endif

                    if !store.extraits.isEmpty {
                        Menu {
                            ForEach(store.extraits.reversed().prefix(8)) { ext in
                                Button(ext.source.isEmpty ? "Extrait du \(dateHeureFormatter.string(from: ext.date))" : ext.source) {
                                    Task { await store.attachSavedExtraitToAtelier(ext) }
                                }
                            }
                        } label: {
                            Label("Mes extraits", systemImage: "tray.full")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .foregroundColor(accentDark)
                                .overlay(Capsule().stroke(accentPrimary.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }

                if let prep = atelier.prepabacAttachment {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("Source lue : \(prep.sourceLabel) (\(prep.pageCount) page\(prep.pageCount > 1 ? "s" : ""))")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(AppTheme.ink)
                            Spacer()
                            PhotosPicker(
                                selection: $prepabacAppendPickerItems,
                                maxSelectionCount: 6,
                                selectionBehavior: .ordered,
                                matching: .images
                            ) {
                                Label("Ajouter une page", systemImage: "plus.circle")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(Color(hex: 0x0284c7))
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isScanningPrepabac)

                            Button {
                                store.togglePrepabacModelAnswerLock()
                            } label: {
                                Text(prep.containsModelAnswer ? "Corrigé verrouillé" : "Contient un corrigé ?")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(Color(hex: 0xb45309))
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.clearActiveAtelierPrepabac()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.muted)
                            }
                            .buttonStyle(.plain)
                            .help("Retirer ces pages Prépabac")
                        }

                        if let p = targetPill, p.expectedPages > prep.pageCount {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundColor(Color(hex: 0xb45309))
                                Text("Tu as scanné \(prep.pageCount) page alors que \(p.pageLabel) en compte \(p.expectedPages) : ajoute la page suivante pour que le Coach ait toute la leçon.")
                                    .font(.caption)
                                    .foregroundColor(Color(hex: 0x92400e))
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                PhotosPicker(
                                    selection: $prepabacAppendPickerItems,
                                    maxSelectionCount: 6,
                                    selectionBehavior: .ordered,
                                    matching: .images
                                ) {
                                    Text("+ Ajouter")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color(hex: 0xb45309))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(9)
                            .background(Color(hex: 0xfffbeb))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(hex: 0xfde68a), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        if let summary = atelier.prepabacSummary {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("REPÈRES EXTRAITS POUR TON ATELIER")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundColor(accentDark)
                                ForEach(summary.takeaways, id: \.self) { point in
                                    HStack(alignment: .top, spacing: 6) {
                                        Circle()
                                            .fill(Color(hex: 0x0284c7))
                                            .frame(width: 5, height: 5)
                                            .padding(.top, 6)
                                        Text(point)
                                            .font(.caption)
                                            .foregroundColor(AppTheme.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.92))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(15)
        .background(Color(hex: 0xf0f9ff))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(hex: 0xbae6fd), lineWidth: 1.1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - ÉTAPE 2 : Réfléchir (Colonne centrale UNIQUE : 1 endroit où lire, 1 endroit où répondre !) (#77)

    private var step2WarmupView: some View {
        let turns = atelier.turns(for: .reflechir)
        let isRecording = store.speech.recognizer.isRecording
        let hasProb = !atelier.prepNotes.problematique.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasAxes = !atelier.prepNotes.axes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasEx = !atelier.prepNotes.exemples.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let ready = atelier.readyToWriteSuggested || atelier.prepNotes.filledCount >= 2

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Rappel ultra-sobre du sujet + bouton Repères Prépabac en popover (zéro surcharge visuelle)
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ÉTAPE 2 · ON CONSTRUIT TON PLAN ENSEMBLE")
                                .font(.caption2.weight(.heavy))
                                .foregroundColor(accentDark)
                            Text(atelier.activeQuestion)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(AppTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if atelier.prepabacSummary != nil {
                            Button {
                                showPrepabacPopover.toggle()
                            } label: {
                                Label("Repères Prépabac", systemImage: "book.pages.fill")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color(hex: 0xf0f9ff))
                                    .foregroundColor(Color(hex: 0x0369a1))
                                    .overlay(Capsule().stroke(Color(hex: 0x7dd3fc), lineWidth: 1))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showPrepabacPopover, arrowEdge: .bottom) {
                                prepabacPopoverContent
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.92))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(accentPrimary.opacity(0.2), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                    // 2. Barre de progression à 3 pastilles (pas de 3 gros champs vides avec curseur concurrent !)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            prepProgressPill(number: 1, title: "Problématique", done: hasProb)
                            prepProgressPill(number: 2, title: "Mes axes", done: hasAxes)
                            prepProgressPill(number: 3, title: "Mes exemples", done: hasEx)
                            Spacer()
                            if !atelier.prepNotes.isEmpty || showEditablePrepNotes {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        showEditablePrepNotes.toggle()
                                    }
                                } label: {
                                    Label(showEditablePrepNotes ? "Masquer" : "Voir mes notes", systemImage: showEditablePrepNotes ? "chevron.up" : "pencil")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(accentDark)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if showEditablePrepNotes {
                            VStack(alignment: .leading, spacing: 8) {
                                compactEditableNoteRow(
                                    label: "1. Problématique",
                                    text: Binding(
                                        get: { store.activeAtelier?.prepNotes.problematique ?? "" },
                                        set: { store.updateActiveAtelierPrepNotes(problematique: $0) }
                                    )
                                )
                                compactEditableNoteRow(
                                    label: "2. Mes axes",
                                    text: Binding(
                                        get: { store.activeAtelier?.prepNotes.axes ?? "" },
                                        set: { store.updateActiveAtelierPrepNotes(axes: $0) }
                                    )
                                )
                                compactEditableNoteRow(
                                    label: "3. Mes exemples",
                                    text: Binding(
                                        get: { store.activeAtelier?.prepNotes.exemples ?? "" },
                                        set: { store.updateActiveAtelierPrepNotes(exemples: $0) }
                                    )
                                )
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.94))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        } else if !atelier.prepNotes.isEmpty {
                            // Résumé compact de ce qui a déjà été validé avec le Coach
                            VStack(alignment: .leading, spacing: 4) {
                                if hasProb {
                                    Text("**Problématique :** \(atelier.prepNotes.problematique)")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.ink)
                                }
                                if hasAxes {
                                    Text("**Axes :** \(atelier.prepNotes.axes)")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.ink)
                                }
                                if hasEx {
                                    Text("**Exemples :** \(atelier.prepNotes.exemples)")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.ink)
                                }
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: 0xecfdf5))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0x99f6e4), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    // 3. UNE SEULE carte centrale de dialogue avec le Coach (la saisie est juste en dessous — zéro vide blanc !)
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            CatMascotView(size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Ton Coach")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(AppTheme.ink)
                                Text("Réponds simplement ci-dessous — je construis ton plan au fur et à mesure")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.muted)
                            }
                            Spacer()
                            voiceTogglePill(turns: turns)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(hex: 0xfaf8ff))

                        Divider().overlay(AppTheme.line.opacity(0.7))

                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(turns) { turn in
                                coachTurnBubble(turn)
                                    .id(turn.id)
                            }

                            if store.isAtelierCoachThinking {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Le Coach prépare la suite…")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.muted)
                                }
                                .padding(.horizontal, 6)
                                .id("step2Thinking")
                            }
                        }
                        .padding(16)

                        Divider().overlay(AppTheme.line.opacity(0.7))

                        // Zone unique de réponse juste sous la question du Coach
                        HStack(spacing: 10) {
                            Button {
                                toggleAtelierDictation()
                            } label: {
                                Image(systemName: isRecording ? "stop.circle.fill" : "mic.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(isRecording ? .white : accentDark)
                                    .frame(width: 36, height: 36)
                                    .background(isRecording ? Color.red : accentPrimary.opacity(0.12))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(isRecording ? "Arrêter la dictée" : "Dicter ta réponse à voix haute")

                            TextField("Écris ta réponse ici (ou clique sur le micro pour parler)…", text: $coachDraftInput, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(store.settings.confort ? .body : .callout)
                                .lineLimit(1...4)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Color(hex: 0xf8fafc))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(accentPrimary.opacity(0.32), lineWidth: 1.2))
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .onSubmit {
                                    submitCoachInput()
                                }

                            Button {
                                submitCoachInput()
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.callout.weight(.heavy))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        coachDraftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAtelierCoachThinking
                                            ? AppTheme.muted.opacity(0.35)
                                            : accentPrimary
                                    )
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(coachDraftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAtelierCoachThinking)
                            .accessibilityIdentifier("atelierCoachSendButton")
                        }
                        .padding(14)
                        .background(Color.white)
                    }
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(accentPrimary.opacity(0.28), lineWidth: 1.3))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: accentPrimary.opacity(0.07), radius: 14, y: 6)

                    // 4. Bouton clair pour passer à la rédaction dès qu'elle est prête
                    HStack {
                        if ready {
                            Label("Ton plan est prêt !", systemImage: "sparkles")
                                .font(.callout.weight(.bold))
                                .foregroundColor(Color(hex: 0x15803d))
                        } else {
                            Text("Tu peux aussi passer directement à l'écriture quand tu veux.")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        }
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                store.setActiveAtelierStep(.rediger)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text(ready ? "Passer à la rédaction" : "Passer à la rédaction")
                                    .font(.callout.weight(.bold))
                                Image(systemName: "arrow.right")
                                    .font(.callout.weight(.bold))
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 11)
                            .background(
                                ready
                                    ? AnyShapeStyle(LinearGradient(colors: accentGradient, startPoint: .leading, endPoint: .trailing))
                                    : AnyShapeStyle(Color.white)
                            )
                            .foregroundColor(ready ? .white : accentDark)
                            .overlay(
                                Capsule().stroke(ready ? Color.clear : accentPrimary.opacity(0.42), lineWidth: 1.2)
                            )
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .popPill(isFilled: ready)
                        .accessibilityIdentifier("atelierProceedWriteButton")
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: turns.count) { _, _ in
                if let lastID = turns.last?.id {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func prepProgressPill(number: Int, title: String, done: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showEditablePrepNotes.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(Color(hex: 0x15803d))
                } else {
                    Text("\(number)")
                        .font(.system(size: 10, weight: .heavy))
                        .frame(width: 16, height: 16)
                        .background(accentPrimary.opacity(0.14))
                        .foregroundColor(accentDark)
                        .clipShape(Circle())
                }
                Text(title)
                    .font(.caption.weight(done ? .bold : .semibold))
                    .foregroundColor(done ? Color(hex: 0x15803d) : AppTheme.ink)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(done ? Color(hex: 0xecfdf3) : Color.white.opacity(0.88))
            .overlay(Capsule().stroke(done ? Color(hex: 0x86efac) : AppTheme.line, lineWidth: 1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func compactEditableNoteRow(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundColor(accentDark)
            TextField("À compléter…", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
        }
    }

    private var prepabacPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Repères tirés de ton Prépabac", systemImage: "book.pages.fill")
                .font(.caption.weight(.heavy))
                .foregroundColor(Color(hex: 0x0369a1))
            if let summary = atelier.prepabacSummary {
                ForEach(summary.takeaways, id: \.self) { point in
                    Text("• \(point)")
                        .font(.caption)
                        .foregroundColor(AppTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Text("Règle d'or : \(summary.goldenRule)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(accentDark)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 360)
    }

    // MARK: - ÉTAPE 3 : Rédiger (Colonne centrale calme + plan repliable en haut + indice discret) (#77)

    private var step3WriteView: some View {
        let hints = atelier.turns(for: .rediger)

        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                // 1. Sujet + Plan de route repliable (3 lignes propres + règle d'or)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(atelier.activeQuestion)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showPlanInStep3.toggle()
                            }
                        } label: {
                            Label(showPlanInStep3 ? "Masquer mon plan" : "Voir mon plan", systemImage: showPlanInStep3 ? "chevron.up" : "list.bullet.clipboard")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color(hex: 0xfaf8ff))
                                .foregroundColor(accentDark)
                                .overlay(Capsule().stroke(accentPrimary.opacity(0.3), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if showPlanInStep3 {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Règle d'or : \(atelier.effectiveGoldenRule)")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(accentDark)
                            if !atelier.prepNotes.problematique.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("• Problématique : \(atelier.prepNotes.problematique)")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.ink)
                            }
                            if !atelier.prepNotes.axes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("• Axes : \(atelier.prepNotes.axes)")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.ink)
                            }
                            if !atelier.prepNotes.exemples.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("• Exemples : \(atelier.prepNotes.exemples)")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.ink)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((isPhilo ? Color(hex: 0xeef2ff) : AppTheme.accentSoft).opacity(0.45))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(accentPrimary.opacity(0.24), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // 2. Choix clavier ou papier + compteur
                HStack(spacing: 10) {
                    SlidingPillSwitch(
                        options: AtelierWritingMode.allCases.map { mode in
                            SlidingPillOption(value: mode, label: mode.label, icon: mode.icon, gradient: accentGradient)
                        },
                        selection: Binding<AtelierWritingMode>(
                            get: { atelier.writingMode },
                            set: { store.setActiveAtelierWritingMode($0) }
                        ),
                        compact: true
                    )
                    Spacer()
                    if atelier.prepabacSummary != nil {
                        Button {
                            showPrepabacPopover.toggle()
                        } label: {
                            Label("Repères Prépabac", systemImage: "book.pages.fill")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color(hex: 0xf0f9ff))
                                .foregroundColor(Color(hex: 0x0369a1))
                                .overlay(Capsule().stroke(Color(hex: 0x7dd3fc), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showPrepabacPopover, arrowEdge: .bottom) {
                            prepabacPopoverContent
                        }
                    }
                    if atelier.writingMode == .clavier {
                        Text("\(wordCount) mot\(wordCount > 1 ? "s" : "")")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.muted)
                    } else if atelier.handwrittenPageCount > 0 {
                        Label("\(atelier.handwrittenPageCount) page\(atelier.handwrittenPageCount > 1 ? "s" : "") lue\(atelier.handwrittenPageCount > 1 ? "s" : "")", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0x15803d))
                    }
                }

                // 3. Grande feuille de rédaction calme
                if atelier.writingMode == .clavier {
                    ZStack(alignment: .topLeading) {
                        if atelier.draftText.isEmpty {
                            Text("Rédige tranquillement ta réponse ici (ne te soucie pas des petites fautes : le Coach évalue tes idées et ta méthode)…")
                                .font(store.settings.confort ? .body : .callout)
                                .foregroundColor(AppTheme.muted.opacity(0.75))
                                .padding(16)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: Binding(
                            get: { store.activeAtelier?.draftText ?? "" },
                            set: { store.updateActiveAtelierDraft($0) }
                        ))
                        .font(store.settings.confort ? .body : .callout)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.line, lineWidth: 1.2))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    paperWritingCanvas
                }

                // Indice discret du Coach (uniquement si demandé)
                if let lastHint = hints.last {
                    HStack(alignment: .top, spacing: 10) {
                        CatMascotView(size: 26)
                        Text(lastHint.text)
                            .font(.callout)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xfaf8ff))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(accentPrimary.opacity(0.32), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }

                // 4. Barre inférieure : Indice discret à gauche · Faire corriger à droite
                HStack(spacing: 10) {
                    Button {
                        Task { await store.requestAtelierHint() }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isAtelierCoachThinking {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "lightbulb.fill")
                            }
                            Text(store.isAtelierCoachThinking ? "Réflexion…" : "Je bloque — un indice ?")
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(Color.white)
                        .foregroundColor(accentDark)
                        .overlay(Capsule().stroke(accentPrimary.opacity(0.4), lineWidth: 1.1))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isAtelierCoachThinking)
                    .accessibilityIdentifier("atelierHintButton")

                    Spacer()

                    Button {
                        Task { await store.markActiveAtelier() }
                    } label: {
                        HStack(spacing: 8) {
                            if store.isMarkingAtelier {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            Text(store.isMarkingAtelier ? "Correction en cours…" : "J'ai fini — Faire corriger")
                                .font(.callout.weight(.bold))
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(
                            atelier.hasSubmission && !store.isMarkingAtelier
                                ? AnyShapeStyle(LinearGradient(colors: accentGradient, startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(AppTheme.muted.opacity(0.35))
                        )
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!atelier.hasSubmission || store.isMarkingAtelier)
                    .accessibilityIdentifier("atelierMarkButton")
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var paperWritingCanvas: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 42, weight: .medium))
                .foregroundColor(accentPrimary)

            VStack(spacing: 6) {
                Text("Rédige tranquillement sur papier")
                    .font(.headline.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                Text("Comme le jour du bac : prends une feuille, puis photographie tes pages dans l'ordre quand tu as fini.")
                    .font(.callout)
                    .foregroundColor(AppTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $handwrittenPickerItems,
                    maxSelectionCount: 10,
                    selectionBehavior: .ordered,
                    matching: .images
                ) {
                    Label(
                        atelier.handwrittenPageCount > 0 ? "Ajouter d'autres pages" : "Photographier ma copie papier",
                        systemImage: "camera.viewfinder"
                    )
                    .font(.callout.weight(.bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(accentPrimary)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.isScanningAtelierWork)

                #if os(macOS)
                Button {
                    importFiles(forPrepabac: false, append: false)
                } label: {
                    Label("Importer un PDF / scan", systemImage: "doc.badge.plus")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .foregroundColor(AppTheme.ink)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.isScanningAtelierWork)
                #endif
            }

            if atelier.handwrittenPageCount > 0 {
                VStack(spacing: 8) {
                    Button {
                        showHandwrittenOCRPreview.toggle()
                    } label: {
                        Label(
                            "✓ \(atelier.handwrittenPageCount) page\(atelier.handwrittenPageCount > 1 ? "s" : "") manuscrite\(atelier.handwrittenPageCount > 1 ? "s" : "") lue\(atelier.handwrittenPageCount > 1 ? "s" : "") · \(showHandwrittenOCRPreview ? "Masquer" : "Vérifier la lecture")",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(hex: 0xecfdf3))
                        .foregroundColor(Color(hex: 0x15803d))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    if showHandwrittenOCRPreview && !atelier.handwrittenOCRText.isEmpty {
                        ScrollView {
                            Text(atelier.handwrittenOCRText)
                                .font(.caption)
                                .foregroundColor(AppTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        }
                        .frame(maxHeight: 150)
                        .background(Color(hex: 0xf8fafc))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 24)
                    }
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.line, lineWidth: 1.2))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - ÉTAPE 4 : Corriger & progresser (Colonne centrale unique de haut en bas) (#77)

    private var step4DebriefView: some View {
        let turns = atelier.turns(for: .debriefer)
        let isRecording = store.speech.recognizer.isRecording

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let eval = atelier.evaluation {
                    // 1. Note d'entraînement
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Note indicative d'entraînement")
                                .font(.caption2.weight(.heavy))
                                .textCase(.uppercase)
                                .foregroundColor(Color(hex: 0x0f766e))
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: "%g / 20", eval.indicativeScore))
                                    .displayFont(32, .bold)
                                    .foregroundColor(Color(hex: 0x0d9488))
                                Text("Quiz & entraînements · séparé des notes lycée")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(AppTheme.muted)
                            }
                        }
                        Spacer()
                        MasteryLevelBadge(level: eval.updatedLevel)
                    }
                    .padding(16)
                    .background(Color(hex: 0xecfdf5))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(hex: 0x99f6e4), lineWidth: 1.2))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 2. Forces & Priorité
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Ce qui fonctionne", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Color(hex: 0x15803d))
                            ForEach(eval.whatWorked, id: \.self) { item in
                                Text("• \(item)")
                                    .font(.callout)
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color(hex: 0xecfdf3))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color(hex: 0xbbf7d0), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                        VStack(alignment: .leading, spacing: 6) {
                            Label("Priorité pour progresser", systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Color(hex: 0xb45309))
                            ForEach(eval.whatToFix, id: \.self) { item in
                                Text("• \(item)")
                                    .font(.callout)
                                    .foregroundColor(AppTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color(hex: 0xfffbeb))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color(hex: 0xfde68a), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }

                    // 3. Analyse & comparaison Prépabac
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Analyse du Coach", systemImage: "text.bubble.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(accentDark)
                        Text(eval.stepByStepWalkthrough)
                            .font(store.settings.confort ? .body : .callout)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        if let prepComp = eval.prepabacComparison, !prepComp.isEmpty {
                            Divider()
                            Label("Comparaison avec ton Prépabac", systemImage: "book.pages.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Color(hex: 0x0369a1))
                            Text(prepComp)
                                .font(.callout)
                                .foregroundColor(AppTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // 4. Micro-exercice guidé de 2 minutes (compact, sans vide blanc !)
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            CatMascotView(size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Micro-exercice avec le Coach (2 min · facultatif)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(AppTheme.ink)
                                Text("Teste tout de suite une amélioration sur place avant de fermer")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.muted)
                            }
                            Spacer()
                            voiceTogglePill(turns: turns)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(hex: 0xfaf8ff))

                        Divider().overlay(AppTheme.line.opacity(0.7))

                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(turns) { turn in
                                coachTurnBubble(turn)
                            }
                            if store.isAtelierCoachThinking {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Le Coach lit ta tentative…")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.muted)
                                }
                            }
                        }
                        .padding(14)

                        Divider().overlay(AppTheme.line.opacity(0.7))

                        HStack(spacing: 8) {
                            Button {
                                toggleAtelierDictation()
                            } label: {
                                Image(systemName: isRecording ? "stop.circle.fill" : "mic.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(isRecording ? .white : accentDark)
                                    .frame(width: 34, height: 34)
                                    .background(isRecording ? Color.red : accentPrimary.opacity(0.12))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)

                            TextField("Essaie ta reformulation ici (ou dicte à l'oral)…", text: $coachDraftInput, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.callout)
                                .lineLimit(1...3)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(Color(hex: 0xf8fafc))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onSubmit { submitCoachInput() }

                            Button {
                                submitCoachInput()
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.caption.weight(.heavy))
                                    .foregroundColor(.white)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        coachDraftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAtelierCoachThinking
                                            ? AppTheme.muted.opacity(0.35)
                                            : accentPrimary
                                    )
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(coachDraftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAtelierCoachThinking)
                            .accessibilityIdentifier("atelierCoachSendButton")
                        }
                        .padding(12)
                        .background(Color.white)
                    }
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(accentPrimary.opacity(0.24), lineWidth: 1.2))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 5. Bilan & Clôture
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Ce que je garde pour mon prochain devoir", systemImage: "bookmark.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0x15803d))
                        TextField(eval.nextMethodStep, text: $atelierBilanInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout)

                        HStack {
                            Text("Met à jour ton radar de maîtrise et archive cette annale.")
                                .font(.caption2)
                                .foregroundColor(AppTheme.muted)
                            Spacer()
                            Button {
                                store.completeActiveAtelier(bilan: atelierBilanInput)
                                atelierBilanInput = ""
                            } label: {
                                Label("Terminer l'atelier", systemImage: "checkmark.circle.fill")
                                    .font(.callout.weight(.bold))
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 11)
                                    .background(AppTheme.ok)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .popPill(isFilled: true)
                            .accessibilityIdentifier("atelierCompleteButton")
                        }
                    }
                    .padding(16)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.ok.opacity(0.45), lineWidth: 1.3))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(atelier.hasSubmission
                             ? "Ta production est prête : lance la correction du Coach pour obtenir ta note d'entraînement /20 et ton micro-exercice."
                             : "Rédige d'abord ta réponse (au clavier ou sur papier photo) à l'étape 3 pour lancer la correction.")
                            .font(.callout)
                            .foregroundColor(AppTheme.ink)
                        HStack {
                            if atelier.hasSubmission {
                                Button {
                                    Task { await store.markActiveAtelier() }
                                } label: {
                                    Label("Lancer la correction", systemImage: "checkmark.seal.fill")
                                        .font(.callout.weight(.bold))
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(accentPrimary)
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    store.setActiveAtelierStep(.rediger)
                                } label: {
                                    Label("Retour à la rédaction", systemImage: "arrow.left")
                                        .font(.callout.weight(.bold))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(Color.white)
                                        .foregroundColor(accentDark)
                                        .overlay(Capsule().stroke(accentPrimary.opacity(0.4), lineWidth: 1))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Helpers Coach (Bulle, Voix, Dictée, Import)

    private func coachTurnBubble(_ turn: AtelierCoachTurn) -> some View {
        let isUser = turn.role == .user
        return HStack {
            if isUser { Spacer(minLength: 44) }
            MarkdownMessageView(text: turn.text, confort: store.settings.confort, isStreaming: false)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    isUser
                        ? AnyShapeStyle(LinearGradient(colors: accentGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(Color(hex: 0xf8fafc))
                )
                .foregroundColor(isUser ? .white : AppTheme.ink)
                .environment(\.colorScheme, isUser ? .dark : .light)
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(isUser ? Color.clear : AppTheme.line, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            if !isUser { Spacer(minLength: 28) }
        }
    }

    private func voiceTogglePill(turns: [AtelierCoachTurn]) -> some View {
        Button {
            store.atelierVoiceEnabled.toggle()
            if !store.atelierVoiceEnabled {
                store.speech.stop()
            } else if let lastCoach = turns.last(where: { $0.role == .assistant }) {
                store.speech.speak(
                    lastCoach.text,
                    settings: store.settings,
                    apiKey: KeychainHelper.load(),
                    expressiveness: store.settings.voxtralExpressiveness
                )
            }
        } label: {
            Label(
                store.atelierVoiceEnabled ? "Voix ON" : "Voix",
                systemImage: store.atelierVoiceEnabled ? "speaker.wave.2.fill" : "speaker.slash"
            )
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(store.atelierVoiceEnabled ? accentPrimary : Color.white)
            .foregroundColor(store.atelierVoiceEnabled ? .white : AppTheme.muted)
            .overlay(Capsule().stroke(store.atelierVoiceEnabled ? Color.clear : AppTheme.line, lineWidth: 1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Activer ou couper la lecture vocale des réponses du Coach")
    }

    private func submitCoachInput() {
        if store.speech.recognizer.isRecording {
            store.speech.recognizer.stop()
        }
        let msg = coachDraftInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty, !store.isAtelierCoachThinking else { return }
        coachDraftInput = ""
        Task {
            await store.sendAtelierCoachMessage(msg)
        }
    }

    private func toggleAtelierDictation() {
        if store.speech.recognizer.isRecording {
            store.speech.recognizer.stop()
            let text = store.speech.recognizer.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                coachDraftInput = text
            }
        } else {
            store.speech.stop()
            Task {
                await store.speech.recognizer.start()
            }
        }
    }

    #if os(macOS)
    private func importFiles(forPrepabac: Bool, append: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            var pages: [PackagedPage] = []
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: url.deletingPathExtension().lastPathComponent))
                }
            }
            guard !pages.isEmpty else { return }
            let source = selectedPill?.suggestedSource ?? ""
            Task {
                if forPrepabac {
                    showPrepabacSectionStep1 = true
                    await store.attachPrepabacPages(pages, sourceLabel: source, append: append)
                } else {
                    await store.attachAtelierHandwrittenPages(pages)
                }
            }
        }
    }
    #endif
}

// MARK: - Badges & Radar de maîtrise des 6 compétences HLP

struct MasteryLevelBadge: View {
    let level: MasteryLevel

    private var tint: Color {
        switch level {
        case .aRenforcer: return Color(hex: 0xb45309)
        case .enProgres: return AppTheme.accentDark
        case .solide: return Color(hex: 0x15803d)
        }
    }

    private var bg: Color {
        switch level {
        case .aRenforcer: return Color(hex: 0xfffbeb)
        case .enProgres: return AppTheme.accentSoft
        case .solide: return Color(hex: 0xecfdf3)
        }
    }

    var body: some View {
        Text(level.label)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg)
            .foregroundColor(tint)
            .clipShape(Capsule())
    }
}

/// Grille compacte et cliquable des 6 compétences HLP (utilisée dans Observation & Progression étendus).
struct SkillMasteryRadarGrid: View {
    let profile: SkillMasteryProfile
    let onLaunchAtelier: (HLPSkill) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Radar des 6 compétences HLP & Philo (suivi sur l'année)", systemImage: "scope")
                    .font(.caption.weight(.heavy))
                    .foregroundColor(AppTheme.accentDark)
                Spacer()
                Text("Clique sur un axe pour lancer un Atelier 45 min")
                    .font(.caption2)
                    .foregroundColor(AppTheme.muted)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(profile.entries) { entry in
                    Button {
                        onLaunchAtelier(entry.skill)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Image(systemName: entry.skill.icon)
                                    .font(.caption)
                                    .foregroundColor(AppTheme.accent)
                                Text(entry.skill.shortLabel)
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(AppTheme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                            }
                            HStack {
                                MasteryLevelBadge(level: entry.level)
                                Spacer(minLength: 2)
                                if let avg = entry.averageScore {
                                    Text(String(format: "%g/20", (avg * 2).rounded() / 2))
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(AppTheme.muted)
                                }
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .popRow(cornerRadius: 12)
                }
            }
        }
    }
}

/// Sélecteur de la banque complète d'annales officielles Bac HLP (25) ou Bac Philosophie (23).
struct AnnalePickerSheet: View {
    let subject: BacSubject
    let currentCode: String
    let completedCodes: Set<String>
    let preferredTheme: String
    let onSelect: (SujetAnnale) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTheme: String = "__ALL__"

    private var allPapers: [SujetAnnale] {
        AnnalesBank.allPapers(for: subject)
    }

    private var themeOptions: [String] {
        subject == .philo ? NOTIONS_PHILO : THEMES
    }

    private var filteredPapers: [SujetAnnale] {
        if selectedTheme == "__ALL__" {
            return allPapers
        }
        return allPapers.filter { $0.entree == selectedTheme }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Picker(subject == .philo ? "Notion" : "Thème", selection: $selectedTheme) {
                    Text(subject == .philo
                         ? "Toutes les notions (\(allPapers.count))"
                         : "Tous les thèmes (\(allPapers.count))")
                        .tag("__ALL__")
                    ForEach(themeOptions, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                .pickerStyle(.menu)
                .padding(.horizontal, 16)
                .padding(.top, 12)

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(filteredPapers) { paper in
                            let isDone = completedCodes.contains(paper.code)
                            let isCurrent = paper.code == currentCode
                            Button {
                                onSelect(paper)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(paper.annee)
                                            .font(.caption2.weight(.heavy))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(subject == .philo ? Color(hex: 0xe0e7ff) : AppTheme.accentSoft)
                                            .foregroundColor(subject == .philo ? Color(hex: 0x3730a3) : AppTheme.accentDark)
                                            .clipShape(Capsule())
                                        Text(paper.auteur)
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(AppTheme.ink)
                                        Spacer()
                                        if isCurrent {
                                            Text("Actuel")
                                                .font(.caption2.weight(.bold))
                                                .foregroundColor(AppTheme.accentDark)
                                        } else if isDone {
                                            Label("Déjà fait", systemImage: "checkmark.circle.fill")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundColor(Color(hex: 0x15803d))
                                        }
                                    }
                                    Text("\(subject == .philo ? "Dissertation" : "Essai") : \(paper.essai)")
                                        .font(.caption)
                                        .foregroundColor(AppTheme.ink)
                                    Text("\(subject == .philo ? "Explication de texte" : "Interprétation") : \(paper.interp)")
                                        .font(.caption2)
                                        .foregroundColor(AppTheme.muted)
                                }
                                .padding(11)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(isCurrent ? AppTheme.accentSoft.opacity(0.45) : Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isCurrent ? AppTheme.accent : AppTheme.line, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle(subject == .philo
                             ? "Banque d'annales officielles Bac Philosophie"
                             : "Banque d'annales officielles Bac HLP")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 660, minHeight: 520)
        #endif
    }
}
