import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct PhotosManuelView: View {
    @Environment(AppStore.self) var store: AppStore
    var navigate: (Onglet) -> Void

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pages: [PackagedPage] = []
    @State private var sourceName = ""
    @State private var status = ""
    @State private var isExtracting = false
    @State private var showCamera = false
    @State private var aSupprimer: ManuelExtrait?
    @State private var sommaireSubject: BacSubject = .hlp

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prépabac & manuels").displayFont(19, .bold)
                    Text("Photographie des pages de tes Prépabac Hatier (HLP ou Philosophie Tronc commun : cours, mémos visuels, méthodes clés, sujets ou corrigés) ou de tes manuels : Mistral OCR extrait le texte pour tes Ateliers 45 min et tes échanges avec le Coach.")
                        .font(.footnote)
                        .foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Importer des pages").displayFont(17, .bold)
                Text("Nom de la source (ex. : Prépabac Hatier — Ch. 2 Mémo visuel p. 50)")
                    .foregroundColor(AppTheme.muted)
                    .font(.subheadline)
                TextField("Prépabac Hatier / manuel…", text: $sourceName)
                    .textFieldStyle(.roundedBorder)

                DisclosureGroup("Sommaires exacts de tes Prépabac Hatier (HLP & Philo) — cliquer pour pré-remplir la page") {
                    VStack(alignment: .leading, spacing: 10) {
                        SlidingPillSwitch(
                            options: [
                                SlidingPillOption(
                                    value: BacSubject.hlp,
                                    label: "Prépabac HLP (6 ch.)",
                                    icon: BacSubject.hlp.icon,
                                    gradient: [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
                                ),
                                SlidingPillOption(
                                    value: BacSubject.philo,
                                    label: "Prépabac Philo (17 notions)",
                                    icon: BacSubject.philo.icon,
                                    gradient: [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                                )
                            ],
                            selection: $sommaireSubject,
                            compact: true
                        )

                        if sommaireSubject == .hlp {
                            HStack(spacing: 6) {
                                ForEach(PrepabacIndex.methodesBac) { m in
                                    Button("Méthode · \(m.labelCourt)") {
                                        sourceName = "Prépabac HLP Hatier — \(m.labelComplet)"
                                    }
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.accentSoft)
                                    .foregroundColor(AppTheme.accentDark)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            ForEach(PrepabacIndex.chapters) { ch in
                                sommaireChapterRow(ch, prefix: "Prépabac HLP Hatier")
                            }
                        } else {
                            // Outils du bac & fiches méthodes Philo (p. 21 → 310)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Les outils du bac & méthodes (Dissertation · Explication de texte)")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(Color(hex: 0x3730a3))
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(PrepabacPhiloIndex.outilsBac + PrepabacPhiloIndex.methodesDissertation + PrepabacPhiloIndex.methodesExplication) { m in
                                            Button("\(m.labelCourt) · \(m.titre)") {
                                                sourceName = "Prépabac Philo Hatier — \(m.labelComplet)"
                                            }
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color(hex: 0xe0e7ff))
                                            .foregroundColor(Color(hex: 0x3730a3))
                                            .clipShape(Capsule())
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            ForEach(PrepabacPhiloIndex.chapters) { ch in
                                sommaireChapterRow(ch, prefix: "Prépabac Philo Hatier")
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(AppTheme.accentDark)
                .onAppear {
                    sommaireSubject = store.settings.activeSubject
                }
                HStack(spacing: 10) {
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 20,
                        selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        Label("Choisir des photos", systemImage: "photo.on.rectangle.angled")
                    }
                    .secondaryButton()
                    #if os(iOS)
                    Button {
                        showCamera = true
                    } label: {
                        Label("Prendre une photo", systemImage: "camera")
                    }
                    .secondaryButton()
                    #endif
                    #if os(macOS)
                    Button("Importer un PDF ou des fichiers…") { importerScan() }.secondaryButton()
                    #endif
                }
                if !pages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(pages.enumerated()), id: \.element.id) { idx, page in
                                ZStack(alignment: .topTrailing) {
                                    pagePlatformImage(page.jpegData)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 60, height: 76)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                                    Button {
                                        pages.remove(at: idx)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.white)
                                            .frame(width: 18, height: 18)
                                            .background(Color.black.opacity(0.65))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(3)
                                }
                            }
                        }
                    }
                }
                Button(isExtracting ? "Extraction en cours…" : "Extraire le texte (\(pages.count) page\(pages.count > 1 ? "s" : "")) et enregistrer") {
                    traiter()
                }
                .primaryButton()
                .disabled(pages.isEmpty || isExtracting)
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundColor(status.hasPrefix("Erreur") ? AppTheme.warn : AppTheme.ok)
                }
                Text("Le texte extrait reste uniquement sur cet appareil (jamais envoyé ni commité). Le coach te demandera ces pages quand tu travailleras un thème.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Pages enregistrées (\(store.extraits.count))").displayFont(17, .bold)
                if store.extraits.isEmpty {
                    Text("Aucune page pour l'instant.").foregroundColor(AppTheme.muted)
                }
                ForEach(store.extraits) { extrait in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(extrait.source.isEmpty ? "Sans nom" : extrait.source)
                                .font(.subheadline).fontWeight(.semibold)
                            Text(dateHeureFormatter.string(from: extrait.date))
                                .font(.caption).foregroundColor(AppTheme.muted)
                            Text("\(extrait.texte.count) caractères extraits")
                                .font(.caption).foregroundColor(AppTheme.muted)
                        }
                        Spacer()
                        VStack(spacing: 8) {
                            Button("Envoyer au Coach") {
                                store.openWidget(.coach)
                                navigate(.accueil)
                                store.sendChat(promptCoachManuel(extrait: extrait))
                            }
                            .secondaryButton(AppTheme.ok)
                            Button("Supprimer") { aSupprimer = extrait }.dangerButton()
                        }
                    }
                    .padding(10)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.line, lineWidth: 1))
                    .cornerRadius(12)
                }
            }
            .card()
        }
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let picked = newItems
            pickerItems = []
            Task {
                var added: [PackagedPage] = []
                for (idx, item) in picked.enumerated() {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let extracted = DocumentPackager.extractPages(from: data, label: "Photo \(pages.count + idx + 1)")
                        added.append(contentsOf: extracted)
                    }
                }
                await MainActor.run {
                    pages.append(contentsOf: added)
                    if !pages.isEmpty {
                        status = "\(pages.count) page\(pages.count > 1 ? "s" : "") prête\(pages.count > 1 ? "s" : "") — lance l'OCR."
                    }
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showCamera) {
            CameraPicker { data in
                let extracted = DocumentPackager.extractPages(from: data, label: "Photo \(pages.count + 1)")
                pages.append(contentsOf: extracted)
                showCamera = false
                status = "\(pages.count) page\(pages.count > 1 ? "s" : "") prête\(pages.count > 1 ? "s" : "") — lance l'OCR."
            }
        }
        #endif
        .alert("Supprimer cette page extraite ?", isPresented: Binding(
            get: { aSupprimer != nil },
            set: { if !$0 { aSupprimer = nil } }
        )) {
            Button("Annuler", role: .cancel) { aSupprimer = nil }
            Button("Supprimer", role: .destructive) {
                if let e = aSupprimer {
                    store.extraits.removeAll { $0.id == e.id }
                    store.saveExtraits()
                }
                aSupprimer = nil
            }
        } message: {
            Text("Le texte extrait sera supprimé de cet appareil.")
        }
    }

    private func sommaireChapterRow(_ ch: PrepabacChapter, prefix: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ch. \(ch.numero) — \(ch.titreLivre)")
                .font(.caption.weight(.bold))
                .foregroundColor(AppTheme.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(ch.fiches) { fiche in
                        Button(fiche.labelCourt) {
                            sourceName = "\(prefix) — Ch. \(ch.numero) \(fiche.labelComplet)"
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white)
                        .foregroundColor(AppTheme.ink)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                        .help(fiche.titre)
                    }
                    Button("Mémo p. \(ch.pageMemoVisuel)") {
                        sourceName = "\(prefix) — Ch. \(ch.numero) Mémo visuel (p. \(ch.pageMemoVisuel))"
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: 0xf0f9ff))
                    .foregroundColor(Color(hex: 0x0369a1))
                    .clipShape(Capsule())
                    .buttonStyle(.plain)

                    Button("Sujets p. \(ch.pageExercicesSujets)") {
                        sourceName = "\(prefix) — Ch. \(ch.numero) Exercices & sujets (p. \(ch.pageExercicesSujets))"
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: 0xfdf2f8))
                    .foregroundColor(Color(hex: 0xbe185d))
                    .clipShape(Capsule())
                    .buttonStyle(.plain)

                    Button("Corrigés p. \(ch.pageCorriges)") {
                        sourceName = "\(prefix) — Ch. \(ch.numero) Corrigés (p. \(ch.pageCorriges))"
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: 0xecfdf3))
                    .foregroundColor(Color(hex: 0x15803d))
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
            }
        }
    }

    func traiter() {
        guard !pages.isEmpty else { return }
        isExtracting = true
        status = "Assemblage et OCR en cours…"
        let pagesToProcess = pages
        Task {
            guard let packaged = DocumentPackager.package(pages: pagesToProcess) else {
                await MainActor.run {
                    isExtracting = false
                    status = "Erreur : impossible d'assembler les pages."
                }
                return
            }
            let result = await OCRService.extractDocument(
                packaged,
                mode: store.settings.ocr,
                apiKey: KeychainHelper.load(),
                analyzeHandwriting: false
            ) { msg in
                await MainActor.run { status = msg }
            }
            await MainActor.run {
                isExtracting = false
                if !result.hasContent {
                    status = "Erreur : aucun texte reconnu sur ces pages."
                } else {
                    store.addExtrait(source: sourceName, texte: result.documentText)
                    status = "Texte extrait (\(result.documentText.count) caractères, \(result.pageCount) page\(result.pageCount > 1 ? "s" : ""), \(result.engine.rawValue)) et enregistré localement."
                    sourceName = ""
                    pages = []
                }
            }
        }
    }

    #if os(macOS)
    func importerScan() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            var added: [PackagedPage] = []
            for url in panel.urls {
                if let data = try? Data(contentsOf: url) {
                    added.append(contentsOf: DocumentPackager.extractPages(from: data, label: url.deletingPathExtension().lastPathComponent))
                }
            }
            pages.append(contentsOf: added)
            if !pages.isEmpty {
                status = "\(pages.count) page\(pages.count > 1 ? "s" : "") importée\(pages.count > 1 ? "s" : "") — lance l'OCR."
            }
        }
    }
    #endif
}

#if os(iOS)
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (Data) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (Data) -> Void
        init(onImage: @escaping (Data) -> Void) {
            self.onImage = onImage
        }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                onImage(data)
            }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}
#endif
