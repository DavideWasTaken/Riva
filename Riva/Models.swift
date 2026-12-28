import Foundation

enum Language: String, CaseIterable {
    case system, it, en
    static var initial: String {
        #if !targetEnvironment(macCatalyst)
        if let file = Bundle.main.url(forResource: "BuildLanguage", withExtension: "txt"),
           let code = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           ["it", "en"].contains(code) { return code }
        #endif
        return "system"
    }
    var italian: Bool { self == .it || (self == .system && Locale.preferredLanguages.first?.hasPrefix("it") == true) }
    func callAsFunction(_ it: String, _ en: String) -> String { italian ? it : en }
}
struct Episode: Codable, Identifiable, Hashable {
    let season, number: Int
    var title: String
    var links: [String]
    var id: String { "S\(season)E\(number)" }
}
struct Film: Codable, Identifiable, Hashable {
    var title, url: String
    var image = "", summary = ""
    var series = false
    var links: [String] = []
    var episodes: [Episode] = []
    var id: String { url.isEmpty ? (links.first ?? title) : url }
    var source: String { URL(string: id)?.host ?? "Web" }
    var isShow: Bool { series || !episodes.isEmpty }
}
struct IndexPage: Decodable {
    var items: [Film] = []
    var pages: [String] = []
    var streams: [String] = []
    var episodes: [Episode] = []
    var search = "", next = ""
    var mediaURL: String?
}
struct Channel: Codable, Identifiable {
    var id: String
    var items: [Film] = []
    var searches: [String] = []
    var failed = false
    var partial = false
    var date: Date?
    var name: String { URL(string: id)?.host ?? id }
}
struct Marker: Codable {
    var film: Film
    var part: Episode?
    var time: Double
    var duration: Double
    var date = Date()
    var progress: Double { duration > 0 ? min(1,time/duration) : 0 }
}
struct Shelf: Codable {
    var channels: [Channel] = []
    var saved: [Film] = []
    var history: [String:Marker] = [:]

    static func decode(_ data: Data) throws -> Shelf {
        var shelf = try JSONDecoder().decode(Shelf.self, from: data)
        // Older versions could bookmark or resume the built-in clips.
        func legacyClip(_ id: String) -> Bool { id.hasPrefix("demo:") }
        shelf.channels.removeAll { legacyClip($0.id) }
        for index in shelf.channels.indices {
            shelf.channels[index].items.removeAll { legacyClip($0.id) }
        }
        shelf.saved.removeAll { legacyClip($0.id) }
        shelf.history = shelf.history.filter { !legacyClip($0.key) && !legacyClip($0.value.film.id) }
        return shelf
    }
}
enum SourceError: Error { case invalid, oversized, unavailable, unsupported, http(Int) }

extension Language {
    func playbackError(_ error: Error) -> String {
        // Network errors may include private URLs. Only show messages we control.
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet:
                return self("Sei offline. Controlla la connessione.", "You’re offline. Check your connection.")
            case .networkConnectionLost:
                return self("Connessione interrotta. Riprova.", "Connection lost. Try again.")
            case .timedOut:
                return self("La sorgente non ha risposto in tempo.", "The source took too long to respond.")
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return self("Impossibile raggiungere la sorgente.", "Can’t reach the source.")
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                return self("Il certificato della sorgente non è valido. Connessione interrotta.",
                            "The source’s certificate is invalid. Connection stopped.")
            case .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection:
                return self("Impossibile stabilire una connessione sicura con la sorgente.",
                            "Can’t establish a secure connection to the source.")
            default:
                return self("Errore di connessione alla sorgente.", "Couldn’t connect to the source.")
            }
        }
        guard let source = error as? SourceError else {
            return self("Impossibile caricare il video. Riprova.", "Couldn’t load the video. Try again.")
        }
        switch source {
        case .invalid:
            return self("Il link del video non è valido.", "The video link is invalid.")
        case .oversized:
            return self("La pagina è troppo grande per essere letta.", "The page is too large to load.")
        case .unavailable:
            return self("La sorgente non è disponibile.", "The source is unavailable.")
        case .unsupported:
            return self("Nessun video compatibile trovato. La pagina potrebbe richiedere un lettore web.",
                        "No compatible video found. This page may require a web player.")
        case .http(401):
            return self("La sorgente richiede l’accesso (401).", "The source requires sign-in (401).")
        case .http(403):
            return self("La sorgente ha negato l’accesso (403).", "The source denied access (403).")
        case .http(404), .http(410):
            return self("Contenuto non trovato sulla sorgente.", "Content not found on the source.")
        case .http(429):
            return self("Troppe richieste. Riprova tra poco.", "Too many requests. Try again shortly.")
        case .http(500...599):
            return self("Errore del server. Riprova più tardi.", "Server error. Try again later.")
        case .http:
            return self("La sorgente ha restituito un errore.", "The source returned an error.")
        }
    }
}

func webURL(_ raw: String) -> URL? {
    guard let u = URL(string:raw), u.scheme?.lowercased() == "https",
          u.user == nil, u.password == nil, let h = u.host?.lowercased(),
          h.contains("."), !h.hasSuffix(".local"), !h.hasSuffix(".localhost"),
          h.rangeOfCharacter(from:.letters) != nil, !h.contains(":") else { return nil }
    return u
}
