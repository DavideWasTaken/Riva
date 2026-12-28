import SwiftUI

@main
struct RivaApp: App {
    @StateObject private var library = Library()
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(library)
                .environment(\.locale, Locale(identifier:library.language.italian ? "it" : "en"))
                .preferredColorScheme(.dark)
        }
    }
}

extension Color {
    static let lagoon = Color(red:0.54,green:0.94,blue:0.85)
    static let ink = Color(red:0.027,green:0.04,blue:0.066)
}

struct Root: View {
    @EnvironmentObject var library: Library
    @State private var adding = false
    @State private var selected = 0
    var l: Language { library.language }
    var body: some View {
        TabView(selection:$selected) {
            Tab("Home",systemImage:"house.fill",value:0) {
                NavigationStack {
                    Home(adding:$adding)
                        .navigationDestination(for:Film.self) { Details(film:$0) }
                }
            }
            Tab(l("Salvati","Saved"),systemImage:"bookmark.fill",value:1) {
                NavigationStack {
                    CollectionGrid(items:library.uniqueFilms(library.shelf.saved), empty:l("Salva un titolo con il segnalibro.","Use the bookmark to save a title."))
                        .navigationTitle(l("Salvati","Saved"))
                        .navigationDestination(for:Film.self) { Details(film:$0) }
                }
            }
            Tab(l("Sorgenti","Sources"),systemImage:"square.stack.3d.up.fill",value:2) {
                NavigationStack {
                    Sources(adding:$adding)
                        .navigationDestination(for:SourceRoute.self) { SourceCatalog(id:$0.id) }
                        .navigationDestination(for:Film.self) { Details(film:$0) }
                }
            }
            Tab(value:3,role:.search) {
                NavigationStack {
                    SearchView().navigationDestination(for:Film.self) { Details(film:$0) }
                }
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if ProcessInfo.processInfo.arguments.contains("--riva-smoke") {
                await storeCheck(store:library)
            }
        }
        #endif
        .tint(.lagoon)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented:$adding) {
            Importer { selected = 2 }
                .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        }
        .alert(l("Salvataggio non riuscito","Save failed"), isPresented:$library.warning) {
            Button("OK") {}
        } message: { Text(l("Controlla lo spazio libero.","Check your device storage.")) }
    }
}

struct Artwork: View {
    let film: Film
    @State private var approved: URL?
    var body: some View {
        let target = webURL(film.image)
        Color.ink.overlay {
            AsyncImage(url:approved == target ? approved : nil) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Color.white.opacity(0.055).overlay {
                        Image(systemName:film.isShow ? "tv" : "film")
                            .font(.title2).foregroundStyle(.secondary)
                    }
                }
            }
        }.clipped().accessibilityHidden(true)
        .task(id:target) {
            approved = nil
            guard let target else { return }
            do {
                try await Destination.check(target)
                if !Task.isCancelled { approved = target }
            } catch { /* Leave the placeholder in place. */ }
        }
    }
}

struct Bookmark: View {
    @EnvironmentObject var store: Library
    let film: Film
    var saved: Bool { store.isSaved(film) }
    var body: some View {
        Button {
            withAnimation { store.toggle(film) }
        } label: {
            Image(systemName:saved ? "bookmark.fill" : "bookmark")
                .frame(width:26,height:32).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
        .accessibilityLabel(saved ? store.language("Rimuovi dai salvati","Remove bookmark") : store.language("Salva","Save"))
    }
}

struct Home: View {
    @EnvironmentObject var store: Library
    @Binding var adding: Bool
    @State private var category = 0
    var l: Language { store.language }

