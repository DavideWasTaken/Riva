import SwiftUI

struct SearchView: View {
    @EnvironmentObject var store: Library
    @State private var term = ""
    @State private var retry = 0
    @State private var completed: Query?
    @State private var outcome: SearchOutcome?
    var l: Language { store.language }

    private struct Query: Equatable {
        let term: String
        let endpoints: [String]
        let attempt: Int
        var online: Bool { term.count >= 2 && !endpoints.isEmpty }
    }

    var body: some View {
        let query = Query(term:term.trimmingCharacters(in:.whitespacesAndNewlines),
                          endpoints:store.shelf.channels.flatMap(\.searches), attempt:retry)
        let response = completed == query ? outcome : nil
        let searching = query.online && response == nil
        let local = store.films.filter { query.term.isEmpty || $0.title.localizedStandardContains(query.term) }
        let results = store.uniqueFilms(local + (response?.items ?? []))
        let failure = searchFailure(response)
        Group {
            if results.isEmpty, let failure {
                ContentUnavailableView {
                    Label(failure,systemImage:"exclamationmark.triangle")
                } actions: {
                    retryButton
                }
            } else {
                CollectionGrid(items:results,empty:searching ? l("Ricerca…","Searching…") : l("Nessun risultato","No results"))
                    .safeAreaInset(edge:.top) {
                        if let failure {
                            HStack {
                                Label(failure,systemImage:"exclamationmark.triangle").font(.subheadline)
                                Spacer()
                                retryButton
                            }.padding(.horizontal,16).padding(.vertical,4).background(Color.ink)
                        } else if searching {
                            ProgressView().padding(8)
                        }
                    }
            }
        }
        .background(Color.ink.ignoresSafeArea())
        .navigationTitle(l("Cerca","Search"))
        .searchable(text:$term, placement:.navigationBarDrawer(displayMode:.always),
                    prompt:l("Film e serie","Movies and shows"))
        .task(id:query) {
            guard query.online, query != completed else { return }
            do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
            let matches = await store.search(query.term)
            guard !Task.isCancelled else { return }
            outcome = matches
            completed = query
        }
    }

    private func searchFailure(_ result: SearchOutcome?) -> String? {
        guard let result, result.failed > 0 else { return nil }
        return result.failed == result.attempted
            ? l("Ricerca online non disponibile","Online search unavailable")
            : l("Ricerca incompleta","Incomplete search")
    }

    private var retryButton: some View {
        Button(l("Riprova","Retry")) { retry += 1 }.buttonStyle(.glass)
    }
}

struct SourceRoute: Hashable {
    let id: String
}

