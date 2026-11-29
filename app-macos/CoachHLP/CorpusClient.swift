import Foundation

struct CorpusResult: Identifiable, Equatable {
    var id = UUID()
    var source: String
    var titre: String
    var detail: String
    var url: String
}

enum CorpusClient {
    private static let userAgent = "CoachHLP/1.0 (application locale education; contact: alexisarmstrong)"

    static func searchAll(_ term: String) async -> [CorpusResult] {
        async let wikidata = (try? await searchWikidata(term)) ?? []
        async let databnf = (try? await searchDataBnf(term)) ?? []
        async let gallica = (try? await searchGallica(term)) ?? []
        async let gouv = (try? await searchDataGouv(term)) ?? []
        return (await wikidata) + (await databnf) + (await gallica) + (await gouv)
    }

    private static func escaped(_ term: String) -> String {
        term.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func request(_ components: URLComponents) async throws -> Data {
        guard let url = components.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func searchWikidata(_ term: String) async throws -> [CorpusResult] {
        var c = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        c.queryItems = [
            URLQueryItem(name: "action", value: "wbsearchentities"),
            URLQueryItem(name: "search", value: term),
            URLQueryItem(name: "language", value: "fr"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "type", value: "item")
        ]
        let data = try await request(c)
        struct WResp: Decodable {
            struct S: Decodable {
                let id: String
                let label: String?
                let description: String?
            }
            let search: [S]
        }
        let decoded = try JSONDecoder().decode(WResp.self, from: data)
        return decoded.search.map {
            CorpusResult(
                source: "Wikidata",
                titre: $0.label ?? $0.id,
                detail: $0.description ?? "",
                url: "https://www.wikidata.org/wiki/\($0.id)"
            )
        }
    }

    static func searchDataBnf(_ term: String) async throws -> [CorpusResult] {
        let sparql = """
        SELECT ?s ?titre ?auteur WHERE {
          ?s rdfs:label ?titre .
          ?titre bif:contains '"\(escaped(term))*"' .
          OPTIONAL { ?s dcterms:creator ?c . ?c foaf:name ?auteur . }
        } LIMIT 8
        """
        var c = URLComponents(string: "https://data.bnf.fr/sparql")!
        c.queryItems = [URLQueryItem(name: "query", value: sparql)]
        guard let url = c.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        struct BnfResp: Decodable {
            struct Results: Decodable {
                struct Binding: Decodable {
                    struct V: Decodable { let value: String }
                    let s: V
                    let titre: V
                    let auteur: V?
                }
                let bindings: [Binding]
            }
            let results: Results
        }
        let decoded = try JSONDecoder().decode(BnfResp.self, from: data)
        return decoded.results.bindings.map {
            CorpusResult(
                source: "data.bnf.fr",
                titre: $0.titre.value,
                detail: $0.auteur?.value ?? "",
                url: $0.s.value
            )
        }
    }

    static func searchGallica(_ term: String) async throws -> [CorpusResult] {
        var c = URLComponents(string: "https://gallica.bnf.fr/SRU")!
        c.queryItems = [
            URLQueryItem(name: "version", value: "1.2"),
            URLQueryItem(name: "operation", value: "searchRetrieve"),
            URLQueryItem(name: "query", value: "(gallica all \"\(escaped(term))\")"),
            URLQueryItem(name: "maximumRecords", value: "8"),
            URLQueryItem(name: "recordSchema", value: "dc")
        ]
        let data = try await request(c)
        let parser = SRUParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.records.map {
            CorpusResult(
                source: "Gallica (BnF)",
                titre: $0.title.isEmpty ? term : $0.title,
                detail: $0.creator,
                url: $0.ark.isEmpty
                    ? "https://gallica.bnf.fr/services/engine/search/sru?operation=searchRetrieve&version=1.2&query=(gallica%20all%20%22\(term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? term)%22)"
                    : "https://gallica.bnf.fr/\($0.ark)"
            )
        }
    }

    static func arkOf(_ url: String) -> String? {
        guard let r = url.range(of: #"ark:/12148/[A-Za-z0-9]+"#, options: .regularExpression) else { return nil }
        return String(url[r])
    }

    static func gallicaPdfURL(ark: String) -> String {
        "https://gallica.bnf.fr/\(ark).pdf"
    }

    static func gallicaRawTextURL(ark: String) -> String {
        "https://gallica.bnf.fr/\(ark).texteBrut"
    }

    static func fetchRawText(ark: String) async throws -> String {
        var req = URLRequest(url: URL(string: gallicaRawTextURL(ark: ark))!)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func searchDataGouv(_ term: String) async throws -> [CorpusResult] {
        var c = URLComponents(string: "https://www.data.gouv.fr/api/1/datasets/")!
        c.queryItems = [
            URLQueryItem(name: "q", value: term),
            URLQueryItem(name: "page_size", value: "6")
        ]
        let data = try await request(c)
        struct GouvResp: Decodable {
            struct R: Decodable {
                let title: String?
                let description: String?
                let page: String?
            }
            let results: [R]
        }
        let decoded = try JSONDecoder().decode(GouvResp.self, from: data)
        return decoded.results.map {
            CorpusResult(
                source: "data.gouv.fr",
                titre: $0.title ?? "(sans titre)",
                detail: String(($0.description ?? "").prefix(140)),
                url: $0.page ?? "https://www.data.gouv.fr/"
            )
        }
    }
}

final class SRUParser: NSObject, XMLParserDelegate {
    var records: [(title: String, creator: String, ark: String)] = []
    private var current = (title: "", creator: "", ark: "")
    private var inRecord = false
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "record" {
            inRecord = true
            current = (title: "", creator: "", ark: "")
        }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "dc:title" where inRecord:
            current.title = value
        case "dc:creator" where inRecord:
            current.creator = value
        case "dc:identifier" where inRecord:
            if value.contains("ark:/") { current.ark = value }
        case "record" where inRecord:
            records.append(current)
            inRecord = false
        default:
            break
        }
        text = ""
    }
}