    var body: some View {
        let unfinished = store.recent.map(\.film).filter { $0.channelID != nil }
        let active = Set(unfinished.map(\.id))
        let catalog = store.films.filter { !active.contains($0.id) }
        let films = unfinished + catalog
        Group {
            if films.isEmpty {
                emptyLibrary
            } else {
                let mixed = films.contains(where:\.isShow) && films.contains { !$0.isShow }
                let filter = mixed ? category : 0
                let recent = filtered(unfinished, by:filter)
                let remaining = filtered(catalog, by:filter)
                ScrollView {
                    if mixed {
                        Picker(l("Tipo","Type"), selection:$category) {
                            Text(l("Tutti","All")).tag(0)
                            Text(l("Film","Movies")).tag(1)
                            Text(l("Serie","Series")).tag(2)
                        }.pickerStyle(.segmented).padding(.horizontal,16).padding(.top,8)
                    }
                    if !recent.isEmpty {
                        sectionHeading(l("Continua a guardare","Continue watching"))
                        ScrollView(.horizontal) {
                            LazyHStack(alignment:.top,spacing:14) {
                                ForEach(recent) { film in Tile(film:film).frame(width:118) }
                            }.padding(.horizontal,16)
                        }.scrollIndicators(.hidden)
                        if !remaining.isEmpty { sectionHeading(l("Catalogo","Catalog")) }
                    }
                    if !remaining.isEmpty { PosterGrid(items:remaining) }
                }
                .refreshable { await store.refresh(store.shelf.channels.map(\.id)) }
            }
        }
        .background(Color.ink.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for:.navigationBar)
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                Button { adding = true } label: {
                    Image(systemName:"plus").foregroundStyle(Color.lagoon)
                }
                .accessibilityLabel(l("Aggiungi sorgenti","Add sources"))
                .accessibilityIdentifier("home.addSources")
            }
        }
        .onChange(of:films.isEmpty) { if films.isEmpty { category = 0 } }
    }

    private func filtered(_ films:[Film], by filter:Int) -> [Film] {
        films.filter { filter == 0 || ($0.isShow ? filter == 2 : filter == 1) }
    }

    private func sectionHeading(_ title:String) -> some View {
        Text(title).font(.headline).frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,16).padding(.top,12).accessibilityAddTraits(.isHeader)
    }

    private var emptyLibrary: some View {
        let channels = store.shelf.channels
        return VStack(spacing:8) {
            if !store.busy.isEmpty {
                ProgressView(l("Aggiornamento in corso…","Updating…"))
            } else if channels.isEmpty {
                Text(l("La tua libreria è vuota","Your library is empty"))
                Text(l("Tocca + in alto a destra per aggiungere una sorgente.",
                       "Tap + in the top right to add a source."))
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(2)
            } else if channels.contains(where:{ !$0.failed && !$0.searches.isEmpty }) {
                Text(l("Cerca un titolo","Search for a title"))
                Text(l("Usa Cerca per trovare film e serie nelle tue sorgenti.",
                       "Use Search to find movies and shows in your sources."))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(l("Nessun titolo disponibile","No titles available"))
                Button(l("Riprova","Retry")) {
                    Task { await store.refresh(channels.map(\.id)) }
                }.font(.subheadline).buttonStyle(.glass)
            }
        }
        .font(.title3.weight(.semibold))
        .multilineTextAlignment(.center)
        .frame(maxWidth:270)
        .padding(.horizontal,24)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct Tile: View {
    @EnvironmentObject var store: Library
    let film: Film
    var body: some View {
        NavigationLink(value:film) {
            VStack(alignment:.leading,spacing:7) {
                Artwork(film:film).aspectRatio(0.71,contentMode:.fit)
                    .overlay(alignment:.bottom) {
                        if let mark = store.marker(for:film) {
                            ProgressView(value:mark.progress).tint(.lagoon).padding(10)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius:17,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:17).stroke(.white.opacity(0.12),lineWidth:0.8))
                Text(film.title).font(.subheadline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                Text(film.source).foregroundStyle(.secondary).font(.caption).lineLimit(1)
            }
        }.buttonStyle(.plain)
        .contextMenu { Button(store.language("Salva o rimuovi","Toggle bookmark"),systemImage:"bookmark"){ store.toggle(film) } }
    }
}

struct PosterGrid: View {
    let items:[Film]
    var body: some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:110,maximum:190),spacing:13,alignment:.top)],spacing:20) {
            ForEach(items) { film in Tile(film:film) }
        }.padding(16)
    }
}

struct CollectionGrid: View {
    let items:[Film]
    let empty:String
    var body: some View {
        ScrollView {
            PosterGrid(items:items)
        }
        .overlay { if items.isEmpty { ContentUnavailableView(empty,systemImage:"film.stack") } }
        .background(Color.ink.ignoresSafeArea())
    }
}
