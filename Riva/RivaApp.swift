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
                    CollectionGrid(items:library.shelf.saved, empty:l("Salva un titolo con il segnalibro.","Use the bookmark to save a title."))
                        .navigationTitle(l("Salvati","Saved"))
                        .navigationDestination(for:Film.self) { Details(film:$0) }
                }
            }
            Tab(l("Sorgenti","Sources"),systemImage:"square.stack.3d.up.fill",value:2) {
                NavigationStack {
                    Sources(adding:$adding)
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
    var body: some View {
        Color.ink.overlay {
            AsyncImage(url:webURL(film.image)) { phase in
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
    }
}

struct Bookmark: View {
    @EnvironmentObject var store: Library
    let film: Film
    var saved: Bool { store.shelf.saved.contains { $0.id == film.id } }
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
        let films = store.films
        Group {
            if films.isEmpty {
                VStack(spacing:8) {
                    Text(l("La tua libreria è vuota","Your library is empty"))
                        .font(.title3.weight(.semibold))
                    Text(l("Tocca + in alto a destra per aggiungere una sorgente.",
                           "Tap + in the top right to add a source."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth:270)
                .padding(.horizontal,24)
                .frame(maxWidth:.infinity, maxHeight:.infinity)
            } else {
                let mixed = films.contains(where:\.isShow) && films.contains { !$0.isShow }
                ScrollView {
                    if mixed {
                        Picker(l("Tipo","Type"), selection:$category) {
                            Text(l("Tutti","All")).tag(0)
                            Text(l("Film","Movies")).tag(1)
                            Text(l("Serie","Series")).tag(2)
                        }.pickerStyle(.segmented).padding(.horizontal,16).padding(.top,8)
                    }
                    PosterGrid(items:ordered(films, filter:mixed ? category : 0))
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

    // Put unfinished titles first without adding a duplicate shelf.
    private func ordered(_ films:[Film], filter:Int) -> [Film] {
        let selected = films.filter { filter == 0 || ($0.isShow ? filter == 2 : filter == 1) }
        let byID = Dictionary(uniqueKeysWithValues:selected.map { ($0.id, $0) })
        let recent = store.recent.compactMap { byID[$0.film.id] }
        let active = Set(recent.map(\.id))
        return recent + selected.filter { !active.contains($0.id) }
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
                        if let mark = store.shelf.history[film.id] {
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
