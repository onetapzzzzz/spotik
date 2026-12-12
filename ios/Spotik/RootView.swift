import SwiftUI

struct RootView: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var player: PlayerStore
    @StateObject private var library = LibraryStore()
    @State private var showPlayer = false
    @State private var tab = 0

    var body: some View {
        Group {
            if settings.isConfigured { main } else { ServerSetupView() }
        }
        .alert("Ошибка", isPresented: Binding(get: { player.error != nil }, set: { if !$0 { player.error = nil } })) {
            Button("OK") { player.error = nil }
        } message: { Text(player.error ?? "") }
    }

    private var main: some View {
        TabView(selection: $tab) {
            Tab("Главная", systemImage: "house.fill", value: 0) { HomeView() }
            Tab("Библиотека", systemImage: "books.vertical.fill", value: 1) { LibraryView() }
            Tab("Настройки", systemImage: "gearshape.fill", value: 2) { SettingsView() }
            Tab("Поиск", systemImage: "magnifyingglass", value: 3, role: .search) { SearchView() }
        }
        .modifier(PlayerAccessory(showPlayer: $showPlayer))
        .environmentObject(library)
        .sheet(isPresented: $showPlayer) { NowPlayingView().environmentObject(library) }
        .task(id: settings.server + settings.token) {
            player.start(api: settings.api)
            await library.load(api: settings.api)
        }
    }
}

/// iOS 26: the mini player lives in the Liquid Glass tab bar accessory (like Apple Music).
/// Earlier versions fall back to a bar above the tab bar.
struct PlayerAccessory: ViewModifier {
    @EnvironmentObject var player: PlayerStore
    @Binding var showPlayer: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory {
                    MiniPlayer().contentShape(Rectangle()).onTapGesture { showPlayer = true }
                }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if player.track != nil {
                    MiniPlayer().padding(.bottom, 52).background(.ultraThinMaterial)
                        .onTapGesture { showPlayer = true }
                }
            }
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: PlayerStore

    var body: some View {
        HStack(spacing: 12) {
            if let t = player.track {
                RemoteImage(url: t.cover).frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(t.artists).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                Text("Ничего не играет").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button { player.toggle() } label: {
                if player.isBuffering { ProgressView().frame(width: 24, height: 24) }
                else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3) }
            }
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.title3) }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }
}
