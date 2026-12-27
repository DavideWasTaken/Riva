import SwiftUI

struct SearchView: View {
    @EnvironmentObject var store: Library
    @State private var term = ""
    @State private var remote:[Film] = []
    @State private var searching = false
    var l: Language { store.language }
    var results:[Film] {
        let local = store.films.filter { term.isEmpty || $0.title.localizedStandardContains(term) }
        var seen = Set<String>()
        return (local + remote).filter { seen.insert($0.id).inserted }
    }
    var body: some View {
        CollectionGrid(items:results,empty:searching ? l("Ricerca…","Searching…") : l("Nessun risultato","No results"))
            .navigationTitle(l("Cerca","Search"))
            .searchable(text:$term,prompt:l("Film e serie","Movies and shows"))
            .overlay(alignment:.top) { if searching { ProgressView().padding(10).glassEffect() } }
            .task(id:term) {
                remote = []
                searching = false
                guard term.count >= 2 else { return }
                do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
                searching = true
                let matches = await store.search(term)
                guard !Task.isCancelled else { return }
                remote = matches
                searching = false
            }
    }
}

struct Sources: View {
    @EnvironmentObject var store: Library
    @Binding var adding: Bool
    var l: Language { store.language }
    var body: some View {
        List {
            Section {
                Button { adding = true } label: {
                    Label(l("Aggiungi sorgenti","Add sources"),systemImage:"plus.circle.fill").font(.headline)
                }
                ForEach(store.shelf.channels) { source in
                    NavigationLink {
                        CollectionGrid(items:source.items,empty:l("Nessun titolo indicizzato","No indexed titles"))
                            .navigationTitle(source.name)
                            .toolbar {
                                Button { Task { await store.update(source.id) } } label: {
                                    Label(l("Aggiorna","Refresh"),systemImage:"arrow.clockwise")
                                }
                            }
                    } label: {
                        HStack(spacing:12) {
                            if store.busy.contains(source.id) { ProgressView() }
                            else { Image(systemName:source.failed ? "exclamationmark.triangle" : "globe")
                                    .foregroundStyle(source.failed ? Color.orange : Color.lagoon) }
                            VStack(alignment:.leading,spacing:4) {
                                Text(source.name).font(.headline).lineLimit(1)
                                Text(status(source)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical,4)
                    }.swipeActions {
                        Button(role:.destructive) {
                            store.shelf.channels.removeAll { $0.id == source.id }
                            store.save()
                        } label: { Label(l("Rimuovi","Remove"), systemImage:"trash") }
                        Button { Task { await store.update(source.id) } } label: {
                            Label(l("Riprova","Retry"),systemImage:"arrow.clockwise")
                        }.tint(.indigo)
                    }
                }
            } header: { Text(l("I miei canali","My channels")) }
              footer: { Text(l("Trascina verso il basso per aggiornare. Scorri un canale verso sinistra per rimuoverlo.",
                               "Pull down to refresh. Swipe left on a channel to remove it.")) }
            Section(l("Preferenze","Preferences")) {
                Picker(l("Lingua","Language"),selection:$store.language) {
                    Text(l("Sistema","System")).tag(Language.system)
                    Text("Italiano").tag(Language.it)
                    Text("English").tag(Language.en)
                }
                Toggle(l("Corti di prova","Demo shorts"),isOn:$store.shelf.showDemo)
                    .onChange(of:store.shelf.showDemo) { store.save() }
                Button(l("Cancella cronologia","Clear history"),role:.destructive) {
                    confirm = true
                }.disabled(store.shelf.history.isEmpty)
            }
            Section {
                Label(l("I dati restano sul dispositivo","Your library stays on this device"),systemImage:"lock")
                Text(l("I siti ricevono le richieste di catalogo, ricerca, immagini e video. Riva non include pubblicità.",
                       "Sources receive catalog, search, artwork and video requests. Riva has no in-app ads."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(l("Sorgenti","Sources"))
        .refreshable { await store.refresh(store.shelf.channels.map(\.id)) }
        .confirmationDialog(l("Cancellare i progressi di visione?","Delete your viewing progress?"),isPresented:$confirm,titleVisibility:.visible) {
            Button(l("Cancella","Delete"),role:.destructive) { store.shelf.history = [:]; store.save() }
        }
    }
    @State private var confirm = false
    func status(_ c: Channel) -> String {
        if store.busy.contains(c.id) { return l("Lettura in corso…","Reading…") }
        if c.failed { return c.items.isEmpty ? l("Irraggiungibile o formato incompatibile","Unavailable or unsupported format") : l("Aggiornamento fallito · cache locale","Refresh failed · cached") }
        let count = "\(c.items.count) " + l("titoli","titles")
        if c.partial { return count + l(" · parziale"," · partial") }
        return count + (c.searches.isEmpty ? "" : l(" · ricerca online"," · online search"))
    }
}

struct Importer: View {
    @EnvironmentObject var store: Library
    @Environment(\.dismiss) var dismiss
    @State private var input = ""
    let onAdd: () -> Void
    var l: Language { store.language }
    var lines: [String] {
        input.split(whereSeparator:\.isWhitespace).map { String($0) }
    }
    var urls: [String] {
        var seen = Set<String>()
        return lines.compactMap { line in
            let address = line.contains("://") ? line : "https://" + line
            guard let url = webURL(address), seen.insert(url.absoluteString).inserted else { return nil }
            return url.absoluteString
        }
    }
    var valid: Bool {
        !urls.isEmpty && lines.count <= 30 && lines.allSatisfy {
            webURL($0.contains("://") ? $0 : "https://" + $0) != nil
        }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    Text(l("Sito, lista o video","Website, list or video")).font(.headline)
                    TextField("https://…",text:$input,axis:.vertical)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .lineLimit(3...7).padding(17).background(.white.opacity(0.08),in:.rect(cornerRadius:20))
                    Text(l("Incolla fino a 30 indirizzi HTTPS, uno per riga. Sono supportati siti compatibili, liste TXT, cataloghi JSON, M3U, HLS e MP4.",
                           "Paste up to 30 HTTPS addresses, one per line. Supports compatible sites, TXT lists, JSON catalogs, M3U, HLS and MP4."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !input.isEmpty && !valid {
                        Text(l("Controlla i link e il limite di 30 indirizzi.","Check your links and the 30-address limit.")).foregroundStyle(.orange)
                    }
                    Button {
                        let addresses = urls
                        onAdd()
                        dismiss()
                        Task { await store.refresh(addresses) }
                    } label: {
                        Label(l("Importa","Import") + (valid ? " (\(urls.count))" : ""),systemImage:"plus")
                            .frame(maxWidth:.infinity,minHeight:31).font(.headline)
                    }.buttonStyle(.glassProminent).controlSize(.large).disabled(!valid)
                }.padding(20)
            }
            .navigationTitle(l("Aggiungi sorgenti","Add sources")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) {
                Button { dismiss() } label: { Label(l("Chiudi","Close"),systemImage:"xmark") }
            }}
        }
    }
}
