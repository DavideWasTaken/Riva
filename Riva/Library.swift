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
    private let file: URL?
    init() {
        let start = Language(rawValue:UserDefaults.standard.string(forKey:"language") ?? Language.initial) ?? .system
        language = start
        UserDefaults.standard.set(start.rawValue,forKey:"language")
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let path = folder.appendingPathComponent("Library.json")
        file = path
        shelf = (try? Shelf.decode(Data(contentsOf:path))) ?? Shelf()
    }

    #if DEBUG && targetEnvironment(simulator)
    init(testShelf: Shelf) {
        file = nil
        language = .it
        shelf = testShelf
    }
    #endif

    func save() {
        guard let file else { return }
        if let destinations = shelf.destinations {
            let ids = Set(shelf.channels.flatMap { $0.items.map(\.id) } + shelf.saved.map(\.id) + Array(shelf.history.keys))
            let kept = destinations.filter { ids.contains($0.key) }
            if kept.count != destinations.count { shelf.destinations = kept.isEmpty ? nil : kept }
        }
        do {
            try JSONEncoder().encode(shelf).write(to:file,options:[.atomic,.completeFileProtectionUnlessOpen])
            warning = false
        } catch { warning = true }
    }
    func preference(for sourceID:String) -> PlayerPreference {
        shelf.channels.first { $0.id == sourceID }?.player ?? .automatic
    }

    func preference(for film:Film) -> PlayerPreference {
        if let id = film.channelID { return preference(for:id) }
        if let token = film.channelToken {
            return shelf.channels.first { $0.token == token }?.player ?? .automatic
        }
        let matches = shelf.channels.filter { $0.items.contains(where:{ $0.id == film.id }) }
        return matches.count == 1 ? matches.first?.player ?? .automatic : .automatic
    }

    private func linked(_ film:Film) -> Film {
        guard let id = film.channelID, let index = shelf.channels.firstIndex(where:{ $0.id == id }) else { return film }
        if shelf.channels[index].token == nil { shelf.channels[index].token = UUID() }
        var result = film
        result.channelToken = shelf.channels[index].token
        return result
    }

    func setPreference(_ preference:PlayerPreference, for sourceID:String) {
        guard let index = shelf.channels.firstIndex(where:{ $0.id == sourceID }) else { return }
        shelf.channels[index].player = preference == .automatic ? nil : preference
        save()
    }

    // Only observed, stable destinations can join two cards. Avoid collapsing
    // unrelated titles redirected to an index, a login page or a signed URL.
    func observe(_ film:Film, destination:URL?) {
        guard let destination, let original = webURL(film.url),
              original.query == nil, destination.query == nil,
              original.fragment == nil, destination.fragment == nil,
              !original.lastPathComponent.isEmpty,
              original.lastPathComponent == destination.lastPathComponent,
              destination.path != "/", !destination.hasDirectoryPath,
              !["login","signin","index","index.php","index.html"].contains(destination.lastPathComponent.lowercased())
        else { return }
        let value = destination == original ? nil : destination.absoluteString
        guard shelf.destinations?[film.id] != value else { return }
        var records = shelf.destinations ?? [:]
        records[film.id] = value
        shelf.destinations = records
        save()
    }

    private func key(_ id:String) -> String { shelf.destinations?[id] ?? id }

    func uniqueFilms(_ items:[Film]) -> [Film] {
        var index = [String:Int]()
        var output = [Film]()
        for item in items {
            let id = key(item.id)
            if let i = index[id] {
                if output[i].image.isEmpty && !item.image.isEmpty { output[i] = item }
            } else {
                index[id] = output.count
                output.append(item)
            }
        }
        return output
    }
    func items(in channel:Channel) -> [Film] {
        uniqueFilms(channel.items.map { $0.assigned(to:channel.id) })
    }
    var films: [Film] {
        uniqueFilms(shelf.channels.flatMap { items(in:$0) })
    }
    var recent: [Marker] {
        let catalog = Dictionary(uniqueKeysWithValues:films.map { (key($0.id),$0) })
        var seen = Set<String>()
        return shelf.history.values.sorted { $0.date > $1.date }.compactMap { marker in
            let id = key(marker.film.id)
            guard seen.insert(id).inserted, marker.time > 0, marker.progress < 0.96 else { return nil }
            var item = marker
            if let current = catalog[id] { item.film = current }
            else if let token = marker.film.channelToken {
                item.film.channelID = shelf.channels.first { $0.token == token }?.id
            }
            return item
        }
    }
    func marker(for film:Film) -> Marker? {
        guard let records = shelf.destinations, !records.isEmpty else { return shelf.history[film.id] }
        let id = key(film.id)
        return shelf.history.values.filter { key($0.film.id) == id }.max { $0.date < $1.date }
    }
    func record(_ film:Film, part:Episode?, time:Double, duration:Double) {
        guard time.isFinite, duration.isFinite, duration > 0, time > 0 else { return }
        let id = key(film.id)
        var history = shelf.history.filter { key($0.key) != id }
        history[film.id] = Marker(film:linked(film),part:part,time:min(time,duration),duration:duration)
        shelf.history = history
        save()
    }
    func isSaved(_ film:Film) -> Bool {
        shelf.saved.contains { key($0.id) == key(film.id) }
    }
    func toggle(_ film: Film) {
        if isSaved(film) { shelf.saved = shelf.saved.filter { key($0.id) != key(film.id) } }
        else {
            let item = linked(film)
            shelf.saved.insert(item,at:0)
        }
        save()
    }
    func update(_ address: String, checkDuplicates:Bool = false) async {
        guard !busy.contains(address) else { return }
        busy.insert(address)
        defer { busy.remove(address) }
        let added = !shelf.channels.contains(where: { $0.id == address })
        if added { shelf.channels.append(Channel(id:address)) }
        do {
            var item = try await reader.index(address)
            try Task.checkCancellation()
            if let i = shelf.channels.firstIndex(where: { $0.id == address }) {
                item.player = shelf.channels[i].player
                item.token = shelf.channels[i].token
                shelf.channels[i] = item
            }
            if checkDuplicates {
                let candidates = item.possibleDuplicates
                await withTaskGroup(of:(Film,URL?).self) { group in
                    for card in candidates {
                        group.addTask { [reader] in (card,await reader.titleDestination(card)) }
                    }
                    for await (film,url) in group {
                        guard !Task.isCancelled, shelf.channels.contains(where: { $0.id == address }) else { break }
                        observe(film,destination:url)
                    }
                }
            }
        } catch {
            if Task.isCancelled || error is CancellationError || SourceError.capture(error).cancelled {
                if added {
                    shelf.channels.removeAll { $0.id == address }
                    save()
                }
                return
            }
            if let i = shelf.channels.firstIndex(where: { $0.id == address }) {
                shelf.channels[i].recordFailure(error)
            }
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
    func search(_ term:String) async -> SearchOutcome {
        let encoded = term.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        let pages = shelf.channels.flatMap { channel in
            channel.searches.map { (channel.id,$0) }
        }.prefix(18)
        return await withTaskGroup(of:[Film]?.self) { group in
            var results = SearchOutcome()
            for (i,pair) in pages.enumerated() {
                if i >= 4, let batch = await group.next() { results.add(batch) }
                if Task.isCancelled { group.cancelAll(); break }
                let (id,pattern) = pair
                let path = pattern.replacingOccurrences(of:"RIVAQUERY",with:encoded)
                group.addTask { [reader] in
                    guard let page = try? await reader.read(path) else { return nil }
                    return page.items.map { $0.assigned(to:id) }
                }
            }
            for await batch in group { results.add(batch) }
            return results
        }
    }
}
