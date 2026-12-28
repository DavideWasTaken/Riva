import SwiftUI
import AVKit

struct Playback: Identifiable {
    let id = UUID()
    let url: URL
    let episode: Episode?
}

struct Details: View {
    private enum Retry { case load, play(Episode?, String?) }

    @EnvironmentObject var store: Library
    @State var film: Film
    @State private var season = 1
    @State private var loading = true
    @State private var resolving = false
    @State private var issue: (error: Error, retry: Retry)?
    @State private var playing: Playback?
    var l: Language { store.language }
    var marker: Marker? { store.shelf.history[film.id] }
    var seasons: [Int] { Set(film.episodes.map(\.season)).sorted() }
    var resume: Episode? {
        guard let last = marker?.part else { return film.episodes.first }
        return film.episodes.first { $0.id == last.id } ?? film.episodes.first
    }
    var actionTitle: String {
        let verb = (marker?.progress ?? 0) > 0 && (marker?.progress ?? 0) < 0.96
            ? l("Riprendi","Resume") : l("Riproduci","Play")
        return verb + (resume.map { "  ·  " + $0.id } ?? "")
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
                            Text(l.playbackError(issue.error)).font(.subheadline).foregroundStyle(.orange)
                        }
                        HStack(spacing:12) {
                            if let issue {
                                Button(l("Riprova","Retry")) {
                                    switch issue.retry {
                                    case .load: Task { await load() }
                                    case let .play(part, chosen): start(part, chosen)
                                    }
                                }.buttonStyle(.glass)
                                Spacer()
                            } else if !film.links.isEmpty || !film.episodes.isEmpty {
                                Button { start(resume) } label: {
                                    HStack {
                                        if resolving { ProgressView() } else { Image(systemName:"play.fill") }
                                        Text(actionTitle).font(.headline)
                                    }.frame(maxWidth:.infinity,minHeight:31)
                                }.buttonStyle(.glassProminent).tint(.lagoon).foregroundStyle(.black)
                                    .controlSize(.large).disabled(resolving)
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
        .task { await load() }
        .fullScreenCover(item:$playing) { play in
            PlayerScreen(film:film,play:play)
        }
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
    private func load() async {
        loading = true
        issue = nil
        defer { loading = false }
        do {
            film = try await store.reader.expand(film)
            season = resume?.season ?? seasons.first ?? 1
        } catch {
            if !Task.isCancelled { issue = (error, .load) }
        }
    }
    private func start(_ part:Episode?,_ chosen:String? = nil) {
        guard !loading, !resolving else { return }
        resolving = true
        issue = nil
        Task {
            defer { resolving = false }
            let paths = chosen.map { [$0] } ?? part?.links ?? film.links
            do {
                let url = try await store.reader.playURL(paths)
                playing = Playback(url:url,episode:part)
            } catch {
                if !Task.isCancelled { issue = (error, .play(part, chosen)) }
            }
        }
    }
}

struct PlayerScreen: View {
    @EnvironmentObject var store: Library
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    let film: Film
    let play: Playback
    @State private var player: AVPlayer
    @State private var failed = false
    init(film: Film, play: Playback) {
        self.film = film
        self.play = play
        _player = State(initialValue:AVPlayer(url:play.url))
    }
    var body: some View {
        ZStack(alignment:.topTrailing) {
            Color.black.ignoresSafeArea()
            VideoPlayer(player:player).ignoresSafeArea()
            if failed {
                ContentUnavailableView(store.language("Video non disponibile","Video unavailable"),
                                       systemImage:"exclamationmark.triangle",
                                       description:Text(store.language("Prova un’altra sorgente.","Try another source.")))
            }
            Button { dismiss() } label: {
                Image(systemName:"xmark").frame(width:28,height:30)
            }.buttonBorderShape(.circle).buttonStyle(.glass).padding(18)
                .accessibilityLabel(store.language("Chiudi","Close"))
        }
        .task {
            try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback)
            if let m = store.shelf.history[film.id], m.part?.id == play.episode?.id, m.progress < 0.96 {
                await player.seek(to:CMTime(seconds:m.time,preferredTimescale:600))
            }
            guard !Task.isCancelled else { return }
            player.play()
            var ticks = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { break }
                if player.currentItem?.status == .failed || player.status == .failed {
                    failed = true
                    break
                }
                ticks += 1
                if ticks % 10 == 0 { record() }
            }
        }
        .onDisappear { player.pause(); record() }
        .onChange(of:phase) { if phase == .background { record() } }
    }
    private func record() {
        let seconds = player.currentTime().seconds
        guard seconds.isFinite,seconds > 0,let length = player.currentItem?.duration.seconds,
              length.isFinite,length > 0 else { return }
        store.shelf.history[film.id] = Marker(film:film,part:play.episode,time:seconds,duration:length)
        store.save()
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
        let direct = site.appendingPathComponent("film.mp4")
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
