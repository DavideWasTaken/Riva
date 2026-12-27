import Foundation
import Combine

@MainActor
final class Library: ObservableObject {
    @Published var language: Language {
        didSet { UserDefaults.standard.set(language.rawValue,forKey:"language") }
    }
    @Published var shelf: Shelf
    @Published var busy = Set<String>()
    @Published var warning = false
    let reader = Reader()
    private let file: URL
    init() {
        let start = Language(rawValue:UserDefaults.standard.string(forKey:"language") ?? Language.initial) ?? .system
        language = start
        UserDefaults.standard.set(start.rawValue,forKey:"language")
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let path = folder.appendingPathComponent("Library.json")
        file = path
        shelf = (try? JSONDecoder().decode(Shelf.self,from:Data(contentsOf:path))) ?? Shelf()
    }

    func save() {
        do {
            try JSONEncoder().encode(shelf).write(to:file,options:[.atomic,.completeFileProtectionUnlessOpen])
            warning = false
        } catch { warning = true }
    }
    var films: [Film] {
        let remote = shelf.channels.flatMap(\.items)
        var seen = Set<String>()
        return remote.filter { seen.insert($0.id).inserted } + (shelf.showDemo ? Film.samples : [])
    }
    var recent: [Marker] {
        shelf.history.values.filter { $0.time > 0 && $0.progress < 0.96 && (!$0.film.demo || shelf.showDemo) }
            .sorted { $0.date > $1.date }
    }
    func toggle(_ film: Film) {
        if shelf.saved.contains(where: { $0.id == film.id }) { shelf.saved.removeAll { $0.id == film.id } }
        else { shelf.saved.insert(film,at:0) }
        save()
    }
    func update(_ address: String) async {
        guard !busy.contains(address) else { return }
        busy.insert(address)
        defer { busy.remove(address) }
        if !shelf.channels.contains(where: { $0.id == address }) { shelf.channels.append(Channel(id:address)) }
        do {
            let item = try await reader.index(address)
            if let i = shelf.channels.firstIndex(where: { $0.id == address }) {
                shelf.channels[i] = item
                if shelf.showDemo && !item.items.isEmpty { shelf.showDemo = false }
            }
        } catch {
            if let i = shelf.channels.firstIndex(where: { $0.id == address }) { shelf.channels[i].failed = true }
        }
        save()
    }
    func refresh(_ ids: [String]) async {
        await withTaskGroup(of:Void.self) { group in
            for (i,key) in ids.enumerated() {
                if i >= 3 { _ = await group.next() }
                group.addTask { await self.update(key) }
            }
        }
    }
    func search(_ term:String) async -> [Film] {
        let encoded = term.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        let pages = shelf.channels.flatMap(\.searches).prefix(18)
        return await withTaskGroup(of:[Film].self) { group in
            var results = [Film]()
            for (i,pattern) in pages.enumerated() {
                if Task.isCancelled { break }
                if i >= 4 { results += await group.next() ?? [] }
                let path = pattern.replacingOccurrences(of:"RIVAQUERY",with:encoded)
                group.addTask { [reader] in
                    guard let page = try? await reader.read(path) else { return [] }
                    return page.items
                }
            }
            for await batch in group { results += batch }
            return results
        }
    }
}
