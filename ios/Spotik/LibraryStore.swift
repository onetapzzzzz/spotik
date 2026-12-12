import Foundation

/// Playlists and Liked Songs, loaded once per session and shared by Home, Library and local search.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var liked: [Track] = []
    @Published private(set) var likedTotal = 0
    @Published private(set) var failure: String?
    @Published private(set) var loaded = false
    @Published private(set) var likedDone = false

    static let likedURI = "spotify:collection:tracks"

    func load(api: API) async {
        do {
            let page: PlaylistPage = try await api.get("api/library/playlists", query: ["limit": "500"])
            playlists = page.items
            failure = nil
        } catch { failure = error.localizedDescription }
        loaded = true
        await loadLiked(api: api)
    }

    /// go-librespot enumerates a context in the background: poll until every entry has metadata.
    /// Published in big steps (not every second) so SwiftUI does not re-render the whole app for each poll.
    private func loadLiked(api: API) async {
        var published = 0
        for _ in 0..<120 {
            guard let r: ContextTracks = try? await api.get("api/context/tracks", query: ["uri": Self.likedURI]) else { return }
            likedTotal = r.length
            let finished = r.ready && r.cached >= r.length
            if finished || r.cached - published >= 400 {
                liked = r.tracks.compactMap { $0.track?.track }
                published = r.cached
            }
            if finished { likedDone = true; return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
        }
    }

    func searchLocal(_ q: String) -> [Track] {
        let words = q.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        return liked.filter { t in
            let hay = (t.name + " " + t.artists + " " + t.album).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }.prefix(60).map { $0 }
    }
}
