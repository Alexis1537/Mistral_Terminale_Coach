import SwiftUI
import PhotosUI
import Vision
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct PhotosManuelView: View {
    @Environment(AppStore.self) var store: AppStore
    var navigate: (Onglet) -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var sourceName = ""
    @State private var status = ""
    @State private var showCamera = false
    @State private var aSupprimer: ManuelExtrait?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Manuels & photos").displayFont(19, .bold)
                    Text("Importe une page de ton manuel scolaire ou de ton pré-bac : l'OCR extrait le texte sur l'appareil, et le coach peut te coacher dessus.")
                        .font(.footnote)
                        .foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Importer une page").displayFont(17, .bold)
                Text("Nom de la source (ex. : manuel HLP p. 42, pré-bac ch. 3)").foregroundColor(AppTheme.muted).font(.subheadline)
                TextField("Manuel / pré-bac…", text: $sourceName)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("Choisir une photo", systemImage: "photo.on.rectangle")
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
                    Button("Importer un scan…") { importerScan() }.secondaryButton()
                    #endif
                }
                Button("Extraire le texte (OCR local) et enregistrer") {
                    traiter()
                }
                .primaryButton()
                .disabled(imageData == nil)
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
                                navigate(.coach)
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
        .onChange(of: pickerItem) { _, newItem in
            Task {
                imageData = try? await newItem?.loadTransferable(type: Data.self)
                if imageData != nil {
                    status = "Photo prête — lance l'OCR."
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showCamera) {
            CameraPicker { data in
                imageData = data
                showCamera = false
                status = "Photo prise — lance l'OCR."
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

    func traiter() {
        guard let data = imageData else { return }
        let texte = ocrImage(data)
        if texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            status = "Erreur : aucun texte reconnu sur cette image."
            return
        }
        store.addExtrait(source: sourceName, texte: texte)
        status = "Texte extrait (\(texte.count) caractères) et enregistré localement."
        sourceName = ""
        imageData = nil
        pickerItem = nil
    }

    #if os(macOS)
    func importerScan() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            imageData = data
            status = "Scan importé — lance l'OCR."
        }
    }
    #endif
}

func ocrImage(_ data: Data) -> String {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        return ""
    }
    var texte = ""
    let request = VNRecognizeTextRequest { req, _ in
        let observations = req.results as? [VNRecognizedTextObservation] ?? []
        texte = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["fr-FR", "en-US"]
    request.usesLanguageCorrection = true
    try? VNImageRequestHandler(cgImage: cgImage).perform([request])
    return texte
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
