import Foundation
import WebKit

final class Redirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(webURL(request.url?.absoluteString ?? "") == nil ? nil : request)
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

    nonisolated static func fetch(_ u: URL, session: URLSession) async throws -> (URL,String?) {
        let (bytes,response) = try await session.bytes(from:u)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let target = response.url, webURL(target.absoluteString) != nil else { throw SourceError.unavailable }
        let mime = response.mimeType?.lowercased() ?? ""
        if mime.hasPrefix("video/") || mime == "application/vnd.apple.mpegurl" { return (target,nil) }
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

    func read(_ raw: String, detail: Bool = false) async throws -> IndexPage {
        guard let u = webURL(raw) else { throw SourceError.invalid }
        if ["mp4","m4v","mov","m3u8"].contains(u.pathExtension.lowercased()) { return media(u) }
        let (target,body) = try await Self.fetch(u,session:session)
        guard let text = body else { return media(target) }
        return try await parse(text, target:target, detail:detail)
    }
    func parse(_ text: String, target:URL, detail:Bool) async throws -> IndexPage {
        let script = code + "\nreturn catalog(payload, endpoint, mode)"
        let output = try await parser.callAsyncJavaScript(script, arguments:[
            "payload":text,"endpoint":target.absoluteString,"mode":detail ? "detail" : "read"
        ], in:nil, contentWorld:.defaultClient)
        guard let json = output as? String else { throw SourceError.unsupported }
        return try JSONDecoder().decode(IndexPage.self,from:Data(json.utf8))
    }
    private func media(_ u: URL) -> IndexPage {
        let item = Film(title:u.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? "Video",
                        url:u.absoluteString,links:[u.absoluteString])
        return IndexPage(items:[item], streams:[u.absoluteString])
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
                if path == raw { throw error }
                result.partial = true
            }
        }
        guard !result.items.isEmpty || !result.searches.isEmpty else { throw SourceError.unsupported }
        result.partial = result.partial || !queue.isEmpty || result.items.count > 600
        result.items = Array(result.items.prefix(600))
        result.date = Date()
        return result
    }
    func expand(_ original: Film) async throws -> Film {
        if original.demo || !original.episodes.isEmpty || !original.links.isEmpty { return original }
        let page = try await read(original.url, detail:true)
        var item = original
        item.episodes = page.episodes
        item.links = page.streams
        if let same = page.items.first(where: { $0.id == original.id }) {
            if item.links.isEmpty { item.links = same.links }
            if item.image.isEmpty { item.image = same.image }
            if item.summary.isEmpty { item.summary = same.summary }
        }
        if item.links.isEmpty && item.episodes.isEmpty {
            item.links = page.items.flatMap(\.links).filter { $0 != original.url }
        }
        guard !item.links.isEmpty || !item.episodes.isEmpty else { throw SourceError.unsupported }
        return item
    }
    func playURL(_ raw: String, depth: Int = 0) async throws -> URL {
        if raw.hasPrefix("demo:"), let i = Int(raw.dropFirst(5)), (0..<6).contains(i),
           let clip = Bundle.main.url(forResource:"\(i)",withExtension:"mp4",subdirectory:"Media") { return clip }
        guard let u = webURL(raw) else { throw SourceError.invalid }
        if ["mp4","mov","m4v","m3u8"].contains(u.pathExtension.lowercased()) { return u }
        guard depth < 3 else { throw SourceError.unsupported }
        let page = try await read(raw,detail:true)
        if page.streams.contains(raw) { return u }
        guard let path = (page.streams + page.items.flatMap(\.links)).first(where: { $0 != raw })
        else { throw SourceError.unsupported }
        return try await playURL(path,depth:depth+1)
    }
}
