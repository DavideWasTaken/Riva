import Foundation
import WebKit

/// A temporary, offscreen DOM reader. The only output is an HTTPS media URL.
@MainActor
final class WebVideoProbe: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var candidate: URL?
    private var failure: Error?
    private var committed = false
    private let origin: URL

    init(page: URL) { origin = page }

    static func page(_ raw: String) -> URL? {
        guard let url = webURL(raw),
              !["mp4","m4v","mov","m3u8","m3u","txt","json","xml"].contains(url.pathExtension.lowercased())
        else { return nil }
        return url
    }

    // Only inspect standard media elements, in an isolated content world.
    // No synthetic clicks, network interception or access to the page's JS state.
    private static let observe = #"""
    (() => {
      const sent = new Set()
      const excluded = 'aside,nav,footer,.ads,.ad,.advertisement,.sponsored,.trailer,.preview,.related,[hidden],[aria-hidden="true"],[data-ad],[data-ad-slot]'
      function scan() {
        for (const v of document.querySelectorAll('video')) {
          if (v.closest(excluded) || v.srcObject || v.mediaKeys || (v.loop && v.muted)) continue
          const box = v.getBoundingClientRect()
          if (box.width < 100 || box.height < 50 || getComputedStyle(v).visibility === 'hidden') continue
          const list = [v.currentSrc, v.src, ...Array.from(v.querySelectorAll('source[src]'), el => el.src)]
          for (const src of list) {
            if (!src || src.length > 8192 || sent.has(src) || sent.size >= 8) continue
            let u
            try { u = new URL(src, document.baseURI) } catch { continue }
            if (u.protocol !== 'https:' || u.username || u.password || u.href === location.href) continue
            if (!/\.(?:mp4|mov|m4v|m3u8)$/i.test(u.pathname) && src !== v.currentSrc) continue
            sent.add(src)
            window.webkit.messageHandlers.videoCandidate.postMessage(u.href)
          }
        }
      }
      let pending = false
      function schedule() {
        if (pending) return
        pending = true
        setTimeout(() => { pending = false; scan() }, 100)
      }
      new MutationObserver(schedule).observe(document, {
        subtree:true, childList:true, attributes:true, attributeFilter:['src','hidden','style','class']
      })
      for (const event of ['loadstart','loadedmetadata','canplay']) document.addEventListener(event, schedule, true)
      scan()
    })()
    """#

    func resolve() async throws -> URL {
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

        let deadline = ContinuousClock.now.advanced(by:.seconds(8))
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let failure { throw failure }
            if let candidate { return candidate }
            try await Task.sleep(for:.milliseconds(120))
        }
        throw committed ? SourceError.unsupported : URLError(.timedOut)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard candidate == nil, message.name == "videoCandidate",
              let raw = message.body as? String, raw.utf8.count <= 8192,
              let url = webURL(raw), url != origin else { return }
        if !message.frameInfo.isMainFrame {
            guard let frame = message.frameInfo.request.url, Self.permits(frame,mainFrame:false) else { return }
            let host = message.frameInfo.securityOrigin.host
            if host != origin.host && !Self.playerFrame(frame) { return }
        }
        candidate = url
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
        return !["doubleclick.net","googlesyndication.com","googleadservices.com"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let frame = action.targetFrame, !action.shouldPerformDownload,
              !frame.isMainFrame || !committed,
              action.request.httpMethod == "GET", action.navigationType == .other,
              Self.permits(action.request.url, mainFrame:frame.isMainFrame) else { return .cancel }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let http = response.response as? HTTPURLResponse
        let disposition = http?.value(forHTTPHeaderField:"Content-Disposition")?.lowercased() ?? ""
        guard Self.permits(response.response.url,mainFrame:response.isForMainFrame),
              response.canShowMIMEType, !disposition.hasPrefix("attachment") else {
            if response.isForMainFrame { failure = SourceError.unavailable }
            return .cancel
        }
        if let status = http?.statusCode, status >= 400 {
            if response.isForMainFrame { failure = SourceError.http(status) }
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
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        completionHandler(nil)
    }

    #if DEBUG && targetEnvironment(simulator)
    static var testing: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--riva-native-fixture") || args.contains("--riva-smoke")
    }

    static func fixture(for url: URL) -> String {
        let empty = url.lastPathComponent == "empty"
        return """
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <div class="ads">Unrelated promotion</div>
        <script>
          const add = (where, name) => {
            const v = document.createElement('video')
            v.preload = 'none'
            v.src = 'https://media.example.org/' + name
            where.appendChild(v)
          }
          add(document.querySelector('.ads'), 'advert.mp4')
          if (!\(empty)) setTimeout(() => add(document.body, 'fixture.mp4'), 180)
        </script>
        """
    }
    #endif
}
