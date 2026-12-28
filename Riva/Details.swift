import SwiftUI
import AVKit
import WebKit

private struct Playback: Identifiable {
    enum Target {
        case native(URL)
        case embedded(page:URL, frame:URL)
    }
    let id = UUID()
    let target: Target
    let episode: Episode?
    let chosen: String?
}

private struct PlayRequest {
    let episode: Episode?
    let link: String?
}

struct Details: View {
    private enum Retry { case load, play(Episode?, String?) }

    @EnvironmentObject var store: Library
    @State var film: Film
    @State private var season = 1
    @State private var loading = true
    @State private var request: Task<Void,Never>?
    private var resolving: Bool { request != nil }
    @State private var issue: (error: Error, retry: Retry)?
    @State private var playing: Playback?
    @State private var document: VideoPage?
    @State private var offered: Playback?
    @State private var pending: PlayRequest?
    var l: Language { store.language }
    var marker: Marker? { store.marker(for:film) }
    var seasons: [Int] { Set(film.episodes.map(\.season)).sorted() }
    var resume: Episode? {
        guard let last = marker?.part else { return film.episodes.first }
        if let m = marker, m.progress >= 0.96, let next = film.next(after:last) { return next }
        return film.episodes.first { $0.id == last.id } ?? film.episodes.first
    }
    var actionTitle: String {
        let verb = (marker?.progress ?? 0) > 0 && (marker?.progress ?? 0) < 0.96
            ? l("Riprendi","Resume") : l("Riproduci","Play")
        let action = store.preference(for:film) == .embedded && document?.frame != nil && resume == nil
            ? l("Apri lettore","Open player") : verb
        return action + (resume.map { "  ·  " + $0.id } ?? "")
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Artwork(film:film).frame(height:350)
                    .overlay(LinearGradient(colors:[.black.opacity(0.35),.clear,.ink],startPoint:.top,endPoint:.bottom))
                    .overlay(alignment:.bottomLeading) {
                        VStack(alignment:.leading,spacing:8) {
                            Text(film.source.uppercased()).font(.caption.bold()).tracking(1.7).foregroundStyle(Color.lagoon)
                            Text(film.title).font(.system(size:39,weight:.bold,design:.serif)).lineLimit(3).minimumScaleFactor(0.6)
                        }.padding(.horizontal,21)
                    }
                VStack(alignment:.leading,spacing:18) {
                    if loading { ProgressView().frame(maxWidth:.infinity) }
                    else {
                        if let issue {
                            VStack(alignment:.leading,spacing:5) {
                                switch issue.retry {
                                case .load: Text(l("Apertura scheda","Opening title"))
                                case .play: Text(l("Ricerca del video","Finding video"))
                                }
                                Text(l.playbackError(issue.error)).font(.subheadline).foregroundStyle(.orange)
                            }.font(.subheadline.weight(.semibold))
                        }
                        if let offered, issue != nil {
                            Button {
                                playing = offered
                            } label: {
                                Label(l("Apri lettore","Open player"), systemImage:"play.rectangle.fill")
                                    .font(.headline).frame(maxWidth:.infinity,minHeight:31)
                            }
                            .buttonStyle(.glassProminent).tint(.lagoon).foregroundStyle(.black)
                            .controlSize(.large)
                            Text(l("Il lettore esterno può contenere pubblicità.",
                                   "The embedded player may show ads."))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing:12) {
                            if let issue {
                                Button(l("Riprova","Retry")) {
                                    switch issue.retry {
                                    case .load: Task { await load() }
                                    case let .play(part, chosen): start(part, chosen, retry:true)
                                    }
                                }.buttonStyle(.glass)
                                Spacer()
                            } else if resolving {
                                Button { cancelPlayback() } label: {
                                    HStack {
                                        ProgressView()
                                        Text(l("Annulla","Cancel")).font(.headline)
                                    }.frame(maxWidth:.infinity,minHeight:31)
                                }.buttonStyle(.glass).controlSize(.large)
                            } else {
                                Button { start(resume) } label: {
                                    HStack {
                                        Image(systemName:"play.fill")
                                        Text(actionTitle).font(.headline)
                                    }.frame(maxWidth:.infinity,minHeight:31)
                                }.buttonStyle(.glassProminent).tint(.lagoon).foregroundStyle(.black)
                                    .controlSize(.large)
                            }
                            Bookmark(film:film)
                        }
                    }
                    if !film.summary.isEmpty { Text(film.summary).foregroundStyle(.secondary) }
                    if film.links.count > 1 { alternatives(nil) }
                    if !seasons.isEmpty { episodeList }
                }.padding(.horizontal,20)
            }.padding(.bottom,44)
        }
        .ignoresSafeArea(edges:.top).background(Color.ink.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { if loading { await load() } }
        .onDisappear { cancelPlayback() }
        .fullScreenCover(item:$playing, onDismiss:continuePlayback) { play in
            PlayerContainer(film:film,play:play) { next in
                pending = next
                playing = nil
            }
        }
    }

    private func continuePlayback() {
        guard let next = pending else { return }
        pending = nil
        if let episode = next.episode { season = episode.season }
        start(next.episode,next.link)
    }

    private var episodeList: some View {
        VStack(spacing:10) {
            HStack {
                Text(l("Episodi","Episodes")).font(.title2.bold())
                Spacer()
                Menu {
                    ForEach(seasons,id:\.self) { s in
                        Button(l("Stagione ","Season ") + String(s)) { season = s }
                    }
                } label: { Label(l("Stagione ","Season ") + String(season),systemImage:"chevron.down") }
                    .buttonStyle(.glass)
            }
            ForEach(film.episodes.filter { $0.season == season }) { e in
                HStack {
                    Button { start(e) } label: {
                        HStack(spacing:14) {
                            Image(systemName:"play.circle.fill").font(.title2).foregroundStyle(Color.lagoon)
                            VStack(alignment:.leading,spacing:4) {
                                Text(e.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                                Text(e.title.isEmpty ? l("Episodio ","Episode ") + String(e.number) : e.title)
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                if let mark = marker, mark.part?.id == e.id { ProgressView(value:mark.progress) }
                            }
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if e.links.count > 1 { alternatives(e) }
                }.disabled(resolving).padding(.vertical,9)
                Divider()
            }
        }
    }
    private func alternatives(_ part:Episode?) -> some View {
        let links = part?.links ?? film.links
        return Menu {
            ForEach(links.indices,id:\.self) { i in
                Button("\(i+1) · " + (URL(string:links[i])?.host ?? "Video")) { start(part,links[i]) }
            }
        } label: { Label(l("Sorgenti","Sources"),systemImage:"rectangle.stack") }.buttonStyle(.glass)
    }
    private func refreshTitle() async -> Bool {
        do {
            let result = try await store.reader.expand(film)
            try Task.checkCancellation()
            store.observe(film,destination:result.document?.url)
            film = result.film
            document = result.document
            season = resume?.season ?? seasons.first ?? 1
            return true
        } catch {
            if !Task.isCancelled { issue = (error, .load) }
            return false
        }
    }
    private func load() async {
        loading = true
        issue = nil
        _ = await refreshTitle()
        // A cancelled appearance must reload the title before Play is enabled.
        if !Task.isCancelled { loading = false }
    }
    private func cancelPlayback() {
        request?.cancel()
        request = nil
    }
    private func start(_ part:Episode?,_ chosen:String? = nil, retry:Bool = false) {
        guard !loading, !resolving else { return }
        issue = nil
        offered = nil
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            // Embedded player URLs can change between attempts. Refresh only
            // the same title, never switch a selected episode or alternative.
            if retry, part == nil, chosen == nil, document != nil,
               film.links.isEmpty, film.episodes.isEmpty {
                guard await refreshTitle(), film.episodes.isEmpty else { return }
            }
            let preference = store.preference(for:film)
            var player: Playback?
            do {
                let paths = chosen.map { [$0] } ?? part?.links ?? film.links
                let title = part == nil && chosen == nil ? (document ?? VideoPage(film.url)) : nil
                let url = try await store.reader.playURL(paths,titlePage:title,preference:preference) { page in
                    guard let frame = page.frame else { return }
                    player = Playback(target:.embedded(page:page.url,frame:frame),episode:part,chosen:chosen)
                }
                try Task.checkCancellation()
                let source = chosen ?? paths.first(where:{ $0 == url.absoluteString })
                playing = Playback(target:.native(url),episode:part,chosen:source)
            } catch {
                guard !Task.isCancelled else { return }
                if let player, SourceError.capture(error).offersPlayer {
                    if preference == .embedded { playing = player; return }
                    if preference == .automatic { offered = player }
                }
                issue = (error, .play(part, chosen))
            }
        }
    }
}

private struct PlayerContainer: View {
    @EnvironmentObject private var store: Library
    @Environment(\.scenePhase) private var phase
    @AppStorage("autoNextEpisode") private var autoNext = true
    let film: Film
    let play: Playback
    let finish: (PlayRequest?) -> Void
    @State private var ended = false
    @State private var seconds = 5
    @State private var closing = false
    var l: Language { store.language }

    var body: some View {
        Group {
            switch play.target {
            case .native(let url):
                PlayerScreen(film:film,play:play,url:url,finish:leave,onEnded:completed)
            case let .embedded(page,frame):
                EmbeddedScreen(page:page,frame:frame,film:film,play:play,store:store,finish:leave,onEnded:completed)
            }
        }
        .overlay(alignment:.bottom) {
            if ended, let next = film.next(after:play.episode) {
                HStack(spacing:16) {
                    Button { advance(next) } label: {
                        Label(l("Prossimo","Next") + " " + next.id + (autoNext ? " · \(seconds)" : ""),
                              systemImage:"forward.end.fill")
                    }.buttonStyle(.glassProminent).tint(.lagoon).foregroundStyle(Color.black)
                    Button(l("Annulla","Cancel")) { ended = false }.buttonStyle(.glass)
                }
                .padding(16).background(.black.opacity(0.85),in:.rect(cornerRadius:20)).padding(.bottom,24)
                .task(id:phase) {
                    guard autoNext, phase == .active else { return }
                    while seconds > 0 {
                        do { try await Task.sleep(for:.seconds(1)) } catch { return }
                        guard !Task.isCancelled, ended, !closing, phase == .active else { return }
                        seconds -= 1
                    }
                    advance(next)
                }
            }
        }
    }

    private func completed() {
        guard !closing, !ended, film.next(after:play.episode) != nil else { return }
        seconds = 5
        ended = true
    }
    private func advance(_ next:Episode) {
        leave(PlayRequest(episode:next,link:nil))
    }
    private func leave(_ request:PlayRequest?) {
        guard !closing else { return }
        closing = true
        finish(request)
    }
}

private struct ServerMenu: View {
    @EnvironmentObject private var store: Library
    let film: Film
    let play: Playback
    let select: (PlayRequest?) -> Void

    var body: some View {
        let options = play.episode?.links ?? film.links
        if options.count > 1 {
            Menu {
                ForEach(options.indices,id:\.self) { i in
                    let link = options[i]
                    Button {
                        select(PlayRequest(episode:play.episode,link:link))
                    } label: {
                        let name = "\(i+1) · " + (URL(string:link)?.host ?? "Video")
                        if link == play.chosen { Label(name,systemImage:"checkmark") }
                        else { Text(name) }
                    }
                }
            } label: {
                Image(systemName:"rectangle.stack").frame(width:32,height:32)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle)
            .accessibilityLabel(store.language("Cambia server","Change server"))
        }
    }
}

private struct EmbeddedScreen: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var session: EmbeddedSession
    @State private var closing = false
    let film: Film
    let play: Playback
    let language: Language
    let finish: (PlayRequest?) -> Void

    init(page:URL, frame:URL, film:Film, play:Playback, store:Library,
         finish:@escaping (PlayRequest?) -> Void, onEnded:@escaping () -> Void) {
        self.film = film
        self.play = play
        self.language = store.language
        self.finish = finish
        let mark = store.marker(for:film)
        let resumeAt = mark?.part?.id == play.episode?.id && (mark?.progress ?? 0) < 0.96 ? mark?.time ?? 0 : 0
        _session = StateObject(wrappedValue:EmbeddedSession(page:page,frame:frame,configuration:WKWebViewConfiguration(),
            resumeAt:resumeAt, onProgress:{ time,duration in
                store.record(film,part:play.episode,time:time,duration:duration)
            },onEnded:onEnded))
    }

    private func leave(_ next:PlayRequest?) {
        guard !closing else { return }
        closing = true
        // Closing must still work when the provider stops responding.
        let snapshot = Task { if session.ready { await session.flushProgress() } }
        let deadline = Task {
            try? await Task.sleep(for:.milliseconds(650))
            guard !Task.isCancelled, closing else { return }
            snapshot.cancel()
            session.stop()
            finish(next)
        }
        Task {
            await snapshot.value
            guard !snapshot.isCancelled else { return }
            deadline.cancel()
            session.stop()
            finish(next)
        }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                Text(film.title).font(.headline).lineLimit(1)
                Spacer()
                ServerMenu(film:film,play:play,select:leave)
                Button {
                    leave(nil)
                } label: {
                    Image(systemName:"xmark").frame(width:32,height:32)
                }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .accessibilityLabel(language("Chiudi","Close"))
            }.padding(.horizontal,18).padding(.vertical,8)
            GeometryReader { bounds in
                ZStack {
                    PlayerFrame(view:session.webView)
                        .frame(width:min(bounds.size.width,bounds.size.height * 16/9),
                               height:min(bounds.size.height,bounds.size.width * 9/16))
                        .allowsHitTesting(session.ready)
                        .accessibilityHidden(!session.ready)
                    // Keep the player mounted for layout, but never reveal the title page.
                    if !session.ready { Color.black }
                    if let problem = session.problem {
                        ContentUnavailableView(language("Lettore non disponibile","Player unavailable"),
                                               systemImage:"play.slash",
                                               description:Text(language.playbackError(problem)))
                    } else if !session.ready {
                        ProgressView(language("Apertura del lettore…","Opening player…"))
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await session.start() }
        .onDisappear { session.stop() }
        .onChange(of:phase) {
            if phase == .background {
                session.webView.pauseAllMediaPlayback()
                Task { await session.flushProgress() }
            }
        }
    }
}

private struct PlayerFrame: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView {
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
private final class NativeSession: ObservableObject {
    let player: AVPlayer
    init(url:URL) { player = AVPlayer(url:url) }
}

private struct PlayerScreen: View {
    @EnvironmentObject var store: Library
    @Environment(\.scenePhase) var phase
    let film: Film
    let play: Playback
    let finish: (PlayRequest?) -> Void
    let onEnded: () -> Void
    @State private var finished = false
    @StateObject private var session: NativeSession
    private var player: AVPlayer { session.player }
    @State private var failure: SourceError?
    #if DEBUG && targetEnvironment(simulator)
    @State private var advancing = false
    #endif
    init(film:Film, play:Playback, url:URL, finish:@escaping (PlayRequest?) -> Void, onEnded:@escaping () -> Void) {
        self.film = film
        self.play = play
        self.finish = finish
        self.onEnded = onEnded
        var url = url
        #if DEBUG && targetEnvironment(simulator)
        if WebVideoProbe.testing, url.absoluteString == "https://media.example.org/fixture.mp4" {
            url = URL.documentsDirectory.appendingPathComponent("riva-test-playback.mp4")
        }
        #endif
        _session = StateObject(wrappedValue:NativeSession(url:url))
    }
    var body: some View {
        ZStack(alignment:.topTrailing) {
            Color.black.ignoresSafeArea()
            VideoPlayer(player:player).ignoresSafeArea()
            if let failure {
                ContentUnavailableView(store.language("Video non disponibile","Video unavailable"),
                                       systemImage:"exclamationmark.triangle",
                                       description:Text(store.language.playbackError(failure)))
            }
            HStack(spacing:12) {
                ServerMenu(film:film,play:play,select:leave)
                Button { leave(nil) } label: {
                    Image(systemName:"xmark").frame(width:28,height:30)
                }.buttonBorderShape(.circle).buttonStyle(.glass)
                    .accessibilityLabel(store.language("Chiudi","Close"))
                    #if DEBUG && targetEnvironment(simulator)
                    .accessibilityIdentifier(advancing ? "native.playing" : "native.close")
                    #endif
            }.padding(18)
        }
        .task {
            try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback)
            if let m = store.marker(for:film), m.part?.id == play.episode?.id,
               m.time.isFinite, m.time > 0, m.progress < 0.96 {
                let position = CMTime(seconds:m.time,preferredTimescale:600)
                await player.seek(to:position,toleranceBefore:.zero,toleranceAfter:.zero)
            }
            guard !Task.isCancelled else { return }
            player.play()
            var ticks = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { break }
                if player.currentItem?.status == .failed || player.status == .failed {
                    failure = Self.diagnose(player)
                    break
                }
                #if DEBUG && targetEnvironment(simulator)
                if WebVideoProbe.testing && player.currentItem?.status == .readyToPlay && player.currentTime().seconds > 0.3 {
                    advancing = true
                }
                #endif
                ticks += 1
                if ticks % 10 == 0 { record() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:AVPlayerItem.didPlayToEndTimeNotification,
                                                         object:player.currentItem)) { _ in
            record()
            onEnded()
        }
        .onDisappear { player.pause(); record() }
        .onChange(of:phase) { if phase == .background { record() } }
    }
    private func leave(_ next:PlayRequest?) {
        player.pause()
        record()
        finished = true
        finish(next)
    }
    private static func diagnose(_ player: AVPlayer) -> SourceError {
        if let code = player.currentItem?.errorLog()?.events.last?.errorStatusCode,
           (400...599).contains(code) { return .http(code) }
        var error = player.currentItem?.error ?? player.error
        for _ in 0..<4 {
            guard let current = error else { break }
            if let network = current as? URLError { return .capture(network) }
            if let av = current as? AVError {
                switch av.code {
                case .contentIsProtected, .contentIsNotAuthorized: return .protectedMedia
                case .fileFormatNotRecognized, .fileFailedToParse, .decoderNotFound: return .format
                default: break
                }
            }
            error = (current as NSError).userInfo[NSUnderlyingErrorKey] as? Error
        }
        return .unplayable
    }
    private func record() {
        let seconds = player.currentTime().seconds
        guard seconds.isFinite,seconds > 0,let length = player.currentItem?.duration.seconds,
              length.isFinite,length > 0 else { return }
        guard !finished else { return }
        store.record(film,part:play.episode,time:seconds,duration:length)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Run inside the actual application process, with only synthetic catalog input.
@MainActor
func storeCheck(store:Library) async {
    let report = URL.documentsDirectory.appendingPathComponent("smoke.txt")
    func write(_ value:String) { try? value.write(to:report,atomically:true,encoding:.utf8) }
    write("START")
    do {
        let site = URL(string:"https://media.example.org/")!
        let page = try await store.reader.parse("""
        <form><input type="search" name="q"></form>
        <article><a href="/series/blue"><img alt="Blue" src="/blue.png"></a></article>
        <script>throw new Error('Remote scripts must stay inert')</script>
        """,target:site,detail:false)
        guard page.items.first?.title == "Blue", page.items.first?.series == true,
              page.search.contains("RIVAQUERY") else { write("FAIL index");return }
        let episode = try await store.reader.parse("1x01 - https://media.example.org/film.mp4",target:site,detail:true)
        guard episode.episodes.first?.id == "S1E1" else { write("FAIL episode");return }
        guard let example = page.items.first,
              !store.films.contains(where:{ $0.id.hasPrefix("demo:") }),
              !store.shelf.saved.contains(where:{ $0.id.hasPrefix("demo:") }),
              !store.shelf.history.keys.contains(where:{ $0.hasPrefix("demo:") }),
              !store.shelf.channels.isEmpty || store.films.isEmpty else {
            write("FAIL initial catalog"); return
        }
        let old = Film(title:"Fixture",url:"demo:0")
        let marker = Marker(film:example,time:4,duration:12)
        let legacy = Shelf(channels:[Channel(id:site.absoluteString,items:[old,example])],
                           saved:[example,old],history:[example.id:marker,old.id:Marker(film:old,time:1,duration:12)])
        let decoded = try Shelf.decode(JSONEncoder().encode(legacy))
        guard decoded.channels.first?.items == [example], decoded.saved == [example],
              decoded.history.count == 1, decoded.history[example.id]?.time == 4 else {
            write("FAIL migration"); return
        }
        let sourceID = "https://source.example.org/catalog"
        let alias = Film(title:"Blue",url:"https://source.example.org/movies/21-blue.html")
        let richer = Film(title:"Blue",url:"https://source.example.org/shows/21-blue.html",image:"poster",series:true)
        let other = Film(title:"Blue",url:"https://source.example.org/shows/22-blue.html")
        let sample = Library(testShelf:Shelf(channels:[Channel(id:sourceID,items:[alias,richer,other])]))
        guard sample.films.count == 3, sample.preference(for:sample.films[0]) == .automatic,
              sample.shelf.channels.first?.possibleDuplicates == [alias,richer] else {
            write("FAIL unconfirmed duplicates"); return
        }
        sample.toggle(sample.films[0])
        sample.record(sample.films[0],part:nil,time:13,duration:50)
        sample.observe(alias,destination:URL(string:richer.url))
        sample.observe(other,destination:URL(string:richer.url))
        sample.setPreference(.embedded,for:sourceID)
        let savedShelf = try Shelf.decode(JSONEncoder().encode(sample.shelf))
        let reopened = Library(testShelf:savedShelf)
        guard reopened.films.count == 2, reopened.films.first?.id == richer.id,
              reopened.recent.first?.film.id == richer.id, reopened.marker(for:richer)?.time == 13,
              reopened.isSaved(richer), reopened.preference(for:reopened.shelf.saved[0]) == .embedded else {
            write("FAIL canonical title and preference"); return
        }
        reopened.toggle(richer)
        reopened.record(richer,part:nil,time:50,duration:50)
        guard reopened.shelf.saved.isEmpty, reopened.recent.isEmpty, reopened.shelf.history.count == 1 else {
            write("FAIL shared bookmark and progress"); return
        }
        let first = Episode(season:1,number:4,title:"",links:["A","B"])
        let second = Episode(season:2,number:1,title:"",links:["C"])
        let series = Film(title:"Blue",url:richer.url,episodes:[second,first])
        guard series.next(after:first) == second, series.next(after:second) == nil,
              series.next(after:nil) == nil else { write("FAIL next episode"); return }
        var outcome = SearchOutcome()
        outcome.add(nil)
        outcome.add([])
        outcome.add([other])
        guard outcome.attempted == 3, outcome.failed == 1, outcome.items == [other] else {
            write("FAIL partial search"); return
        }
        let direct = site.appendingPathComponent("film.mp4")
        let pageURL = site.appendingPathComponent("watch")
        guard WebVideoProbe.page(direct.absoluteString) == nil,
              WebVideoProbe.page("https://media.example.org/tv.m3u") == nil,
              !WebVideoProbe.permits(URL(string:"file:///example"),mainFrame:true),
              !WebVideoProbe.permits(URL(string:"about:blank"),mainFrame:true),
              !WebVideoProbe.permits(URL(string:"http://media.example.org/"),mainFrame:true),
              WebVideoProbe.permits(site,mainFrame:true) else {
            write("FAIL web destinations"); return
        }
        // A refresh failure keeps the last good catalog. Only a fixed code is persisted.
        var cache = decoded.channels[0]
        let previous = Date(timeIntervalSinceReferenceDate:100)
        cache.date = previous
        let sensitive = URLError(.serverCertificateUntrusted,userInfo:[NSLocalizedDescriptionKey:"private detail"])
        cache.recordFailure(sensitive)
        let encoded = try JSONEncoder().encode(cache)
        let restored = try JSONDecoder().decode(Channel.self,from:encoded)
        guard restored.failed, restored.date == previous, restored.items == [example],
              restored.lastAttempt != nil, restored.lastIssue == .network(sensitive.errorCode),
              !String(decoding:encoded,as:UTF8.self).contains("private detail"),
              Language.it.playbackError(restored.lastIssue!).contains("certificato") else {
            write("FAIL source diagnostics"); return
        }
        let blocked: [[UInt8]] = [[172,16,0,1],[172,31,255,255],[127,0,0,1],[0,0,0,0],[169,254,1,1],
                                  [192,168,0,1],[10,0,0,1],[100,64,0,1],[224,0,0,1],
                                  Array(repeating:0,count:15) + [1],
                                  Array(repeating:0,count:10) + [255,255,127,0,0,1],
                                  [0xfc] + Array(repeating:0,count:15)]
        guard !blocked.contains(where:Destination.isPublic),
              Destination.isPublic([172,32,0,1]),
              Destination.isPublic([0x26,0x06] + Array(repeating:0,count:14)) else {
            write("FAIL destination checks"); return
        }
        do {
            _ = try await store.reader.parse("<form id='challenge-form'></form>",target:site,detail:true)
            write("FAIL verification"); return
        } catch SourceError.verification {}
        let missing = site.appendingPathComponent("missing").absoluteString
        let recovered = try await Reader.select([missing],titlePage:VideoPage(pageURL.absoluteString)) { _ in
            throw SourceError.http(404)
        } probe: { address in
            guard address.url == pageURL else { throw SourceError.invalid }
            return direct
        }
        guard recovered == direct else { write("FAIL title fallback"); return }
        do {
            _ = try await Reader.select([missing],titlePage:VideoPage(pageURL.absoluteString)) { _ in
                throw SourceError.http(403)
            } probe: { _ in direct }
            write("FAIL access denial"); return
        } catch SourceError.http(403) {}
        do {
            _ = try await Reader.select([missing],titlePage:VideoPage(pageURL.absoluteString)) { _ in
                IndexPage(documentURL:site)
            } probe: { address in
                throw address.url == site ? SourceError.webOnly : SourceError.unsupported
            }
            write("FAIL diagnostic precedence"); return
        } catch SourceError.webOnly {}
        let framed = try await store.reader.parse("""
        \u{FEFF} <section class="player-embed"><div class="ratio">
          <iframe allowfullscreen title="Video player for Blue" src="https://cdn.example.net/abc/1?mode=inline"></iframe>
        </div></section>
        """,target:site,detail:true)
        guard framed.streams.isEmpty, framed.items.isEmpty,
              let original = framed.documentURL, let frame = framed.embeddedPage,
              let bound = VideoPage(original.absoluteString, embedded:frame),
              bound.frame?.absoluteString == "https://cdn.example.net/abc/1?mode=inline" else {
            write("FAIL embedded page"); return
        }
        let nestedMedia = try await Reader.select([],titlePage:bound) { _ in
            throw SourceError.invalid
        } probe: { request in
            guard request.url == site, request.frame == bound.frame else { throw SourceError.invalid }
            return direct
        }
        guard nestedMedia == direct else { write("FAIL embedded resolution"); return }
        do {
            _ = try await Reader.select([],titlePage:bound) { _ in
                throw SourceError.invalid
            } probe: { _ in throw SourceError.embeddedHTTP(403) }
            write("FAIL player denial"); return
        } catch SourceError.embeddedHTTP(403) {}
        try await WebVideoProbe.checkFixtures()
        let dynamic = try await store.reader.expand(Film(title:"Fixture",url:pageURL.absoluteString))
        guard dynamic.film.links.isEmpty, dynamic.film.episodes.isEmpty,
              dynamic.document?.url == pageURL else { write("FAIL inert import"); return }
        let media = try await store.reader.playURL(dynamic.film.links,titlePage:dynamic.document)
        guard media.absoluteString == "https://media.example.org/fixture.mp4" else {
            write("FAIL dynamic playback URL"); return
        }
        let resolved = try await store.reader.playURL([direct.absoluteString])
        guard resolved == direct else { write("FAIL direct URL"); return }
        let nested = try await store.reader.parse("""
        <a href="#" data-season="2" data-episode="6" data-url="film.mp4">Episode</a>
        <iframe data-src="/embed/1"></iframe>
        """,target:site,detail:true)
        guard nested.episodes.first?.links == [direct.absoluteString],
              nested.episodes.first?.id == "S2E6", nested.streams.count == 1 else {
            write("FAIL deferred links"); return
        }
        let alternatives = try await store.reader.parse("""
        {"sources":[{"file":"/missing"},{"src":"film.mp4"}]}
        """,target:site,detail:true)
        var visits = 0
        let fallback = try await Reader.resolve(nested.streams) { path in
            visits += 1
            if path.hasSuffix("/missing") { throw SourceError.http(404) }
            return IndexPage(streams:[path] + alternatives.streams)
        }
        guard fallback == direct, visits == 2 else { write("FAIL alternatives"); return }
        let manifest = try await store.reader.parse("#EXTM3U\n#EXT-X-TARGETDURATION:5\n",target:site,detail:true)
        let hls = try await Reader.resolve([site.absoluteString]) { _ in manifest }
        guard hls == site else { write("FAIL HLS"); return }
        do {
            _ = try await Reader.resolve([site.absoluteString]) { path in
                IndexPage(items:[Film(title:"Other",url:"other",links:[direct.absoluteString])],streams:[path])
            }
            write("FAIL unrelated title"); return
        } catch SourceError.unsupported {}
        guard Language.it.playbackError(URLError(.serverCertificateUntrusted)).contains("certificato"),
              Language.en.playbackError(SourceError.http(403)).contains("403") else {
            write("FAIL error messages"); return
        }
        let local = URL.documentsDirectory.appendingPathComponent("riva-test-playback.mp4")
        let av = AVPlayer(url:local)
        av.play()
        for _ in 0..<90 {
            try await Task.sleep(for:.milliseconds(200))
            if av.currentTime().seconds > 0.6 && av.currentItem?.status == .readyToPlay {
                av.pause()
                write("PASS catalog episodes persistence migration playback")
                return
            }
        }
        write("FAIL playback \(String(describing:av.currentItem?.error))")
    } catch { write("FAIL \(error)") }
}
#endif
