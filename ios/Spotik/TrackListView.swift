import SwiftUI

struct TrackListView: View {
    @EnvironmentObject var player: PlayerStore
    @EnvironmentObject var library: LibraryStore
    let title: String
    let uri: String
    let cover: URL?
    let owner: String?
    var liked = false
    @State private var tracks: [Track] = []
    @State private var total = 0
    @State private var done = false
    @State private var failure: String?
    @State private var tint: Color = Theme.card

    init(title: String, uri: String, cover: URL?, owner: String?, liked: Bool = false) {
        self.title = title; self.uri = uri; self.cover = cover; self.owner = owner; self.liked = liked
    }

    init(playlist p: Playlist) {
        self.init(title: p.name, uri: p.uri, cover: p.image_url.flatMap(URL.init), owner: p.ownerName)
    }

    private var isContextPlaying: Bool { player.status?.context_uri == uri && player.isPlaying }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 14) {
                    Group {
                        if liked {
                            Image(systemName: "heart.fill").font(.system(size: 70))
                                .frame(width: 220, height: 220)
                                .background(LinearGradient(colors: [.indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        } else {
                            RemoteImage(url: cover, pixel: 600, onLoad: { img in
                                if let c = img.averageColor { tint = Color(c) }
                            }).frame(width: 220, height: 220)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 6)).shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.title2.bold())
                        Text([owner, (liked ? library.likedTotal : total) > 0 ? "\(liked ? library.likedTotal : total) треков" : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Theme.sub)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 18) {
                        Button { player.setShuffle(true); player.play(uri: uri) } label: {
                            Image(systemName: "shuffle").font(.title3)
                        }
                        Spacer()
                        Button {
                            if isContextPlaying { player.pause() } else if player.status?.context_uri == uri { player.resume() }
                            else { player.setShuffle(false); player.play(uri: uri) }
                        } label: { PlayCircle(playing: isContextPlaying) }
                    }.buttonStyle(.plain)
                }
                .padding(16).padding(.top, 8)

                ForEach(liked ? library.liked : tracks) { t in
                    Button { player.play(uri: uri, skipTo: t.uri, track: t) } label: {
                        TrackRow(track: t, current: player.track?.uri == t.uri, playing: player.isPlaying)
                            .padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("В очередь", systemImage: "text.badge.plus") { player.addToQueue(t.uri) } }
                }
                if !(liked ? library.likedDone : done) {
                    HStack { ProgressView(); Text("Загрузка \((liked ? library.liked : tracks).count)/\(liked ? library.likedTotal : total)").font(.caption).foregroundStyle(Theme.sub) }
                        .padding(16)
                }
                if let failure { Text(failure).foregroundStyle(Theme.sub).padding(16) }
            }
        }
        .background(LinearGradient(colors: [tint.opacity(0.65), Theme.bg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45)).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task(id: player.apiVersion) { await load() }
    }

    private func load() async {
        guard !liked, let api = player.api else { return }
        for _ in 0..<180 {
            do {
                let r: ContextTracks = try await api.get("api/context/tracks", query: ["uri": uri])
                total = r.length
                let loaded = r.tracks.compactMap { $0.track?.track }
                if loaded.count != tracks.count { tracks = loaded }
                if r.ready && r.cached >= r.length { done = true; return }
            } catch { failure = error.localizedDescription; return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
        }
        done = true
    }
}
