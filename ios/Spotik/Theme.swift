import SwiftUI
import UIKit

enum Theme {
    static let bg = Color(red: 0.07, green: 0.07, blue: 0.07)
    static let card = Color(white: 0.16)
    static let green = Color(red: 0.114, green: 0.725, blue: 0.329)
    static let sub = Color(white: 0.70)
}

private struct ImageKey: Hashable { let url: URL?; let version: Int }

struct RemoteImage: View {
    @EnvironmentObject var player: PlayerStore
    let url: URL?
    var pixel: Int = 200
    var onLoad: ((UIImage) -> Void)? = nil
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.card)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else if url == nil { Image(systemName: "music.note").font(.title2).foregroundStyle(Theme.sub) }
        }
        .clipped()
        .task(id: ImageKey(url: url, version: player.apiVersion)) {
            guard let url else { return }
            if let img = await ImageLoader.shared.image(url: url, api: player.api, pixel: pixel) {
                image = img
                onLoad?(img)
            }
        }
    }
}

extension UIImage {
    /// Mean colour of the image (drawn into 1×1), used for the player's background gradient.
    var averageColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

struct TrackRow: View {
    let track: Track
    var current = false
    var playing = false

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: track.cover).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name).font(.body).foregroundStyle(current ? Theme.green : .white).lineLimit(1)
                Text(track.artists).font(.subheadline).foregroundStyle(Theme.sub).lineLimit(1)
            }
            Spacer()
            if current { Image(systemName: playing ? "waveform" : "pause.fill").foregroundStyle(Theme.green) }
        }.contentShape(Rectangle())
    }
}

struct PlayCircle: View {
    var playing: Bool
    var size: CGFloat = 56
    var body: some View {
        Image(systemName: playing ? "pause.fill" : "play.fill")
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: size, height: size)
            .background(Theme.green, in: Circle())
    }
}

/// Thin Spotify-style progress bar with a drag-to-seek gesture.
struct SeekBar: View {
    @EnvironmentObject var player: PlayerStore
    let durationMs: Int
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { ctx in
            let live = durationMs > 0 ? Double(player.position(at: ctx.date)) / Double(durationMs) : 0
            let f = min(max(dragFraction ?? live, 0), 1)
            VStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white).frame(width: geo.size.width * f)
                        Circle().fill(.white).frame(width: dragFraction == nil ? 0 : 14, height: 14)
                            .offset(x: geo.size.width * f - 7)
                    }
                    .frame(height: 4).frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / geo.size.width, 0), 1) }
                        .onEnded { v in
                            let x = min(max(v.location.x / geo.size.width, 0), 1)
                            dragFraction = nil
                            player.seek(to: Int(x * Double(durationMs)))
                        })
                }.frame(height: 24)
                HStack {
                    Text(fmt(Int(f * Double(durationMs))))
                    Spacer()
                    Text(fmt(durationMs))
                }.font(.caption2).foregroundStyle(.white.opacity(0.65))
            }
        }
    }

    private func fmt(_ ms: Int) -> String { String(format: "%d:%02d", ms / 60000, (ms / 1000) % 60) }
}
