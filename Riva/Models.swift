import Foundation

enum PlayerPreference: String, Codable, Hashable, CaseIterable {
    case automatic, native, embedded
}

struct SearchOutcome {
    var items: [Film] = []
    var failed = 0
    var attempted = 0

    mutating func add(_ batch: [Film]?) {
        attempted += 1
        if let batch { items += batch } else { failed += 1 }
    }
}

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
    // View context only. Avoid copying a channel's import URL into bookmarks.
    var channelID: String?
    var channelToken: UUID?
    private enum CodingKeys: String, CodingKey { case title, url, image, summary, series, links, episodes, channelToken }
    var id: String { url.isEmpty ? (links.first ?? title) : url }
    var source: String { URL(string: id)?.host ?? "Web" }
    var isShow: Bool { series || !episodes.isEmpty }
    func next(after part: Episode?) -> Episode? {
        guard let part, episodes.contains(where:{ $0.id == part.id }) else { return nil }
        return episodes.filter { ($0.season,$0.number) > (part.season,part.number) && !$0.links.isEmpty }
            .min { ($0.season,$0.number) < ($1.season,$1.number) }
    }

    func assigned(to channel: String) -> Film {
        var copy = self
        copy.channelID = channel
        return copy
    }
}
struct IndexPage: Decodable {
    var items: [Film] = []
    var pages: [String] = []
    var streams: [String] = []
    var episodes: [Episode] = []
    var search = "", next = ""
    var mediaURL: String?
    var verification: Bool?
    var documentURL: URL?
    var embeddedPage: String?
    var deferredFrame: Bool?
}
struct Channel: Codable, Identifiable {
    var id: String
    var items: [Film] = []
    var searches: [String] = []
    var failed = false
    var partial = false
    var date: Date?
    var lastAttempt: Date?
    var lastIssue: SourceError?
    var player: PlayerPreference?
    var token: UUID?
    var name: String { URL(string: id)?.host ?? id }

    // Narrow the explicit duplicate check to matching HTML cards on one host.
    // Matching names alone never establish an alias.
    var possibleDuplicates: [Film] {
        var groups = [String:[Film]]()
        for film in items where film.links.isEmpty && film.episodes.isEmpty {
            guard let url = webURL(film.url), url.query == nil, url.fragment == nil,
                  url.pathExtension.lowercased() == "html", let host = url.host else { continue }
            let key = [host,film.title.lowercased(),url.lastPathComponent].joined(separator:"\n")
            groups[key,default:[]].append(film)
        }
        return groups.keys.sorted().compactMap { groups[$0] }.filter { $0.count == 2 }.prefix(2).flatMap { $0 }
    }

    mutating func recordFailure(_ error: Error) {
        failed = true
        lastAttempt = Date()
        lastIssue = SourceError.capture(error)
    }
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
    var destinations: [String:String]?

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
func webURL(_ raw: String) -> URL? {
    guard raw.utf8.count <= 8192, !raw.contains("\\"), let u = URL(string:raw), u.scheme?.lowercased() == "https",
          u.user == nil, u.password == nil, let h = u.host?.lowercased(),
          h.contains("."), !h.hasSuffix("."), !h.hasSuffix(".local"), !h.hasSuffix(".localhost"),
          h.rangeOfCharacter(from:.letters) != nil, !h.contains(":") else { return nil }
    return u
}
