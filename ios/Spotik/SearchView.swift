import SwiftUI

struct SearchView: View {
    @EnvironmentObject var player: PlayerStore
    @EnvironmentObject var library: LibraryStore
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var message: String?
    @State private var busy = false
    @State private var local = false
    @AppStorage("recentSearches") private var recentRaw = ""

    private var recents: [String] { recentRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    if !recents.isEmpty {
                        Section {
                            ForEach(recents, id: \.self) { r in
                                Button { query = r } label: { Label(r, systemImage: "clock.arrow.circlepath").foregroundStyle(.white) }
                            }
                        } header: {
                            HStack { Text("Недавние запросы"); Spacer(); Button("Очистить") { recentRaw = "" } }
                        }
                    } else {
                        Text("Ищите треки по названию или исполнителю").foregroundStyle(Theme.sub)
                            .listRowBackground(Color.clear)
                    }
                } else {
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(Theme.sub).listRowBackground(Color.clear)
                    }
                    ForEach(results) { t in
                        Button { player.play(uri: t.uri, track: t); remember() } label: {
                            TrackRow(track: t, current: player.track?.uri == t.uri, playing: player.isPlaying)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("В очередь", systemImage: "text.badge.plus") { player.addToQueue(t.uri) } }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .overlay { if busy && results.isEmpty { ProgressView() } }
            .navigationTitle("Поиск")
            .searchable(text: $query, prompt: "Треки, исполнители")
            .onSubmit(of: .search) { remember() }
            .task(id: query) { await search() }
        }
    }

    private func remember() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        recentRaw = ([q] + recents.filter { $0 != q }).prefix(10).joined(separator: "\n")
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let api = player.api else { results = []; message = nil; return }
        try? await Task.sleep(nanoseconds: 400_000_000)  // debounce; cancelled by task(id:) on new input
        if Task.isCancelled { return }
        busy = true
        defer { busy = false }
        do {
            let r: SearchResponse = try await api.get("web/v1/search", query: ["q": q, "type": "track", "limit": "30"])
            results = r.result
            message = results.isEmpty ? "Ничего не найдено" : nil
        } catch let e as APIError where e.status == 429 {
            // Spotify rate-limits the shared client; fall back to searching Liked Songs on-device.
            results = library.searchLocal(q)
            message = "Поиск Spotify временно ограничен (лимит запросов). Показаны совпадения среди любимых треков."
                + (results.isEmpty ? " Ничего не найдено." : "")
        } catch {
            if !Task.isCancelled { results = []; message = error.localizedDescription }
        }
    }
}