struct Sources: View {
    @EnvironmentObject var store: Library
    @Binding var adding: Bool
    @AppStorage("autoNextEpisode") private var autoNextEpisode = true
    var l: Language { store.language }
    var body: some View {
        List {
            Section {
                Button { adding = true } label: {
                    Label(l("Aggiungi sorgenti","Add sources"),systemImage:"plus.circle.fill").font(.headline)
                }
                ForEach(store.shelf.channels) { source in
                    NavigationLink(value:SourceRoute(id:source.id)) {
                        HStack(spacing:12) {
                            if store.busy.contains(source.id) { ProgressView().controlSize(.small).accessibilityHidden(true) }
                            else {
                                Circle().fill(healthColor(source)).frame(width:9,height:9)
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment:.leading,spacing:4) {
                                Text(source.name).font(.headline).lineLimit(1)
                                Text(status(source)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical,4).accessibilityElement(children:.combine)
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
                Toggle(l("Riproduci episodio successivo","Autoplay next episode"),isOn:$autoNextEpisode)
                Button(l("Cancella cronologia","Clear history"),role:.destructive) {
                    confirm = true
                }.disabled(store.shelf.history.isEmpty)
            }
        }
        .navigationTitle(l("Sorgenti","Sources"))
        .refreshable { await store.refresh(store.shelf.channels.map(\.id)) }
        .confirmationDialog(l("Cancellare i progressi di visione?","Delete your viewing progress?"),isPresented:$confirm,titleVisibility:.visible) {
            Button(l("Cancella","Delete"),role:.destructive) { store.shelf.history = [:]; store.save() }
        }
    }
    @State private var confirm = false
    private func healthColor(_ source:Channel) -> Color {
        if source.failed { return .red }
        if source.partial || source.lastIssue != nil { return .orange }
        return source.date == nil ? .secondary : .lagoon
    }
    func status(_ c: Channel) -> String {
        if store.busy.contains(c.id) { return l("Lettura in corso…","Reading…") }
        if c.failed {
            let state: String
            switch c.lastIssue {
            case .localAddress: state = l("DNS locale o riservato","Local or reserved DNS result")
            case .http(let code): state = "HTTP \(code)"
            case .emptyCatalog, .parse: state = l("Catalogo non riconosciuto","Unrecognized catalog")
            case .verification: state = l("Verifica richiesta","Verification required")
            case .network(let code) where (-1206 ... -1200).contains(code):
                state = l("Errore HTTPS","HTTPS error")
            default: state = l("Aggiornamento fallito","Refresh failed")
            }
            return state + (c.items.isEmpty ? "" : l(" · titoli in cache"," · cached titles"))
        }
        let count = "\(store.uniqueFilms(c.items).count) " + l("titoli","titles")
        if c.partial { return count + l(" · parziale"," · partial") }
        return count + (c.searches.isEmpty ? "" : l(" · ricerca online"," · online search"))
    }
}

struct SourceCatalog: View {
    @EnvironmentObject private var store: Library
    let id: String
    @State private var expanded = false
    var l: Language { store.language }
    var busy: Bool { store.busy.contains(id) }

    private var preferredPlayer: Binding<PlayerPreference> {
        Binding(get:{ store.preference(for:id) }, set:{ store.setPreference($0,for:id) })
    }

    var body: some View {
        // Read by ID so an open channel shows the result of its next refresh.
        if let source = store.shelf.channels.first(where: { $0.id == id }) {
            let items = store.items(in:source)
            ScrollView {
                DisclosureGroup(isExpanded:$expanded) {
                    VStack(alignment:.leading,spacing:10) {
                        if let issue = source.lastIssue {
                            Text(l.playbackError(issue)).foregroundStyle(.orange)
                        } else if source.failed {
                            Text(l("Aggiorna per individuare la causa dell’ultimo errore.",
                                   "Refresh to diagnose the previous error."))
                        } else if source.partial {
                            Text(l("È stato raggiunto il limite di lettura del catalogo.",
                                   "The catalog reached the import limit."))
                        }
                        if let attempt = source.lastAttempt {
                            LabeledContent(l("Ultimo tentativo","Last attempt")) {
                                Text(attempt,format:.dateTime.day().month().hour().minute())
                            }
                        }
                        if let success = source.date {
                            LabeledContent(l("Catalogo aggiornato","Catalog updated")) {
                                Text(success,format:.dateTime.day().month().hour().minute())
                            }
                        }
                        LabeledContent(l("Titoli in cache","Cached titles"),value:"\(source.items.count)")
                        Button {
                            Task { await store.update(id,checkDuplicates:true) }
                        } label: {
                            Label(l("Aggiorna e verifica","Refresh and check"),systemImage:"arrow.clockwise")
                        }.buttonStyle(.glass).disabled(busy)
                        if !source.possibleDuplicates.isEmpty {
                            Text(l("La verifica confronta gli indirizzi delle schede simili senza scaricare i video.",
                                   "The check compares similar title addresses without downloading videos."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.font(.subheadline).padding(.top,10)
                } label: {
                    HStack {
                        Label(l("Diagnostica","Diagnostics"),systemImage:"stethoscope")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if busy { ProgressView() }
                        else if source.failed || source.partial {
                            Text(source.failed ? l("Errore","Error") : l("Parziale","Partial")).foregroundStyle(.orange)
                        } else {
                            Text(l("Catalogo disponibile","Catalog available")).foregroundStyle(.secondary)
                        }
                    }.font(.caption)
                }
                .padding(16).background(.white.opacity(0.055),in:.rect(cornerRadius:18))
                .padding(.horizontal,16).padding(.top,8)
                LabeledContent(l("Lettore preferito","Preferred player")) {
                    Picker(l("Lettore preferito","Preferred player"),selection:preferredPlayer) {
                        Text(l("Automatico","Automatic")).tag(PlayerPreference.automatic)
                        Text(l("Solo nativo","Native only")).tag(PlayerPreference.native)
                        Text(l("Esterno","Embedded")).tag(PlayerPreference.embedded)
                    }
                    .labelsHidden().pickerStyle(.menu)
                }
                .font(.subheadline).padding(.horizontal,20)
                if items.isEmpty {
                    ContentUnavailableView(l("Nessun titolo indicizzato","No indexed titles"),systemImage:"film.stack")
                } else {
                    PosterGrid(items:items)
                }
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle(source.name)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.update(id) }
            .toolbar {
                Button { Task { await store.update(id) } } label: {
                    Label(l("Aggiorna","Refresh"),systemImage:"arrow.clockwise")
                }.disabled(busy)
            }
            .onChange(of:source.lastAttempt,initial:true) {
                if source.failed || source.lastIssue != nil { expanded = true }
            }
        } else {
            ContentUnavailableView(l("Sorgente rimossa","Source removed"),systemImage:"globe")
        }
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
