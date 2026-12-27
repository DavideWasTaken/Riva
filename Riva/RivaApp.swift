import SwiftUI
import UIKit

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
            if film.demo, let path = Bundle.main.path(forResource:film.image,ofType:"png",inDirectory:"Media"),
               let poster = UIImage(contentsOfFile:path) {
                Image(uiImage:poster).resizable().scaledToFill()
            } else {
                AsyncImage(url:webURL(film.image)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { fallback }
                }
            }
        }.clipped().accessibilityHidden(true)
    }
    private var fallback: some View {
        let hue = Double(film.title.utf8.reduce(0){ $0 + Int($1) } % 360)/360
        return LinearGradient(colors:[Color(hue:hue,saturation:0.66,brightness:0.77), .ink],
                              startPoint:.topTrailing,endPoint:.bottomLeading)
            .overlay {
                Text(String(film.title.prefix(1))).font(.system(size:94,weight:.black,design:.serif))
                    .italic().opacity(0.35)
            }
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
    var items: [Film] {
        store.films.filter { category == 0 || ($0.isShow ? category == 2 : category == 1) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                if let first = items.first {
                    hero(first)
                } else {
                    ContentUnavailableView {
                        Label(l("Nessun titolo","No titles"),systemImage:"film.stack")
                    } description: {
                        Text(l("Aggiungi una sorgente o cambia filtro.","Add a source or choose another filter."))
                    } actions: {
                        Button(l("Aggiungi sorgente","Add source")) { adding = true }.buttonStyle(.glassProminent)
                    }.padding(.top,120)
                }
                Picker(l("Tipo","Type"),selection:$category) {
                    Text(l("Tutti","All")).tag(0)
                    Text(l("Film","Movies")).tag(1)
                    Text(l("Serie","Series")).tag(2)
                }.pickerStyle(.segmented).padding(.horizontal,20)
                if !store.recent.isEmpty && category == 0 {
                    rail(l("Continua a guardare","Continue watching"),store.recent.map(\.film))
                }
                if store.shelf.channels.isEmpty {
                    Button { adding = true } label: {
                        HStack(spacing:12) {
                            Image(systemName:"plus.circle.fill").font(.title2).foregroundStyle(Color.lagoon)
                            VStack(alignment:.leading,spacing:3) {
                                Text(l("Aggiungi sorgenti","Add sources")).font(.headline)
                                Text(l("Incolla uno o più indirizzi","Paste one or more URLs")).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"chevron.right").font(.caption.bold())
                        }.padding(.horizontal,18).padding(.vertical,14)
                    }.buttonStyle(.plain).glassEffect(.regular.interactive(),in:.rect(cornerRadius:23)).padding(.horizontal,20)
                }
                if !items.isEmpty {
                    let isDemo = items.allSatisfy(\.demo)
                    rail(isDemo ? l("Corti di prova","Demo shorts") : l("In libreria","In your library"),
                         items.count > 1 ? Array(items.dropFirst()) + [items[0]] : items)
                    if !isDemo && category == 0 {
                        rail(l("Serie","Series"),items.filter(\.isShow))
                        rail(l("Film","Movies"),items.filter { !$0.isShow })
                    }
                }
            }.padding(.bottom,40)
        }
        .ignoresSafeArea(edges:.top)
        .background(Color.ink.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement:.topBarLeading) {
                HStack(spacing:7) {
                    Image(systemName:"water.waves").foregroundStyle(Color.lagoon)
                    Text("RIVA").tracking(3).font(.headline.bold())
                }.padding(.horizontal,5)
            }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement:.topBarTrailing) {
                Button { adding = true } label: { Label(l("Aggiungi sorgente","Add source"),systemImage:"plus") }
            }
        }
        .refreshable { await store.refresh(store.shelf.channels.map(\.id)) }
    }

    private func hero(_ f: Film) -> some View {
        Artwork(film:f).frame(height:490)
            .overlay(LinearGradient(stops:[.init(color:.black.opacity(0.47),location:0),
                 .init(color:.clear,location:0.36),.init(color:.ink.opacity(0.58),location:0.69),
                 .init(color:.ink,location:1)],startPoint:.top,endPoint:.bottom))
            .overlay(alignment:.bottom) {
                VStack(spacing:11) {
                    Text(f.demo ? "RIVA STUDIO    /    DEMO" : f.source.uppercased())
                        .font(.caption2.weight(.bold)).tracking(2.2).foregroundStyle(Color.lagoon)
                    Text(f.title).font(.system(size:53,weight:.semibold,design:.serif))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.55)
                    Text(f.type(l) + (f.demo ? "   ·   2026   ·   HD" : ""))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                    GlassEffectContainer(spacing:12) {
                        HStack(spacing:14) {
                            NavigationLink(value:f) {
                                Label(f.isShow ? l("Episodi","Episodes") : l("Guarda","Watch"),systemImage:"play.fill")
                                    .font(.headline).frame(minWidth:140,minHeight:31)
                            }.buttonStyle(.glassProminent).tint(.lagoon).foregroundStyle(.black).controlSize(.large)
                            Bookmark(film:f)
                        }
                    }.padding(.top,8)
                }.padding(.horizontal,16).padding(.bottom,4)
            }
    }
    @ViewBuilder private func rail(_ title:String,_ films:[Film]) -> some View {
        if !films.isEmpty {
            VStack(alignment:.leading,spacing:12) {
                NavigationLink {
                    CollectionGrid(items:films,empty:"").navigationTitle(title)
                } label: {
                    HStack { Text(title).font(.title3.bold()); Image(systemName:"chevron.right").font(.subheadline.bold()).opacity(0.6) }
                }.buttonStyle(.plain).padding(.horizontal,20)
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(alignment:.top,spacing:13) {
                        ForEach(films.prefix(24)) { f in Tile(film:f).frame(width:136) }
                    }.scrollTargetLayout().padding(.horizontal,20)
                }.scrollTargetBehavior(.viewAligned)
            }
        }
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
                Text(film.demo ? film.type(store.language) : film.source).foregroundStyle(.secondary).font(.caption).lineLimit(1)
            }
        }.buttonStyle(.plain)
        .contextMenu { Button(store.language("Salva o rimuovi","Toggle bookmark"),systemImage:"bookmark"){ store.toggle(film) } }
    }
}

struct CollectionGrid: View {
    let items:[Film]
    let empty:String
    var body: some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:110,maximum:190),spacing:13,alignment:.top)],spacing:20) {
                ForEach(items) { film in Tile(film:film) }
            }.padding(16)
        }
        .overlay { if items.isEmpty { ContentUnavailableView(empty,systemImage:"film.stack") } }
        .background(Color.ink.ignoresSafeArea())
    }
}
