import Foundation
import Combine
import WebKit

/// One user-requested session, with the original relationship between the
/// title and its player. The player URL is never loaded as a top-level page.
@MainActor
final class EmbeddedSession: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let webView: WKWebView
    @Published private(set) var ready = false
    @Published private(set) var problem: SourceError?
    private let page: URL
    private let frame: URL
    private var active = false
    private var openedPage = false
    private var openedFrame = false
    private var frameResponse = false
    private var playerFrame: WKFrameInfo?
    private let onProgress: (Double, Double) -> Void
    private let onEnded: () -> Void
    private var completed = false
    private var isolated = false

    init(page: URL, frame: URL, configuration config: WKWebViewConfiguration,
         resumeAt: Double = 0, onProgress: @escaping (Double, Double) -> Void = { _,_ in },
         onEnded: @escaping () -> Void = {}) {
        self.page = page
        self.frame = frame
        self.onProgress = onProgress
        self.onEnded = onEnded
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false
        config.allowsAirPlayForMediaPlayback = false
        config.userContentController.addUserScript(WKUserScript(source:Self.restrictParent,
            injectionTime:.atDocumentStart, forMainFrameOnly:true, in:.defaultClient))
        let resume = resumeAt.isFinite && resumeAt > 0 ? resumeAt : 0
        config.userContentController.addUserScript(WKUserScript(source:Self.observePlayer(resume),
            injectionTime:.atDocumentEnd, forMainFrameOnly:false, in:.defaultClient))
        webView = WKWebView(frame:.zero,configuration:config)
        super.init()
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
    }

    // Add a restrictive policy to the parent only. Keep the provider's own
    // policy, referrer settings, origin and iframe attributes in effect.
    private static let restrictParent = #"""
    (() => {
      const head = document.head || document.documentElement.appendChild(document.createElement('head'))
      const policy = document.createElement('meta')
      policy.httpEquiv = 'Content-Security-Policy'
      policy.content = "default-src 'none'; script-src 'none'; style-src 'none'; frame-src https:; form-action 'none'; base-uri 'none'"
      head.prepend(policy)
    })()
    """#

    private static func observePlayer(_ resume: Double) -> String {
    #"""
    (() => {
      const send = s => window.webkit.messageHandlers.rivaPlayer.postMessage(s)
      if (window === window.top) { send('parent'); return }
      const excluded = 'a,form,nav,aside,footer,[hidden],[inert],[aria-hidden=true],.ads,.ad,.advert,.advertisement,.sponsored,.trailer,.preview,.related,[data-ad],[data-ad-slot],[data-ad-unit]'
      function visible(el) {
        return !el.closest(excluded) && el.checkVisibility({opacityProperty:true,visibilityProperty:true})
      }
      function isVideo(v) {
        const box = v.getBoundingClientRect()
        return !v.loop && visible(v) && box.width >= 100 && box.height >= 50
      }
      // Some players create the video only in response to a real tap.
      // Reveal the original control without dispatching a click for the user.
      function playButton(b) {
        if (!visible(b) || b.matches(':disabled,[aria-disabled=true],[form],[formaction]')) return false
        const label = (b.getAttribute('aria-label') || b.title || b.textContent).trim()
        if (!/^(?:play|riproduci|avvia)(?:\s+(?:video|film|episodio|riproduzione|movie|episode))?$/i.test(label)) return false
        const r = b.getBoundingClientRect()
        return r.width >= 16 && r.height >= 16 && b.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2))
      }
      let revealed = false
      const observer = new MutationObserver(check)
      function check() {
        if (document.querySelector('input[type=password],#challenge-form,form[action*="/challenge-platform/"]')) {
          observer.disconnect()
          send('verification')
        } else if (!revealed && (Array.from(document.querySelectorAll('video')).some(isVideo) ||
                   Array.from(document.querySelectorAll('button,[role=button]')).some(playButton))) {
          revealed = true
          send('player')
        }
      }
      observer.observe(document,{subtree:true,childList:true,attributes:true,
        attributeFilter:['class','style','hidden','disabled','aria-label','aria-hidden','aria-disabled','type']})
      for (const event of ['resize','load','transitionend','animationend','loadedmetadata']) addEventListener(event,check,true)
      check()

      // Only a single, actually playing video in the selected document owns
      // progress. No page state, URLs or player-specific APIs cross the bridge.
      let selected, last = 0, resume = \#(resume)
      const snapshot = () => {
        const v = selected
        if (!v || !v.isConnected || v.mediaKeys || !isVideo(v)) return null
        const t = v.currentTime, d = v.duration
        if (!Number.isFinite(t) || !Number.isFinite(d) || t <= 0 || t > d || d > 604800) return null
        return {time:t, duration:d, ended:v.ended}
      }
      window.rivaSnapshot = snapshot
      document.addEventListener('encrypted',e=>{
        if (e.target instanceof HTMLVideoElement && isVideo(e.target)) send('protectedMedia')
      },true)
      document.addEventListener('playing', e=>{
        const v = e.target
        if (!e.isTrusted || !(v instanceof HTMLVideoElement) || !isVideo(v) || v.paused) return
        if (v.mediaKeys) { send('protectedMedia'); return }
        if (Array.from(document.querySelectorAll('video')).filter(isVideo).length !== 1) return
        selected = v
        const target = resume
        resume = 0
        if (target > 0 && Number.isFinite(v.duration) && target < v.duration * 0.96 && v.currentTime < 2) {
          for (let i=0;i<v.seekable.length;i++) {
            if (v.seekable.start(i) <= target && target <= v.seekable.end(i)) { v.currentTime = target; break }
          }
        }
      },true)
      for (const event of ['timeupdate','pause','seeked','ended']) document.addEventListener(event,e=>{
        if (!e.isTrusted || e.target !== selected) return
        if (event === 'timeupdate' && performance.now()-last < 5000) return
        const state = snapshot()
        if (!state) return
        last = performance.now()
        send(state)
      },true)
    })()
    """#
    }

    // Keep the frame in place. Moving it to another document would reload it.
    // The native cover stays opaque until the frame fills the viewport.
    private static let isolate = #"""
    const matches = Array.from(document.querySelectorAll('iframe:not([srcdoc])')).filter(f=>{
      const src = (f.getAttribute('src') || '').trim()
      if (src && src !== 'about:blank') return f.src === expected
      for (const name of ['data-src','data-lazy-src','data-original']) {
        const lazy = f.getAttribute(name)?.trim()
        if (!lazy) continue
        try { return new URL(lazy,document.baseURI).href === expected } catch { return false }
      }
      return false
    })
    if (matches.length !== 1 || document.querySelector('#challenge-form,form[action*="/challenge-platform/"]')) return false
    const frame = matches[0]
    if (frame.closest('[hidden],[inert],[aria-hidden=true],.ad,.ads,.advert,.trailer,.preview,[data-ad]')) return false
    const viewport = document.createElement('meta')
    viewport.name = 'viewport'
    viewport.content = 'width=device-width, initial-scale=1'
    document.head.append(viewport)
    for (let node=frame; node; node=node.parentElement) {
      if (node !== document.documentElement) {
        for (const other of node.parentElement.children) {
          if (other !== node && other !== document.head) other.style.setProperty('display','none','important')
        }
      }
      node.style.cssText = 'all:initial!important;display:block!important;overflow:hidden!important;background:black!important'
    }
    frame.style.cssText += ';position:fixed!important;inset:0!important;width:100%!important;height:100%!important;z-index:2147483647!important'
    const w = innerWidth, h = innerHeight
    if (!w || !h || ![[.1,.1],[.9,.1],[.5,.5],[.1,.9],[.9,.9]]
        .every(([x,y])=>document.elementFromPoint(x*w,y*h)===frame)) return false
    if (frame.src !== expected) frame.src = expected
    return true
    """#

    func start() async {
        guard !active, !openedPage, page != frame,
              WebVideoProbe.page(page.absoluteString) != nil,
              WebVideoProbe.page(frame.absoluteString) != nil else { problem = .invalid; return }
        active = true
        do {
            try await Destination.check(page)
            try await Destination.check(frame)
            try Task.checkCancellation()
            guard active else { return }
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.configuration.userContentController.add(self,contentWorld:.defaultClient,name:"rivaPlayer")
            webView.load(URLRequest(url:page,timeoutInterval:15))
            let deadline = ContinuousClock.now.advanced(by:.seconds(18))
            while active && problem == nil {
                try Task.checkCancellation()
                if frameResponse && isolated && playerFrame != nil { ready = true; return }
                if ContinuousClock.now >= deadline { throw SourceError.embeddedNotReady }
                try await Task.sleep(for:.milliseconds(100))
            }
        } catch {
            if !Task.isCancelled { problem = .capture(error) }
        }
        stop()
    }

    func stop() {
        guard active else { return }
        active = false
        ready = false
        playerFrame = nil
        webView.stopLoading()
        webView.pauseAllMediaPlayback()
        webView.configuration.userContentController.removeScriptMessageHandler(forName:"rivaPlayer",contentWorld:.defaultClient)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    func flushProgress() async {
        guard ready, let playerFrame, !completed else { return }
        if let value = try? await webView.callAsyncJavaScript("return window.rivaSnapshot?.()",
                                                             arguments:[:],in:playerFrame,contentWorld:.defaultClient) {
            record(value)
        }
    }

    private func record(_ value: Any) {
        guard active, ready, !completed, problem == nil, let state = value as? [String:Any],
              let time = state["time"] as? Double, time.isFinite, time > 0,
              let duration = state["duration"] as? Double, duration.isFinite,
              duration >= time, duration <= 604800, let ended = state["ended"] as? Bool else { return }
        completed = ended && time >= duration * 0.96
        onProgress(time,duration)
        if completed { onEnded() }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard active, message.name == "rivaPlayer" else { return }
        let value = message.body as? String
        let info = message.frameInfo
        if info.isMainFrame {
            guard value == "parent", info.request.url == page else { return }
            Task { [weak self] in
                guard let self, active else { return }
                let result = try? await webView.callAsyncJavaScript(Self.isolate,arguments:["expected":frame.absoluteString],
                                                                  in:nil,contentWorld:.defaultClient)
                guard active else { return }
                if result as? Bool == true { isolated = true }
                else { problem = .embeddedNotReady }
            }
        } else if frameResponse, info.request.url == frame && info.securityOrigin.host == frame.host {
            switch value {
            case "verification": problem = .verification; stop()
            case "protectedMedia": problem = .protectedMedia; stop()
            case "player": playerFrame = info
            default: record(message.body)
            }
        }
    }

    // Exactly one top-level request and one direct child. Reject subsequent
    // navigations, forms, redirects to other URLs, pop-ups and downloads.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard active, let target = action.targetFrame, action.navigationType == .other,
              action.request.httpMethod == "GET", !action.shouldPerformDownload else { return .cancel }
        if target.isMainFrame {
            guard !openedPage, action.request.url == page else { return .cancel }
            openedPage = true
        } else {
            guard openedPage, !openedFrame, action.sourceFrame.isMainFrame, action.request.url == frame else { return .cancel }
            openedFrame = true
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let main = response.isForMainFrame
        guard active, let http = response.response as? HTTPURLResponse,
              http.url == (main ? page : frame) else { return .cancel }
        guard (200...299).contains(http.statusCode) else {
            problem = main ? .http(http.statusCode) : .embeddedHTTP(http.statusCode)
            return .cancel
        }
        guard response.canShowMIMEType, http.mimeType == "text/html",
              http.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().hasPrefix("attachment") != true else {
            problem = .embeddedNotReady
            return .cancel
        }
        if !main { frameResponse = true }
        return .allow
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }
    private func failed(_ error: Error) {
        guard active, problem == nil, !SourceError.capture(error).cancelled else { return }
        problem = .capture(error)
        stop()
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        problem = .unavailable
        stop()
    }
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        completionHandler(nil)
    }
}
