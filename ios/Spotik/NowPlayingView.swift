import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerStore
    @Environment(\.dismiss) private var dismiss
    @State private var tint = Color(white: 0.25)
    @State private var showEQ = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [tint, Theme.bg], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if let t = player.track, let st = player.status {
                VStack(spacing: 0) {
                    HStack {
                        Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)) }
                        Spacer()
                        VStack(spacing: 2) {
                            Text("СЕЙЧАС ИГРАЕТ").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                            Text(t.album).font(.caption.weight(.semibold)).lineLimit(1)
                        }
                        Spacer()
                        Menu {
                            Button("В очередь", systemImage: "text.badge.plus") { player.addToQueue(t.uri) }
                            Button("Эквалайзер", systemImage: "slider.vertical.3") { showEQ = true }
                        } label: { Image(systemName: "ellipsis").font(.title3.weight(.semibold)) }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 24).padding(.top, 14)

                    Spacer(minLength: 12)
                    RemoteImage(url: t.largeCover ?? t.cover, pixel: 700, onLoad: { img in
                        if let c = img.averageColor { withAnimation(.easeInOut(duration: 0.5)) { tint = Color(c).opacity(0.85) } }
                    })
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.88)
                    .animation(.spring(duration: 0.4), value: player.isPlaying)
                    .padding(.horizontal, 24)
                    Spacer(minLength: 12)

                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.name).font(.title2.bold()).lineLimit(1)
                            Text(t.artists).font(.body).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        }
                        Spacer()
                        Button { player.toggleLiked() } label: {
                            Image(systemName: player.liked ? "heart.fill" : "heart").font(.title2)
                                .foregroundStyle(player.liked ? Theme.green : .white)
                        }
                    }.padding(.horizontal, 24).foregroundStyle(.white)

                    SeekBar(durationMs: t.durationMs).padding(.horizontal, 24).padding(.top, 14)

                    HStack {
                        Button { player.setShuffle(!st.shuffle_context) } label: {
                            Image(systemName: "shuffle").foregroundStyle(st.shuffle_context ? Theme.green : .white)
                        }
                        Spacer()
                        Button { player.prev() } label: { Image(systemName: "backward.fill").font(.title) }
                        Spacer()
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 74))
                        }
                        Spacer()
                        Button { player.next() } label: { Image(systemName: "forward.fill").font(.title) }
                        Spacer()
                        Button { player.cycleRepeat() } label: {
                            Image(systemName: st.repeat_track ? "repeat.1" : "repeat")
                                .foregroundStyle(st.repeat_track || st.repeat_context ? Theme.green : .white)
                        }
                    }
                    .font(.title3).foregroundStyle(.white).padding(.horizontal, 30).padding(.top, 6)

                    HStack {
                        Label(qualityText(t: st.track), systemImage: "waveform")
                        Spacer()
                        Button { showEQ = true } label: { Label("Эквалайзер", systemImage: "slider.vertical.3") }
                    }
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 24).padding(.vertical, 16)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showEQ) { NavigationStack { EqualizerView() }.presentationDetents([.large]) }
    }

    private func qualityText(t: LibrespotTrack?) -> String {
        guard let t else { return "" }
        if let f = t.format, f.hasPrefix("OGG_VORBIS_"), let kbps = Int(f.dropFirst(11)) { return "Vorbis · \(kbps) кбит/с" }
        if let c = t.codec, !c.isEmpty { return c.capitalized + (t.bitrate.map { " · \($0) кбит/с" } ?? "") }
        return "Spotify · до 320 кбит/с"
    }
}
