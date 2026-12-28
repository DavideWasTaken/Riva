import Foundation
import WebKit

final class Redirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Follow explicitly in fetch so every destination is checked before use.
        completionHandler(nil)
    }
}

// Scoped to the selected document. Embedded URLs never enter Film or Shelf.
struct VideoPage {
    let url: URL
    let frame: URL?
    let deferred: Bool

    @MainActor init?(_ raw: String, embedded: String? = nil, deferred: Bool = false) {
        self.deferred = deferred
        guard let page = WebVideoProbe.page(raw) else { return nil }
        url = page
        if let embedded, let frameURL = WebVideoProbe.page(embedded), frameURL != page {
            frame = frameURL
        } else {
            frame = nil
        }
    }
}

private extension IndexPage {
    // Both URLs identify the selected item after a validated HTML redirect.
    // A recommendation on the same page must never supply its media.
    func matchingItem(for requested: String) -> Film? {
        if let match = items.first(where: { $0.id == requested }) { return match }
        guard let final = documentURL?.absoluteString, final != requested else { return nil }
        return items.first { $0.id == final }
    }
}

@MainActor
final class Reader {
    private let parser: WKWebView
    private let code: String
    private let session: URLSession
    init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        parser = WKWebView(frame:.zero, configuration:config)
        let file = Bundle.main.url(forResource:"Catalog",withExtension:"js")!
        code = (try? String(contentsOf:file,encoding:.utf8)) ?? ""
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 12
        options.timeoutIntervalForResource = 24
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration:options,delegate:Redirects(),delegateQueue:nil)
    }

    nonisolated static func fetch(_ u: URL, session: URLSession, headersOnly:Bool = false) async throws -> (URL,String?) {
        var address = u
        var visited = Set<URL>()
        while visited.count < 6, visited.insert(address).inserted {
            try await Destination.check(address)
            var request = URLRequest(url:address)
            if headersOnly {
                request.httpMethod = "HEAD"
                request.timeoutInterval = 4
            }
            let (bytes,response) = try await session.bytes(for:request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse,
                  let target = response.url, webURL(target.absoluteString) != nil else { throw SourceError.unavailable }
            if [301,302,303,307,308].contains(http.statusCode) {
                guard let location = http.value(forHTTPHeaderField:"Location"),
                      let next = URL(string:location,relativeTo:target)?.absoluteURL,
                      webURL(next.absoluteString) != nil else { throw SourceError.redirect }
                address = next
                continue
            }
            guard (200...299).contains(http.statusCode) else { throw SourceError.http(http.statusCode) }
            let mime = response.mimeType?.lowercased() ?? ""
            if headersOnly {
                guard http.statusCode == 200, mime == "text/html",
                      http.value(forHTTPHeaderField:"Content-Disposition") == nil else { throw SourceError.unsupported }
                return (target,nil)
            }
            // The same MIME type can identify an M3U catalog and an HLS playlist.
            // Let Catalog.js distinguish them using the manifest tags.
            if mime.hasPrefix("video/") { return (target,nil) }
            let catalogType = ["application/json","text/plain","application/vnd.apple.mpegurl",
                               "application/x-mpegurl","audio/mpegurl","audio/x-mpegurl"].contains(mime)
            if http.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().hasPrefix("attachment") == true,
               !catalogType {
                throw SourceError.attachment
            }
            let limit = 3_000_000
            guard response.expectedContentLength <= Int64(limit) else { throw SourceError.oversized }
            var body = Data()
            for try await byte in bytes {
                guard body.count < limit else { throw SourceError.oversized }
                body.append(byte)
            }
            try Task.checkCancellation()
            return (target,String(decoding:body,as:UTF8.self))
        }
        throw SourceError.redirect
    }

    func titleDestination(_ film:Film) async -> URL? {
        guard let url = webURL(film.url) else { return nil }
        return try? await Self.fetch(url,session:session,headersOnly:true).0
    }

    func read(_ raw: String, detail: Bool = false) async throws -> IndexPage {
        guard let u = webURL(raw) else { throw SourceError.invalid }
        if ["mp4","m4v","mov","m3u8"].contains(u.pathExtension.lowercased()) { return media(u) }
        #if DEBUG && targetEnvironment(simulator)
        if WebVideoProbe.testing {
            return try await parse(WebVideoProbe.fixture(for:u),target:u,detail:detail)
        }
        #endif
        let (target,body) = try await Self.fetch(u,session:session)
        guard let text = body else { return media(target) }
        return try await parse(text, target:target, detail:detail)
    }
    func parse(_ text: String, target:URL, detail:Bool) async throws -> IndexPage {
        let script = code + "\nreturn catalog(payload, endpoint, mode)"
        do {
            let output = try await parser.callAsyncJavaScript(script, arguments:[
                "payload":text,"endpoint":target.absoluteString,"mode":detail ? "detail" : "read"
            ], in:nil, contentWorld:.defaultClient)
            guard let json = output as? String else { throw SourceError.parse }
            var page = try JSONDecoder().decode(IndexPage.self,from:Data(json.utf8))
            if page.verification == true { throw SourceError.verification }
            // String(decoding:as:) preserves an initial UTF-8 byte order mark.
            if text.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }) == "<" { page.documentURL = target }
            return page
        } catch let error as SourceError { throw error }
        catch {
            try Task.checkCancellation()
            throw SourceError.parse
        }
    }
    private func media(_ u: URL) -> IndexPage {
        let item = Film(title:u.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? "Video",
                        url:u.absoluteString,links:[u.absoluteString])
        return IndexPage(items:[item],streams:[u.absoluteString],mediaURL:u.absoluteString)
    }
    func index(_ raw: String) async throws -> Channel {
        var result = Channel(id:raw)
        var queue = [raw], seen = Set<String>(), titles = Set<String>()
        while !queue.isEmpty && seen.count < 12 && titles.count < 600 {
            try Task.checkCancellation()
            let path = queue.removeFirst()
            guard seen.insert(path).inserted else { continue }
            do {
                let page = try await read(path)
                result.items += page.items.filter { titles.insert($0.id).inserted }
                if !page.search.isEmpty && !result.searches.contains(page.search) { result.searches.append(page.search) }
                if seen.count == 1 { queue += page.pages }
                if !page.next.isEmpty { queue.append(page.next) }
            } catch {
                try Task.checkCancellation()
                if path == raw || error is CancellationError || SourceError.capture(error).cancelled { throw error }
                if result.lastIssue == nil { result.lastIssue = SourceError.capture(error) }
                result.partial = true
            }
        }
        try Task.checkCancellation()
        guard !result.items.isEmpty || !result.searches.isEmpty else { throw result.lastIssue ?? SourceError.emptyCatalog }
        result.partial = result.partial || !queue.isEmpty || result.items.count > 600
        result.items = Array(result.items.prefix(600))
        result.date = Date()
        result.lastAttempt = result.date
        return result
    }
    func expand(_ original: Film) async throws -> (film: Film, document: VideoPage?) {
        if !original.episodes.isEmpty || !original.links.isEmpty { return (original,nil) }
        let page = try await read(original.url, detail:true)
        let document = page.documentURL.flatMap {
            VideoPage($0.absoluteString, embedded:page.embeddedPage, deferred:page.deferredFrame == true)
        }
        var item = original
        item.episodes = page.episodes
        item.links = page.streams
        if let same = page.matchingItem(for:original.id) {
            if item.links.isEmpty { item.links = same.links }
            if item.image.isEmpty { item.image = same.image }
            if item.summary.isEmpty { item.summary = same.summary }
        }
        // An HTML title can create its video only after JavaScript runs.
        // Leave the page inert until the user actually taps Play.
        guard !item.links.isEmpty || !item.episodes.isEmpty || document != nil
        else { throw SourceError.unsupported }
        return (item,document)
    }

    func playURL(_ paths: [String], titlePage: VideoPage? = nil, preference: PlayerPreference = .automatic,
                 onPlayer: (VideoPage) -> Void = { _ in }) async throws -> URL {
        let url = try await Self.select(paths, titlePage:titlePage, preference:preference, onPlayer:onPlayer) { path in
            try await self.read(path,detail:true)
        } probe: { page in
            try await Destination.check(page.url)
            return try await WebVideoProbe(page:page.url, embedded:page.frame).resolve()
        }
        try await Destination.check(url)
        return url
    }

    // Only the chosen embed and the matching title may be probed. Never use a
    // different episode or re-open an access denial, certificate failure or gate.
    static func select(_ paths: [String], titlePage: VideoPage?,
                       preference: PlayerPreference = .automatic,
                       onPlayer: (VideoPage) -> Void = { _ in },
                       readPage: (String) async throws -> IndexPage,
                       probe: (VideoPage) async throws -> URL) async throws -> URL {
        func preferPlayer(_ page: VideoPage) throws {
            guard preference == .embedded, page.frame != nil else { return }
            try Task.checkCancellation()
            onPlayer(page)
            throw SourceError.embeddedUnavailable
        }
        if let titlePage { try preferPlayer(titlePage) }
        var pages = [VideoPage]()
        var failure = SourceError.unsupported
        do {
            return try await resolve(paths) { path in
                let page = try await readPage(path)
                if page.mediaURL == nil, page.episodes.isEmpty,
                   let document = page.documentURL,
                   let selected = VideoPage(document.absoluteString, embedded:page.embeddedPage, deferred:page.deferredFrame == true),
                   page.streams.isEmpty || selected.frame != nil {
                    try preferPlayer(selected)
                    if let index = pages.firstIndex(where:{ $0.url == selected.url }) {
                        if selected.frame != nil { pages[index] = selected }
                    } else { pages.append(selected) }
                }
                return page
            }
        } catch {
            try Task.checkCancellation()
            failure = SourceError.capture(error)
            switch failure {
            case .unsupported, .http(404), .http(410): break
            default: throw error
            }
        }
        if let title = titlePage {
            let matching = pages.first { $0.url == title.url && $0.frame != nil }
            pages = Array(pages.filter { $0.url != title.url }.prefix(1)) + [matching ?? title]
        }
        var fallback: (VideoPage, SourceError)?
        for page in pages.prefix(2) {
            try Task.checkCancellation()
            do { return try await probe(page) }
            catch {
                try Task.checkCancellation()
                let observed = SourceError.capture(error)
                let issue: SourceError = observed == .embeddedNotRequested && page.deferred && preference == .automatic
                    ? .deferredPlayer : observed
                // Remember only the verified page that produced the error. A
                // later native success or denial must suppress this offer.
                if preference == .automatic, issue.offersPlayer, page.frame != nil, fallback == nil {
                    fallback = (page,issue)
                }
                switch issue {
                case .unsupported: continue
                case .embeddedUnavailable, .deferredPlayer, .webOnly, .missingMediaURL, .http(404), .http(410):
                    if failure != .webOnly { failure = issue }
                default: throw error
                }
            }
        }
        if let (page,issue) = fallback {
            onPlayer(page)
            throw issue
        }
        throw failure
    }

    // Visit only candidates for the selected title. A page that links back to
    // itself isn't evidence of media. Only a response or a manifest can confirm it.
    static func resolve(_ paths: [String], readPage: (String) async throws -> IndexPage) async throws -> URL {
        var pending = paths.prefix(4).map { ($0,0) }
        var seen = Set<URL>()
        var failure: Error = SourceError.unsupported
        var requests = 0
        while !pending.isEmpty {
            try Task.checkCancellation()
            let (path,depth) = pending.removeFirst()
            guard let url = webURL(path) else { failure = SourceError.invalid; continue }
            if ["mp4","m4v","mov","m3u8"].contains(url.pathExtension.lowercased()) { return url }
            guard depth < 3, requests < 8, seen.insert(url).inserted else { continue }
            requests += 1
            do {
                let page = try await readPage(path)
                if let media = page.mediaURL.flatMap(webURL) { return media }
                if let document = page.documentURL { seen.insert(document) }
                let same = page.matchingItem(for:path)
                let links = page.streams.isEmpty ? same?.links ?? [] : page.streams
                pending.insert(contentsOf:links.prefix(4).map { ($0,depth+1) },at:0)
            } catch {
                try Task.checkCancellation()
                switch SourceError.capture(error) {
                case .unsupported: continue
                case .embeddedUnavailable, .protectedMedia, .verification, .http(401), .http(403), .http(451): throw error
                default: failure = error
                }
            }
        }
        throw failure
    }

    #if DEBUG && targetEnvironment(simulator)
    static func checkSelection() async throws {
        let link = "https://media.example.org/episode"
        let final = URL(string:"https://media.example.org/watch/1")!
        let frame = "https://cdn.example.net/abc/1?mode=inline"
        let direct = final.appendingPathComponent("clip.mp4")
        let selected = IndexPage(documentURL:final,embeddedPage:frame)
        var offers = [VideoPage]()
        for preference in [PlayerPreference.automatic, .native, .embedded] {
            var probes = 0
            offers.removeAll()
            do {
                _ = try await select([link],titlePage:nil,preference:preference,onPlayer:{ offers.append($0) }) { _ in
                    selected
                } probe: { _ in
                    probes += 1
                    throw SourceError.embeddedUnavailable
                }
                throw SourceError.invalid
            } catch SourceError.embeddedUnavailable {}
            guard probes == (preference == .embedded ? 0 : 1) else { throw SourceError.invalid }
            if preference == .native {
                guard offers.isEmpty else { throw SourceError.invalid }
            } else {
                guard offers.count == 1, offers.first?.url == final,
                      offers.first?.frame?.absoluteString == frame else { throw SourceError.invalid }
            }
        }
        offers.removeAll()
        do {
            _ = try await select([link],titlePage:VideoPage(link),onPlayer:{ offers.append($0) }) { _ in
                selected
            } probe: { page in
                throw page.frame != nil ? SourceError.webOnly : SourceError.http(403)
            }
            throw SourceError.invalid
        } catch SourceError.http(403) {}
        guard offers.isEmpty else { throw SourceError.invalid }

        do {
            _ = try await select([],titlePage:VideoPage(link,embedded:frame,deferred:true),
                                 onPlayer:{ offers.append($0) }) { _ in
                throw SourceError.invalid
            } probe: { _ in throw SourceError.embeddedNotRequested }
            throw SourceError.invalid
        } catch SourceError.deferredPlayer {}
        guard offers.count == 1, offers.first?.deferred == true else { throw SourceError.invalid }

        let redirected = try await resolve([link]) { _ in
            IndexPage(items:[Film(title:"Other",url:"https://media.example.org/other",links:[link]),
                             Film(title:"Selected",url:final.absoluteString,links:[direct.absoluteString])],
                      documentURL:final)
        }
        guard redirected == direct else { throw SourceError.invalid }
    }
    #endif
}
