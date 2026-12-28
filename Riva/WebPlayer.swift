import Foundation
import WebKit

/// A temporary, offscreen DOM reader. Only media URLs and fixed status codes leave the page.
@MainActor
final class WebVideoProbe: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var candidate: URL?
    private var failure: Error?
    private var committed = false
    private var ready = false
    private var frameRequested = false
    private var frameReadyAt: ContinuousClock.Instant?
    private var missing: SourceError = .unsupported
    private var frameBudget = 8
    private var active = true
    private let origin: URL
    private let embedded: URL?

    init(page: URL, embedded: URL? = nil) {
        origin = page
        self.embedded = embedded.flatMap { Self.page($0.absoluteString) }
    }

    static func page(_ raw: String) -> URL? {
        guard let url = webURL(raw), permits(url,mainFrame:true),
              !["mp4","m4v","mov","m3u8","m3u","txt","json","xml"].contains(url.pathExtension.lowercased())
        else { return nil }
        return url
    }

    // Only inspect standard media elements, in an isolated content world.
    // No synthetic clicks, network interception or access to the page's JS state.
    private static let observe = #"""
    (() => {
      const sent = new Set()
      const encrypted = new WeakSet()
      const excluded = 'aside,nav,footer,.ads,.ad,.advert,.advertisement,.sponsored,.trailer,.preview,.related,[hidden],[aria-hidden="true"],[data-ad],[data-ad-slot],[data-ad-unit]'
      const lazy = ['data-src','data-video-src','data-hls','data-hls-src','data-file']
      function report(value) {
        if (sent.has(value) || sent.size >= 16) return
        sent.add(value)
        window.webkit.messageHandlers.videoCandidate.postMessage(value)
      }
      function eligible(v) {
        return !v.closest(excluded) && !(v.loop && (v.muted || v.defaultMuted))
      }
      function visible(v) {
        const box = v.getBoundingClientRect()
        return box.width >= 100 && box.height >= 50 &&
          v.checkVisibility({opacityProperty:true,visibilityProperty:true})
      }
      function consider(src, type, current) {
        if (!src || src.length > 8192) return
        let u
        try { u = new URL(src, document.baseURI) } catch { return }
        if (u.protocol === 'blob:') { report('webOnly'); return }
        if (u.protocol !== 'https:' || u.username || u.password || u.href === location.href) return
        const typed = /^(?:video\/(?:mp4|quicktime|x-m4v)|(?:application|audio)\/(?:vnd\.apple\.mpegurl|x-mpegurl|mpegurl))(?:;|$)/i.test(type.trim())
        if (!/\.(?:mp4|mov|m4v|m3u8)$/i.test(u.pathname) && !typed && !current) return
        if (/\.(?:mpd|mkv|webm|avi|html?|js|gif|png|jpe?g|svg)$/i.test(u.pathname)) return
        report(u.href)
      }
      // Stylesheet loads and CSS changes can reveal a player without a DOM mutation.
      // Retry only while an eligible player is waiting for layout, within this probe.
      let layoutPending = false, layoutChecks = 12
      function scan() {
        let waiting = false
        for (const v of document.querySelectorAll('video')) {
          if (!eligible(v)) continue
          if (!visible(v)) { waiting = true; continue }
          if (v.mediaKeys || encrypted.has(v)) { report('protectedMedia'); continue }
          if (v.srcObject) { report('webOnly'); continue }
          report('missingMediaURL')
          consider(v.currentSrc, '', true)
          for (const el of [v, ...v.querySelectorAll('source')]) {
            const type = el.getAttribute('type') || ''
            for (const attr of ['src', ...lazy]) consider(el.getAttribute(attr), type, false)
          }
        }
        if (waiting && !layoutPending && layoutChecks > 0) {
          layoutPending = true
          layoutChecks--
          setTimeout(() => { layoutPending = false; schedule() }, 500)
        }
      }
      let pending = false
      function schedule() {
        if (pending) return
        pending = true
        setTimeout(() => { pending = false; scan() }, 100)
      }
      new MutationObserver(schedule).observe(document, {
        subtree:true, childList:true, attributes:true, attributeFilter:['src','type','hidden','style','class','aria-hidden',...lazy]
      })
      for (const event of ['loadstart','loadedmetadata','canplay','transitionend','animationend']) {
        document.addEventListener(event, schedule, true)
      }
      window.addEventListener('resize', schedule)
      document.addEventListener('encrypted', e => {
        if (!(e.target instanceof HTMLVideoElement)) return
        encrypted.add(e.target)
        if (eligible(e.target) && visible(e.target)) report('protectedMedia')
      }, true)
      report('ready')
      scan()
    })()
    """#

    func resolve(timeout: Duration = .seconds(8)) async throws -> URL {
        try Task.checkCancellation()
        guard Self.page(origin.absoluteString) != nil else { throw SourceError.invalid }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = false
        config.allowsPictureInPictureMediaPlayback = false
        let controller = config.userContentController
        controller.add(self,contentWorld:.defaultClient,name:"videoCandidate")
        controller.addUserScript(WKUserScript(source:Self.observe, injectionTime:.atDocumentEnd,
                                             forMainFrameOnly:false, in:.defaultClient))
        let view = WKWebView(frame:CGRect(x:0,y:0,width:390,height:760),configuration:config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.setAllMediaPlaybackSuspended(true,completionHandler:nil)
        defer {
            active = false
            view.stopLoading()
            view.pauseAllMediaPlayback()
            view.navigationDelegate = nil
            view.uiDelegate = nil
            controller.removeScriptMessageHandler(forName:"videoCandidate",contentWorld:.defaultClient)
            controller.removeAllUserScripts()
        }
        #if DEBUG && targetEnvironment(simulator)
        if Self.testing {
            view.loadHTMLString(Self.fixture(for:origin),baseURL:origin)
        } else {
            view.load(URLRequest(url:origin,timeoutInterval:8))
        }
        #else
        view.load(URLRequest(url:origin,timeoutInterval:8))
        #endif

        let deadline = ContinuousClock.now.advanced(by:timeout)
        while true {
            try Task.checkCancellation()
            if let failure { throw failure }
            if let candidate { return candidate }
            if ContinuousClock.now >= discoveryDeadline(deadline) { break }
            try await Task.sleep(for:.milliseconds(120))
        }
        guard ready else { throw URLError(.timedOut) }
        throw noCandidate
    }

    // Waiting for a slow frame may extend the probe by at most six seconds.
    // Once it arrives, keep only a short window for late HTML5 media setup.
    private func discoveryDeadline(_ normal: ContinuousClock.Instant) -> ContinuousClock.Instant {
        guard frameRequested else { return normal }
        let limit = normal.advanced(by:.seconds(6))
        guard let frameReadyAt else { return limit }
        return min(limit, max(normal, frameReadyAt.advanced(by:.seconds(2))))
    }

    private var noCandidate: SourceError {
        guard embedded != nil else { return missing }
        guard frameRequested else { return .embeddedNotRequested }
        guard frameReadyAt != nil else { return .embeddedNotReady }
        return missing == .unsupported ? .embeddedUnavailable : missing
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard active, message.name == "videoCandidate",
              let raw = message.body as? String, raw.utf8.count <= 8192 else { return }
        if message.frameInfo.isMainFrame {
            if raw == "ready" { ready = true; return }
            // A selected embedded player takes precedence over page previews.
            guard embedded == nil else { return }
        } else {
            guard let frame = message.frameInfo.request.url,
                  acceptsMessage(from:frame, host:message.frameInfo.securityOrigin.host) else { return }
            if let embedded {
                guard frame == embedded else { return }
                if raw == "ready" {
                    if frameReadyAt == nil { frameReadyAt = .now }
                    return
                }
            }
        }
        switch raw {
        case "ready": return
        case "protectedMedia":
            failure = SourceError.protectedMedia
        case "webOnly":
            missing = .webOnly
        case "missingMediaURL":
            if missing == .unsupported { missing = .missingMediaURL }
        default:
            guard candidate == nil, let url = webURL(raw), url != origin,
                  Self.permits(url,mainFrame:true) else { return }
            candidate = url
        }
    }

    private static func playerFrame(_ url: URL) -> Bool {
        let path = (url.host ?? "") + url.path
        return path.range(of:#"(?i)(?:^|[./_-])(embed|player|video|stream)(?:[./_-]|$)"#,
                          options:.regularExpression) != nil
    }

    static func permits(_ url: URL?, mainFrame: Bool) -> Bool {
        guard let url else { return false }
        if !mainFrame && ["about:blank","about:srcdoc"].contains(url.absoluteString) { return true }
        guard webURL(url.absoluteString) != nil else { return false }
        let host = (url.host ?? "").lowercased()
        if url.path.range(of:#"(?i)/(?:ads?|advertisements?|popunder|preroll|trailers?|previews?)(?:/|$)"#,
                          options:.regularExpression) != nil { return false }
        return !["doubleclick.net","googlesyndication.com","googleadservices.com","adservice.google.com"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
    }

    private func accepts(_ url: URL?, mainFrame: Bool) -> Bool {
        guard let url, Self.permits(url,mainFrame:mainFrame) else { return false }
        if url.host == origin.host { return true }
        // Preserve the full URL, including its query. This grants no host-wide
        // access and does not load an embedded document as a standalone page.
        guard !mainFrame else { return false }
        if url.scheme == "about" { return true }
        if let embedded { return url == embedded }
        return Self.playerFrame(url)
    }

    private func acceptsMessage(from frame: URL, host: String) -> Bool {
        guard accepts(frame,mainFrame:false) else { return false }
        if frame.scheme == "about" { return host == origin.host }
        return !host.isEmpty && host == frame.host
    }

    private func responseError(url: URL?, mainFrame: Bool, status: Int) -> SourceError? {
        guard status >= 400 else { return nil }
        if mainFrame { return .http(status) }
        if let embedded, url == embedded { return .embeddedHTTP(status) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard active, let frame = action.targetFrame, !frame.isMainFrame || !committed,
              action.request.httpMethod == "GET", action.navigationType == .other else { return .cancel }
        guard !action.shouldPerformDownload else {
            if frame.isMainFrame { failure = SourceError.attachment }
            return .cancel
        }
        guard let url = action.request.url, accepts(url,mainFrame:frame.isMainFrame) else {
            if frame.isMainFrame { failure = SourceError.redirect }
            return .cancel
        }
        if !frame.isMainFrame, url.scheme != "about", url.host != origin.host {
            guard frameBudget > 0 else { return .cancel }
            frameBudget -= 1
            do { try await Destination.check(url) }
            catch {
                if active, url == embedded { failure = error }
                return .cancel
            }
            guard active, !Task.isCancelled else { return .cancel }
        }
        if !frame.isMainFrame, url == embedded { frameRequested = true }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard active else { return .cancel }
        let http = response.response as? HTTPURLResponse
        let disposition = http?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased() ?? ""
        if let status = http?.statusCode, status >= 400 {
            if let error = responseError(url:response.response.url, mainFrame:response.isForMainFrame, status:status) {
                failure = error
            }
            return .cancel
        }
        guard accepts(response.response.url,mainFrame:response.isForMainFrame) else {
            if response.isForMainFrame { failure = SourceError.redirect }
            return .cancel
        }
        guard response.canShowMIMEType, !disposition.hasPrefix("attachment") else {
            if response.isForMainFrame || (embedded != nil && response.response.url == embedded) {
                failure = disposition.hasPrefix("attachment") ? SourceError.attachment : SourceError.unavailable
            }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        committed = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        if (error as? URLError)?.code == .cancelled || failure != nil { return }
        failure = error
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failure = SourceError.unavailable
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        completionHandler(nil)
    }

    #if DEBUG && targetEnvironment(simulator)
    static var testing: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--riva-native-fixture") || args.contains("--riva-smoke")
    }

    static func fixture(for url: URL) -> String {
        let setup: String
        switch url.lastPathComponent {
        case "empty": setup = ""
        case "lazy": setup = "setTimeout(() => v.dataset.src = '/lazy.m3u8', 180)"
        case "layout": setup = """
          // Changing a CSS rule leaves the video element and its attributes untouched.
          const sheet = document.head.appendChild(document.createElement('style')).sheet
          sheet.insertRule('video { visibility: hidden }')
          v.dataset.src = '/after-layout.mp4'
          setTimeout(() => sheet.deleteRule(0), 350)
        """
        case "typed": setup = """
          const s = document.createElement('source')
          s.type = 'application/vnd.apple.mpegurl'
          s.dataset.src = '/manifest?format=hls'
          v.append(s)
        """
        case "blob": setup = "v.src = 'blob:https://media.example.org/example'"
        case "protected": setup = "setTimeout(() => v.dispatchEvent(new Event('encrypted')), 180)"
        case "missing": setup = "v.dataset.src = 'http://media.example.org/unsafe.mp4'"
        default: setup = "setTimeout(() => v.src = '/fixture.mp4', 180)"
        }
        return """
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
        <div class="ads">Unrelated promotion</div>
        <script>
          const ad = document.createElement('video')
          ad.preload = 'none'
          ad.src = '/advert.mp4'
          document.querySelector('.ads').append(ad)
          const v = document.createElement('video')
          v.preload = 'none'
          if (\(!setup.isEmpty)) document.body.append(v)
          \(setup)
        </script>
        """
    }

    static func checkFixtures() async throws {
        guard testing else { throw SourceError.invalid }
        try await Reader.checkSelection()
        let site = URL(string:"https://media.example.org")!
        func probe(_ path: String) -> WebVideoProbe { WebVideoProbe(page:site.appendingPathComponent(path)) }
        guard !probe("test").accepts(URL(string:"https://other.example.org"),mainFrame:true),
              !permits(site.appendingPathComponent("ads/clip.mp4"),mainFrame:false) else {
            throw SourceError.invalid
        }
        let expected = URL(string:"https://cdn.example.net/abc/1?mode=inline")!
        let other = URL(string:"https://cdn.example.net/abc/1?mode=other")!
        let scoped = WebVideoProbe(page:site, embedded:expected)
        guard !probe("test").accepts(expected,mainFrame:false),
              scoped.accepts(expected,mainFrame:false),
              !scoped.accepts(expected,mainFrame:true), !scoped.accepts(other,mainFrame:false),
              !scoped.accepts(URL(string:"https://cdn.example.net/player/other"),mainFrame:false),
              scoped.acceptsMessage(from:expected,host:"cdn.example.net"),
              !scoped.acceptsMessage(from:expected,host:"other.example.net"),
              !scoped.acceptsMessage(from:other,host:"cdn.example.net"),
              scoped.responseError(url:expected,mainFrame:false,status:403) == .embeddedHTTP(403),
              scoped.responseError(url:other,mainFrame:false,status:403) == nil,
              scoped.responseError(url:expected,mainFrame:false,status:200) == nil,
              Language.it.playbackError(SourceError.embeddedHTTP(403)).contains("403") else {
            throw SourceError.invalid
        }
        guard scoped.noCandidate == .embeddedNotRequested, !scoped.noCandidate.offersPlayer else {
            throw SourceError.invalid
        }
        scoped.frameRequested = true
        guard scoped.noCandidate == .embeddedNotReady, !scoped.noCandidate.offersPlayer else {
            throw SourceError.invalid
        }
        let deadline = ContinuousClock.now.advanced(by:.seconds(8))
        guard scoped.discoveryDeadline(deadline) == deadline.advanced(by:.seconds(6)) else {
            throw SourceError.invalid
        }
        scoped.frameReadyAt = deadline.advanced(by:.seconds(5))
        guard scoped.discoveryDeadline(deadline) == deadline.advanced(by:.seconds(6)) else {
            throw SourceError.invalid
        }
        scoped.frameReadyAt = deadline.advanced(by:.seconds(1))
        guard scoped.discoveryDeadline(deadline) == deadline.advanced(by:.seconds(3)) else {
            throw SourceError.invalid
        }
        scoped.frameReadyAt = deadline.advanced(by:.seconds(-7))
        guard scoped.discoveryDeadline(deadline) == deadline else { throw SourceError.invalid }
        let unavailable: [SourceError] = [.embeddedHTTP(403),.http(401),.verification,.protectedMedia,
                                          .redirect,.localAddress,.attachment,.network(-1001)]
        guard scoped.noCandidate == .embeddedUnavailable, scoped.noCandidate.offersPlayer,
              SourceError.webOnly.offersPlayer, SourceError.missingMediaURL.offersPlayer,
              !unavailable.contains(where:\.offersPlayer) else { throw SourceError.invalid }
        let lazy = try await probe("lazy").resolve()
        let delayed = try await probe("layout").resolve()
        let typed = try await probe("typed").resolve()
        guard lazy == site.appendingPathComponent("lazy.m3u8"),
              delayed == site.appendingPathComponent("after-layout.mp4"),
              typed.absoluteString == "https://media.example.org/manifest?format=hls" else {
            throw SourceError.invalid
        }
        let failures: [(String,SourceError)] = [
            ("empty",.unsupported), ("missing",.missingMediaURL), ("blob",.webOnly), ("protected",.protectedMedia)
        ]
        for (path,expected) in failures {
            do {
                _ = try await probe(path).resolve(timeout:.seconds(2))
                throw SourceError.invalid
            } catch let error as SourceError where error == expected { continue }
        }
    }
    #endif
}
