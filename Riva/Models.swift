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
enum SourceError: Error { case invalid, oversized, unavailable, unsupported }

func webURL(_ raw: String) -> URL? {
    guard let u = URL(string:raw), u.scheme?.lowercased() == "https",
          u.user == nil, u.password == nil, let h = u.host?.lowercased(),
          h.contains("."), !h.hasSuffix(".local"), !h.hasSuffix(".localhost"),
          h.rangeOfCharacter(from:.letters) != nil, !h.contains(":") else { return nil }
    return u
}
