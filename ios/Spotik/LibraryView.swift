import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @AppStorage("libraryGrid") private var grid = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if grid {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                        NavigationLink {
                            TrackListView(title: "Любимые треки", uri: LibraryStore.likedURI, cover: nil, owner: nil, liked: true)
                        } label: { LikedCard() }
                        ForEach(library.playlists) { p in
                            NavigationLink { TrackListView(playlist: p) } label: { PlaylistCard(playlist: p) }
                        }
                    }.padding(16).buttonStyle(.plain)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        NavigationLink {
                            TrackListView(title: "Любимые треки", uri: LibraryStore.likedURI, cover: nil, owner: nil, liked: true)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.fill").frame(width: 56, height: 56)
                                    .background(LinearGradient(colors: [.indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Любимые треки").font(.body.weight(.semibold))
                                    Text("Плейлист · \(library.likedTotal) треков").font(.subheadline).foregroundStyle(Theme.sub)
                                }
                            }
                        }
                        ForEach(library.playlists) { p in
                            NavigationLink { TrackListView(playlist: p) } label: {
                                HStack(spacing: 12) {
                                    RemoteImage(url: p.image_url.flatMap(URL.init)).frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(p.name).font(.body.weight(.semibold)).lineLimit(1)
                                        Text("Плейлист · \(p.ownerName)").font(.subheadline)
                                            .foregroundStyle(Theme.sub).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }.padding(16).buttonStyle(.plain)
                }
            }
            .background(Theme.bg)
            .navigationTitle("Библиотека")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { grid.toggle() } label: { Image(systemName: grid ? "list.bullet" : "square.grid.2x2") }
                }
            }
        }
    }
}

struct LikedCard: View {
    @EnvironmentObject var library: LibraryStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "heart.fill").font(.largeTitle).frame(width: 150, height: 150)
                .background(LinearGradient(colors: [.indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text("Любимые треки").font(.subheadline.weight(.semibold))
            Text("\(library.likedTotal) треков").font(.caption).foregroundStyle(Theme.sub)
        }.foregroundStyle(.white)
    }
}
