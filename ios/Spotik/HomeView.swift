import SwiftUI

struct HomeView: View {
    @EnvironmentObject var player: PlayerStore
    @EnvironmentObject var library: LibraryStore

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Доброе утро"
        case 12..<18: "Добрый день"
        case 18..<23: "Добрый вечер"
        default: "Доброй ночи"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        NavigationLink {
                            TrackListView(title: "Любимые треки", uri: LibraryStore.likedURI, cover: nil, owner: nil, liked: true)
                        } label: { QuickTile(title: "Любимые треки", cover: nil, liked: true) }
                        ForEach(library.playlists.prefix(7)) { p in
                            NavigationLink { TrackListView(playlist: p) } label: {
                                QuickTile(title: p.name, cover: p.image_url.flatMap(URL.init), liked: false)
                            }
                        }
                    }.buttonStyle(.plain)

                    if library.playlists.count > 7 {
                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 14) {
                                    ForEach(library.playlists.dropFirst(7)) { p in
                                        NavigationLink { TrackListView(playlist: p) } label: { PlaylistCard(playlist: p) }
                                    }
                                }
                            }
                        } header: { Text("Ваши плейлисты").font(.title3.bold()) }
                    }

                    if !library.liked.isEmpty {
                        Section {
                            ForEach(library.liked.prefix(8)) { t in
                                Button { player.play(uri: LibraryStore.likedURI, skipTo: t.uri, track: t) } label: {
                                    TrackRow(track: t, current: player.track?.uri == t.uri, playing: player.isPlaying)
                                }.buttonStyle(.plain)
                            }
                        } header: { Text("Из любимых").font(.title3.bold()) }
                    }
                    if !library.loaded { ProgressView().frame(maxWidth: .infinity) }
                    if let f = library.failure { Text(f).foregroundStyle(Theme.sub) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(LinearGradient(colors: [Theme.green.opacity(0.35), Theme.bg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)).ignoresSafeArea())
            .navigationTitle(greeting)
            .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}

struct QuickTile: View {
    let title: String
    let cover: URL?
    let liked: Bool

    var body: some View {
        HStack(spacing: 10) {
            if liked {
                Image(systemName: "heart.fill").foregroundStyle(.white).frame(width: 56, height: 56)
                    .background(LinearGradient(colors: [.indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                RemoteImage(url: cover).frame(width: 56, height: 56)
            }
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct PlaylistCard: View {
    let playlist: Playlist

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: playlist.image_url.flatMap(URL.init), pixel: 420).frame(width: 150, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(playlist.name).font(.subheadline.weight(.semibold)).lineLimit(2).frame(width: 150, alignment: .leading)
            Text(playlist.ownerName).font(.caption).foregroundStyle(Theme.sub).lineLimit(1).frame(width: 150, alignment: .leading)
        }.foregroundStyle(.white)
    }
}
