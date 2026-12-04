import SwiftUI

struct RessourcesView: View {
    @Environment(AppStore.self) var store: AppStore
    var navigate: (Onglet) -> Void

    @State private var terme = ""
    @State private var results: [CorpusResult] = []
    @State private var loading = false
    @State private var message = ""
    @State private var gallicaBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ressources ouvertes").displayFont(19, .bold)
                    Text("La banque d'informations du coach : recherche en direct dans Wikidata, data.bnf.fr, Gallica (BnF) et data.gouv.fr — accès public, aucune clé API requise.")
                        .font(.footnote)
                        .foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                Text("Mes sources — voici les sources dans lesquelles je puise mon information").displayFont(17, .bold)
                Text("En plus des connaissances de Mistral Large 4, toute affirmation factuelle du coach s'appuie sur au moins deux sources fiables de cette liste, citées.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                ForEach(SOURCES_CORPUS, id: \.nom) { s in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "link")
                            .foregroundColor(AppTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.nom).font(.subheadline).fontWeight(.semibold)
                            Text(s.desc).font(.caption).foregroundColor(AppTheme.muted)
                            if let url = URL(string: s.url) {
                                Link(url.absoluteString, destination: url).font(.caption)
                            }
                        }
                    }
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Chercher une notion, un auteur, une œuvre, un sujet de bac…").displayFont(17, .bold)
                TextField("Ex. : Kant, Rousseau, liberté, vérité, Ruy Blas, bac philo 2026…", text: $terme)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { chercher() }
                Button(loading ? "Recherche…" : "Chercher dans les sources ouvertes") {
                    chercher()
                }
                .primaryButton()
                .disabled(terme.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loading)
                if loading {
                    ProgressView()
                }
                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundColor(AppTheme.warn)
                }
                ForEach(results) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(r.source)
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.accent)
                                .cornerRadius(999)
                            Text(r.titre).font(.subheadline).fontWeight(.semibold)
                        }
                        if !r.detail.isEmpty {
                            Text(r.detail).font(.caption).foregroundColor(AppTheme.muted)
                        }
                        if let url = URL(string: r.url) {
                            Link(url.absoluteString, destination: url)
                                .font(.caption)
                        }
                        Button("Envoyer au Coach avec cette source") {
                            store.openWidget(.coach); navigate(.accueil)
                            store.sendChat("Peux-tu m'expliquer « \(r.titre) » en t'appuyant sur cette source : \(r.url) ? Cite-la (règle des 2 sources : recoupe avec le BO/éduscol si c'est un fait de programme).")
                        }
                        .secondaryButton()
                        if r.source.contains("Gallica"), let ark = CorpusClient.arkOf(r.url) {
                            HStack(spacing: 8) {
                                Button("Texte brut Gallica") { texteBrutGallica(r, ark: ark) }
                                    .secondaryButton()
                                    .disabled(gallicaBusy)
                                Button("OCR Mistral du PDF") { ocrPdfGallica(r, ark: ark) }
                                    .secondaryButton()
                                    .disabled(gallicaBusy)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.line, lineWidth: 1))
                    .cornerRadius(12)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Textes officiels (BO / éduscol) — consultables sans clé").displayFont(17, .bold)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        SubjectBadgePill(subject: .hlp)
                        Text("Spécialité HLP (Terminale — coeff. 16, 4 h)")
                            .font(.subheadline.weight(.bold))
                    }
                    if let url = URL(string: "https://www.education.gouv.fr/bo/19/Special8/MENE1921255A.htm") {
                        Link("Programme HLP terminale — arrêté du 19-7-2019 (NOR MENE1921255A)", destination: url)
                    }
                    if let url = URL(string: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N") {
                        Link("Épreuve HLP session 2027 — note de service du 11-9-2026 (NOR MENE2622659N)", destination: url)
                    }
                    if let url = URL(string: "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g") {
                        Link("Programmes et ressources HLP — éduscol", destination: url)
                    }
                }

                Divider().overlay(AppTheme.line)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        SubjectBadgePill(subject: .philo)
                        Text("Philosophie Tronc commun (Terminale voie générale — coeff. 8, 4 h)")
                            .font(.subheadline.weight(.bold))
                    }
                    if let url = URL(string: "https://www.education.gouv.fr/bo/19/Special8/MENE1921238A.htm") {
                        Link("Programme de philosophie terminale voie générale (17 notions & repères) — arrêté du 19-7-2019 (NOR MENE1921238A)", destination: url)
                    }
                    if let url = URL(string: "https://eduscol.education.gouv.fr/1710/programmes-et-ressources-en-philosophie-voie-g") {
                        Link("Programmes, ressources et repères philosophiques — éduscol", destination: url)
                    }
                }

                Divider().overlay(AppTheme.line)

                if let url = URL(string: "https://eduscol.education.gouv.fr/5199/annales-des-epreuves-du-baccalaureat-des-voies-generale-et-technologique") {
                    Link("Annales officielles du baccalauréat (HLP & Philosophie) — éduscol", destination: url)
                }
                Text("Corpus complet et règles de citation : `knowledge/sources-ouvertes-coach-hlp.md` dans le dépôt.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
            }
            .card()
        }
    }

    func chercher() {
        let t = terme.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        loading = true
        message = ""
        results = []
        Task {
            let found = await CorpusClient.searchAll(t)
            await MainActor.run {
                results = found
                loading = false
                if found.isEmpty {
                    message = "Aucun résultat \u{2014} essaie un autre terme (auteur, \u{0153}uvre, notion\u{2026})."
                }
            }
        }
    }

    func texteBrutGallica(_ r: CorpusResult, ark: String) {
        guard !gallicaBusy else { return }
        gallicaBusy = true
        message = ""
        Task {
            do {
                let texte = try await CorpusClient.fetchRawText(ark: ark)
                let urlTexte = CorpusClient.gallicaRawTextURL(ark: ark)
                let extrait = String(texte.prefix(12000))
                await MainActor.run {
                    gallicaBusy = false
                    store.openWidget(.coach); navigate(.accueil)
                    store.sendChat("Voici le texte brut Gallica de « \(r.titre) » (\(urlTexte)) :\n\n\(extrait)\n\nPeux-tu m'en faire une analyse HLP (problématique, plan possible, citations exploitables) en citant cette source et en recoupant avec le BO/éduscol si pertinent ?")
                }
            } catch {
                await MainActor.run {
                    gallicaBusy = false
                    message = "Texte brut Gallica indisponible (réseau ou document protégé) : \(error.localizedDescription)"
                }
            }
        }
    }

    func ocrPdfGallica(_ r: CorpusResult, ark: String) {
        guard !gallicaBusy else { return }
        guard let key = KeychainHelper.load(), !key.isEmpty else {
            message = "Clé API Mistral requise pour l'OCR Mistral du PDF \u{2014} renseigne-la dans Réglages (stockée dans le Keychain). Le « Texte brut Gallica » fonctionne sans clé."
            return
        }
        gallicaBusy = true
        message = ""
        Task {
            do {
                let urlPdf = CorpusClient.gallicaPdfURL(ark: ark)
                let markdown = try await APIMode.client(apiKey: key, model: MISTRAL_OCR_MODEL).ocrDocumentURL(urlPdf)
                let extrait = String(markdown.prefix(12000))
                await MainActor.run {
                    gallicaBusy = false
                    store.openWidget(.coach); navigate(.accueil)
                    store.sendChat("Voici le contenu OCR (Mistral OCR, \(MISTRAL_OCR_MODEL)) du PDF Gallica de « \(r.titre) » (\(urlPdf)) :\n\n\(extrait)\n\nPeux-tu m'en faire une analyse HLP (problématique, plan possible, citations exploitables) en citant cette source ?")
                }
            } catch {
                await MainActor.run {
                    gallicaBusy = false
                    message = "OCR Mistral du PDF Gallica impossible : \(error.localizedDescription)"
                }
            }
        }
    }
}
