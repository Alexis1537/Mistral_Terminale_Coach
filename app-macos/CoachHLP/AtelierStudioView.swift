import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Espace « Atelier ciblé HLP » intégré nativement dans le widget Bloc 45 min (#65) :
/// Rappel → Transfert (annale officielle neuve) → Prépabac HLP (Hatier) → Production (clavier ou manuscrit photo) → Correction /20 & Débriefing → Bilan.
struct AtelierStudioView: View {
    @Environment(AppStore.self) var store: AppStore
    let atelier: AtelierSession
    let onOpenCoach: () -> Void

    @State private var prepabacPickerItems: [PhotosPickerItem] = []
    @State private var handwrittenPickerItems: [PhotosPickerItem] = []
    @State private var prepabacSourceInput = ""
    @State private var atelierBilanInput = ""
    @State private var showHandwrittenOCRPreview = false
    @State private var showAnnalePicker = false

    private var timer: SessionTimer { store.sessionTimer }

    private var wordCount: Int {
        atelier.draftText.split { $0.isWhitespace || $0.isNewline }.count
    }

    var body: some View {
        let entry = store.skillProfile.entry(for: atelier.skill)

        VStack(alignment: .leading, spacing: 12) {
            // 1. En-tête Atelier : compétence ciblée + niveau + format d'exercice + changement de sujet
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SubjectBadgePill(subject: atelier.subject)
                    Label("Atelier ciblé : \(atelier.skill.label)", systemImage: atelier.skill.icon)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(atelier.subject == .philo ? Color(hex: 0x3730a3) : AppTheme.accentDark)
                    MasteryLevelBadge(level: entry.level)
                    Spacer()
                    Button {
                        showAnnalePicker = true
                    } label: {
                        Label("Choisir une autre annale", systemImage: "books.vertical")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white)
                            .foregroundColor(AppTheme.accentDark)
                            .overlay(Capsule().stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popPill()

                    Button {
                        store.swapActiveAtelierAnnale()
                    } label: {
                        Label("Autre sujet neuf", systemImage: "shuffle")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white)
                            .foregroundColor(AppTheme.ink)
                            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popPill()
                }

                // Switch coulissant style 21st.dev du type d'exercice travaillé (#72)
                HStack(spacing: 10) {
                    Text("Exercice :")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.muted)
                    let pillGrad: [Color] = atelier.subject == .philo
                        ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                        : [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
                    SlidingPillSwitch(
                        options: AtelierExercisePart.allCases.map { part in
                            SlidingPillOption(
                                value: part,
                                label: part.shortLabel(for: atelier.subject),
                                gradient: pillGrad
                            )
                        },
                        selection: Binding<AtelierExercisePart>(
                            get: { atelier.exercisePart },
                            set: { store.setActiveAtelierExercisePart($0) }
                        ),
                        compact: true
                    )
                    Spacer()
                }
            }

            // 2. Carte « Rappel → Nouveau terrain (Annale officielle) »
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(atelier.annale.annee)
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.accentSoft)
                        .foregroundColor(AppTheme.accentDark)
                        .clipShape(Capsule())
                    Text(atelier.annale.entree)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(AppTheme.muted)
                    Spacer()
                    Text(atelier.annale.auteur)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.ink)
                }

                Text(atelier.activeQuestion)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text(atelier.rappelSummary)
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "compass.drawing")
                        .font(.caption)
                        .foregroundColor(AppTheme.accent)
                        .padding(.top, 1)
                    Text("Repère : \(atelier.annale.repereLecture)")
                        .font(.caption)
                        .foregroundColor(AppTheme.ink.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.accentSoft.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(13)
            .background(Color.white.opacity(0.96))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.accent.opacity(0.32), lineWidth: 1.2))
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

            // 3. Contenu dynamique selon la phase du Bloc 45 min
            phaseWorkspace

            if !store.atelierStatusMessage.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(store.atelierStatusMessage)
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppTheme.accentDark)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.92))
                .clipShape(Capsule())
            }
        }
        .onChange(of: prepabacPickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            prepabacPickerItems = []
            Task {
                var pages: [PackagedPage] = []
                for (idx, item) in picked.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: "Prépabac \(idx + 1)"))
                    }
                }
                if !pages.isEmpty {
                    await store.attachPrepabacPages(pages, sourceLabel: prepabacSourceInput)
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
                        pages.append(contentsOf: DocumentPackager.extractPages(from: data, label: "Brouillon \(idx + 1)"))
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
                preferredTheme: atelier.subject == .philo ? store.settings.notionPhilo : store.settings.theme
            ) { chosen in
                store.swapActiveAtelierAnnale(to: chosen)
                showAnnalePicker = false
            }
        }
    }

    // MARK: - Espace guidé par phase

    @ViewBuilder
    private var phaseWorkspace: some View {
        switch timer.phase {
        case .miseEnRoute, .lectureActive:
            prepabacAndReadingPhase
        case .production:
            productionPhase
        case .autoEvaluation:
            markingAndDebriefPhase
        case .bilan:
            bilanPhase
        }
    }

    // MARK: Phase 1 & 2 — Prépabac HLP (Hatier) + Lecture active

    private var prepabacAndReadingPhase: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Carte invitation proactive Prépabac HLP (Hatier)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: "book.pages.fill")
                        .font(.subheadline)
                        .foregroundColor(Color(hex: 0x0284c7))
                    Text("Appui \(atelier.subject.defaultPrepabacTitle) — facultatif")
                        .font(.caption.weight(.heavy))
                        .foregroundColor(Color(hex: 0x0369a1))
                    Spacer()
                    if let prep = atelier.prepabacAttachment {
                        Label(
                            prep.containsModelAnswer ? "Corrigé verrouillé (phase 4)" : "\(prep.pageCount) page(s) lue(s)",
                            systemImage: prep.containsModelAnswer ? "lock.fill" : "checkmark.circle.fill"
                        )
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(prep.containsModelAnswer ? Color(hex: 0xfffbeb) : Color(hex: 0xecfdf3))
                        .foregroundColor(prep.containsModelAnswer ? Color(hex: 0xb45309) : Color(hex: 0x15803d))
                        .clipShape(Capsule())
                    }
                }

                Text(atelier.prepabacPrompt)
                    .font(.caption)
                    .foregroundColor(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                // Puces des pages exactes recommandées dans le Sommaire Prépabac Hatier (#66 / #69)
                let rec = atelier.prepabacRecommendation
                Text("Pages recommandées (clique pour pré-remplir la référence ci-dessous) :")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Color(hex: 0x0369a1))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(rec.quickPills.enumerated()), id: \.offset) { _, pill in
                            let isChosen = prepabacSourceInput == pill.suggestedSource
                            Button {
                                prepabacSourceInput = pill.suggestedSource
                            } label: {
                                HStack(spacing: 5) {
                                    if isChosen {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    Text(pill.pageLabel)
                                        .font(.caption2.weight(.heavy))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(isChosen ? Color.white.opacity(0.25) : Color(hex: 0xe0f2fe))
                                        .foregroundColor(isChosen ? .white : Color(hex: 0x0369a1))
                                        .clipShape(Capsule())
                                    Text(pill.label)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(isChosen ? Color(hex: 0x0284c7) : Color.white)
                                .foregroundColor(isChosen ? .white : AppTheme.ink)
                                .overlay(Capsule().stroke(Color(hex: 0x7dd3fc), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Cliquer pour pré-remplir le nom de la source avant d'importer tes photos")
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("Section / pages (ex. Prépabac p. 74–76, fiche méthode…)", text: $prepabacSourceInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    PhotosPicker(
                        selection: $prepabacPickerItems,
                        maxSelectionCount: 10,
                        selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        Label("Photos Prépabac", systemImage: "camera.viewfinder")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Color(hex: 0x0284c7))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isScanningPrepabac)

                    #if os(macOS)
                    Button {
                        importFiles(forPrepabac: true)
                    } label: {
                        Label("PDF / Fichier", systemImage: "doc.badge.plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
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
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white)
                                .foregroundColor(AppTheme.accentDark)
                                .overlay(Capsule().stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }

                if let prep = atelier.prepabacAttachment {
                    HStack(spacing: 8) {
                        Text("Source : \(prep.sourceLabel)")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(AppTheme.muted)
                        Spacer()
                        Button {
                            store.togglePrepabacModelAnswerLock()
                        } label: {
                            Text(prep.containsModelAnswer ? "Contient un corrigé (gardé caché)" : "Marquer comme contenant un corrigé")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(Color(hex: 0xb45309))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let guide = atelier.structuredLessonGuide, !guide.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FEUILLE DE ROUTE TIRÉE DE TON PRÉPABAC")
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(AppTheme.accentDark)
                        MarkdownMessageView(text: guide, confort: store.settings.confort, isStreaming: false)
                    }
                }
            }
            .padding(13)
            .background(Color(hex: 0xf0f9ff))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color(hex: 0xbae6fd), lineWidth: 1.2))
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

            if timer.phase == .lectureActive {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Checklist Lecture active (10 min)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(AppTheme.accentDark)
                        Text(atelier.subject == .philo
                             ? "1. Définis les termes et la tension du sujet à l'aide d'un repère (p. 310) · 2. Formule ta problématique en 2 phrases · 3. Prépare 3 moments progressifs (thèse, limite/objection, dépassement) + 2 auteurs du programme."
                             : "1. Entoure les mots-clés et la tension du sujet · 2. Note ta thèse provisoire en 1 phrase · 3. Choisis 2 références (1 œuvre littéraire + 1 repère philosophique).")
                            .font(.caption)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        timer.selectPhase(Phase.production.rawValue)
                    } label: {
                        Label("Passer à la production", systemImage: "pencil.line")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(AppTheme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popPill(isFilled: true)
                }
                .padding(12)
                .background(Color.white.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: Phase 3 — Production (Clavier ET/OU Manuscrit photographié)

    private var productionPhase: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Ta production (20 min) — clavier ou papier photographié", systemImage: "pencil.and.outline")
                    .font(.caption.weight(.bold))
                    .foregroundColor(AppTheme.accentDark)
                Spacer()
                Text("\(wordCount) mot\(wordCount > 1 ? "s" : "")")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(AppTheme.muted)
            }

            TextEditor(text: Binding(
                get: { store.activeAtelier?.draftText ?? "" },
                set: { store.updateActiveAtelierDraft($0) }
            ))
            .font(store.settings.confort ? .body : .callout)
            .frame(minHeight: 150, maxHeight: 230)
            .padding(8)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1.2))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Option papier manuscrit photographié (OCR + Vision Mistral)
            HStack(spacing: 8) {
                PhotosPicker(
                    selection: $handwrittenPickerItems,
                    maxSelectionCount: 10,
                    selectionBehavior: .ordered,
                    matching: .images
                ) {
                    Label("Photographier mon brouillon papier", systemImage: "photo.on.rectangle.angled")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color.white)
                        .foregroundColor(AppTheme.accentDark)
                        .overlay(Capsule().stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.isScanningAtelierWork)

                #if os(macOS)
                Button {
                    importFiles(forPrepabac: false)
                } label: {
                    Label("Importer PDF / scan", systemImage: "doc.viewfinder")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white)
                        .foregroundColor(AppTheme.ink)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(store.isScanningAtelierWork)
                #endif

                if atelier.handwrittenPageCount > 0 {
                    Button {
                        showHandwrittenOCRPreview.toggle()
                    } label: {
                        Label("✓ \(atelier.handwrittenPageCount) page(s) manuscrite(s) lue(s)", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0xecfdf3))
                            .foregroundColor(Color(hex: 0x15803d))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    Task { await store.markActiveAtelier() }
                } label: {
                    HStack(spacing: 6) {
                        if store.isMarkingAtelier {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: "checkmark.seal.fill")
                        }
                        Text(store.isMarkingAtelier ? "Correction…" : "Faire corriger par le Coach")
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(atelier.hasSubmission && !store.isMarkingAtelier ? AppTheme.accent : AppTheme.muted.opacity(0.4))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!atelier.hasSubmission || store.isMarkingAtelier)
                .accessibilityIdentifier("atelierMarkButton")
            }

            if showHandwrittenOCRPreview && !atelier.handwrittenOCRText.isEmpty {
                Text(atelier.handwrittenOCRText)
                    .font(.caption)
                    .foregroundColor(AppTheme.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.9))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(13)
        .background(Color.white.opacity(0.9))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: Phase 4 — Correction notée (/20 entraînement) & Débriefing pas à pas

    private var markingAndDebriefPhase: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let eval = atelier.evaluation {
                // Bandeau note indicative d'entraînement (séparée des notes lycée)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Note indicative d'entraînement")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundColor(Color(hex: 0x0f766e))
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(format: "%g / 20", eval.indicativeScore))
                                .displayFont(26, .bold)
                                .foregroundColor(Color(hex: 0x0d9488))
                            Text("· Quiz & entraînements (séparé des notes lycée)")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(AppTheme.muted)
                        }
                    }
                    Spacer()
                    MasteryLevelBadge(level: eval.updatedLevel)
                }
                .padding(12)
                .background(Color(hex: 0xecfdf5))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0x99f6e4), lineWidth: 1.2))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                // 2 colonnes : Ce qui fonctionne vs À affiner
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Ce qui fonctionne", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0x15803d))
                        ForEach(eval.whatWorked, id: \.self) { item in
                            Text("• \(item)")
                                .font(.caption)
                                .foregroundColor(AppTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(Color(hex: 0xecfdf3))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0xbbf7d0), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Label("À affiner", systemImage: "sparkles")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0xb45309))
                        ForEach(eval.whatToFix, id: \.self) { item in
                            Text("• \(item)")
                                .font(.caption)
                                .foregroundColor(AppTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(Color(hex: 0xfffbeb))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0xfde68a), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Débriefing pas à pas
                VStack(alignment: .leading, spacing: 5) {
                    Label("Débriefing pas à pas du Coach", systemImage: "text.bubble.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(AppTheme.accentDark)
                    Text(eval.stepByStepWalkthrough)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Comparaison avec le Prépabac (si attaché)
                if let prepComp = eval.prepabacComparison, !prepComp.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Comparaison avec ton \(atelier.subject.defaultPrepabacTitle)", systemImage: "book.pages.fill")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0x0369a1))
                        Text(prepComp)
                            .font(.caption)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xf0f9ff))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0xbae6fd), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(spacing: 10) {
                    Button {
                        let prompt = AtelierEngine.buildCoachDeepDivePrompt(session: atelier)
                        onOpenCoach()
                        store.sendChat(prompt)
                    } label: {
                        Label("Débriefer avec le Coach (voix / écrit)", systemImage: "bubble.left.and.bubble.right.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white)
                            .foregroundColor(AppTheme.accentDark)
                            .overlay(Capsule().stroke(AppTheme.accent.opacity(0.45), lineWidth: 1.2))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popPill()

                    Spacer()

                    Button {
                        if atelierBilanInput.isEmpty {
                            atelierBilanInput = eval.nextMethodStep
                        }
                        timer.selectPhase(Phase.bilan.rawValue)
                    } label: {
                        Label("Passer au Bilan (3 min)", systemImage: "arrow.right")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(AppTheme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popPill(isFilled: true)
                }
            } else {
                HStack {
                    Text(atelier.hasSubmission
                         ? "Ta production est prête : lance la correction du Coach pour obtenir ta note d'entraînement /20 et ton débriefing pas à pas."
                         : "Rédige d'abord ton essai / plan (ou photographie ton brouillon papier) à l'étape 3 (Production).")
                        .font(.caption)
                        .foregroundColor(AppTheme.muted)
                    Spacer()
                    if atelier.hasSubmission {
                        Button("Corriger maintenant") {
                            Task { await store.markActiveAtelier() }
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(AppTheme.accent)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    } else {
                        Button("Retour à l'étape 3") {
                            timer.selectPhase(Phase.production.rawValue)
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white)
                        .foregroundColor(AppTheme.accentDark)
                        .overlay(Capsule().stroke(AppTheme.accent.opacity(0.4), lineWidth: 1))
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
    }

    // MARK: Phase 5 — Bilan & mise à jour du profil de maîtrise

    private var bilanPhase: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Ce que je retiens de cet atelier (1 phrase clé pour mon prochain devoir)")
                .font(.caption.weight(.bold))
                .foregroundColor(AppTheme.accentDark)
            HStack(spacing: 8) {
                TextField(
                    atelier.evaluation?.nextMethodStep ?? "Ex. Toujours formuler une tension en 2 volets avant d'annoncer mon plan…",
                    text: $atelierBilanInput
                )
                .textFieldStyle(.roundedBorder)

                Button {
                    store.completeActiveAtelier(bilan: atelierBilanInput)
                    atelierBilanInput = ""
                } label: {
                    Label("Terminer & mettre à jour ma maîtrise", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(AppTheme.ok)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill(isFilled: true)
                .accessibilityIdentifier("atelierCompleteButton")
            }
            Text("Enregistré dans Quiz & entraînements (jamais mélangé à tes notes lycée). Ce sujet est archivé pour te proposer une annale neuve la prochaine fois.")
                .font(.caption2)
                .foregroundColor(AppTheme.muted)
        }
        .padding(13)
        .background(Color.white.opacity(0.95))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.ok.opacity(0.4), lineWidth: 1.2))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    #if os(macOS)
    private func importFiles(forPrepabac: Bool) {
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
            Task {
                if forPrepabac {
                    await store.attachPrepabacPages(pages, sourceLabel: prepabacSourceInput)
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
