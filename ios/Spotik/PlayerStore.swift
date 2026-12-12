import Foundation
import MediaPlayer
import UIKit

@MainActor
final class PlayerStore: ObservableObject {
    @Published private(set) var status: PlayerStatus?
    @Published private(set) var connected = false
    @Published private(set) var liked = false
    @Published var error: String?
    /// Bumped whenever `api` is (re)created; views key their loading tasks on it.
    @Published private(set) var apiVersion = 0

    /// Shown immediately after a tap, before the server has loaded the track.
    @Published private(set) var pending: Track?
    private var pendingSince = Date.distantPast
    private var idleTask: Task<Void, Never>?
    private var refreshing = false
    private var refreshAgain = false

    private(set) var api: API?
    private let audio = AudioStream()
    private var events: URLSessionWebSocketTask?
    private var eventsGen = 0
    private var basePosition = 0
    private var baseDate = Date()
    /// After a seek, status updates may still carry the old position for a moment; ignore those.
    private var seekHold: (ms: Int, until: Date)?
    private var artworkURL: URL?
    private var artwork: MPMediaItemArtwork?

    var track: Track? { status?.track?.track ?? pending }
    var isBuffering: Bool { pending != nil && status?.track == nil || status?.buffering == true }
    var isPlaying: Bool {
        if pending != nil && status?.track == nil { return true }
        return status.map { !$0.paused && !$0.stopped } ?? false
    }

    init() {
        audio.onConnection = { [weak self] ok in
            Task { @MainActor in self?.connected = ok }
        }
        setupRemoteCommands()
    }

    // MARK: lifecycle

    func start(api: API) {
        self.api = api
        apiVersion += 1
        audio.connect(url: api.wsURL("audio"), session: api.session)
        openEvents()
        Task { await refresh() }
    }

    func stop() {
        eventsGen += 1
        events?.cancel(with: .goingAway, reason: nil)
        audio.disconnect()
        api = nil
        status = nil
    }

    /// Position in ms, interpolated between server updates.
    func position(at date: Date = Date()) -> Int {
        guard let d = track?.durationMs else { return 0 }
        let extra = isPlaying ? Int(date.timeIntervalSince(baseDate) * 1000) : 0
        return min(d, basePosition + extra)
    }

    // MARK: events

    private func openEvents() {
        guard let api else { return }
        eventsGen += 1
        let gen = eventsGen
        let t = api.session.webSocketTask(with: api.wsURL("events"))
        events = t
        t.resume()
        listen(t, gen)
    }

    private func listen(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.eventsGen else { return }
                switch result {
                case .success:
                    await self.refresh()
                    self.listen(t, gen)
                case .failure:
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if gen == self.eventsGen { self.openEvents() }
                }
            }
        }
    }

    /// Coalesces bursts of events / commands into at most one request in flight plus one follow-up.
    func refresh() async {
        if refreshing { refreshAgain = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            guard let api else { return }
            do {
                let st: PlayerStatus = try await api.get("api/status")
                apply(st)
            } catch {
                if (error as NSError).code != NSURLErrorCancelled { NSLog("SPOTIK status failed: %@", String(describing: error)) }
            }
        } while refreshAgain
    }

    private func apply(_ st: PlayerStatus) {
        let changed = st.track?.uri != status?.track?.uri
        let trackChanged = st.track?.uri != status?.track?.uri
        if st.track != nil || Date().timeIntervalSince(pendingSince) > 8 { pending = nil }
        status = st
        manageIdle(playing: !st.paused && !st.stopped)
        if trackChanged { Task { await checkLiked() } }
        let reported = st.track?.position ?? 0
        if let h = seekHold, !changed, Date() < h.until, abs(reported - h.ms) > 2500 {
            // stale position from before the seek: keep our own
        } else {
            seekHold = nil
            basePosition = reported
            baseDate = Date()
        }
        if st.paused || st.stopped { audio.flush() }
        updateNowPlaying(reloadArtwork: changed)
    }

    // MARK: idle power management

    /// Paused/stopped for 5 minutes: release audio hardware and the audio socket. Playing again restores them.
    private func manageIdle(playing: Bool) {
        if playing {
            idleTask?.cancel()
            idleTask = nil
            if audio.isSuspended, let api { audio.connect(url: api.wsURL("audio"), session: api.session) }
        } else if idleTask == nil {
            idleTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.audio.suspend()
                self.idleTask = nil
            }
        }
    }

    // MARK: likes

    func checkLiked() async {
        struct R: Decodable { struct I: Decodable { let liked: Bool }; let items: [I] }
        guard let api, let uri = track?.uri,
              let r: R = try? await api.get("api/library/liked", query: ["uris": uri]) else { return }
        liked = r.items.first?.liked ?? false
    }

    func toggleLiked() {
        guard let api, let uri = track?.uri else { return }
        liked.toggle()
        let value = liked
        Task {
            do { try await api.call("api/library/liked", body: ["uris": [uri], "liked": value]) }
            catch { self.liked.toggle(); self.error = error.localizedDescription }
        }
    }

    // MARK: commands

    private func send(_ path: String, _ body: [String: Any] = [:], flush: Bool = false) {
        guard let api else { return }
        if flush { audio.flush() }
        Task {
            do { try await api.call("api/player/" + path, body: body) } catch { self.error = error.localizedDescription }
            await refresh()
        }
    }

    func play(uri: String, skipTo: String? = nil, track: Track? = nil) {
        if let track {
            pending = track
            pendingSince = Date()
        }
        if audio.isSuspended, let api { audio.connect(url: api.wsURL("audio"), session: api.session) }
        var b: [String: Any] = ["uri": uri]
        if let skipTo { b["skip_to_uri"] = skipTo }
        send("play", b, flush: true)
        // Spotify sometimes refuses every track (another device is playing on the account);
        // say so instead of silently showing "nothing is playing".
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            await refresh()
            if pending != nil || status?.stopped == true || status?.track == nil {
                pending = nil
                error = "Spotify не смог начать воспроизведение. Закройте официальное приложение Spotify на всех устройствах и попробуйте снова. Сервер при необходимости перезапустит сессию сам."
            }
        }
    }

    func toggle() {
        guard let st = status else { return }
        if st.paused || st.stopped { resume() } else { send("pause", flush: true) }
    }

    func resume() {
        if audio.isSuspended, let api { audio.connect(url: api.wsURL("audio"), session: api.session) }
        send("resume")
    }
    func pause() { send("pause", flush: true) }
    func next() { send("next", flush: true) }
    func prev() { send("prev", flush: true) }

    func seek(to ms: Int) {
        basePosition = ms
        baseDate = Date()
        seekHold = (ms, Date().addingTimeInterval(2))
        objectWillChange.send()
        send("seek", ["position": ms], flush: true)
    }

    func setShuffle(_ on: Bool) { send("shuffle_context", ["shuffle_context": on]) }

    /// off → repeat context → repeat track → off
    func cycleRepeat() {
        guard let st = status else { return }
        if st.repeat_track { send("repeat_track", ["repeat_track": false]) }
        else if st.repeat_context {
            send("repeat_context", ["repeat_context": false])
            send("repeat_track", ["repeat_track": true])
        } else { send("repeat_context", ["repeat_context": true]) }
    }

    func setVolume(_ percent: Int) { send("volume", ["volume": percent]) }
    func addToQueue(_ uri: String) { send("add_to_queue", ["uri": uri]) }

    // MARK: lock screen

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.prev() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: Int(e.positionTime * 1000)) }
            return .success
        }
    }

    private func updateNowPlaying(reloadArtwork: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        guard let t = track else { center.nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.name,
            MPMediaItemPropertyArtist: t.artists,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: Double(t.durationMs) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(basePosition) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork, artworkURL == t.cover { info[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused

        if reloadArtwork, let url = t.cover, url != artworkURL {
            artworkURL = url
            artwork = nil
            Task {
                guard let img = await ImageLoader.shared.image(url: url, api: api, pixel: 600) else { return }
                guard self.artworkURL == url else { return }
                self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                self.updateNowPlaying(reloadArtwork: false)
            }
        }
    }
}

/// Loads covers through the gateway (/img), so they work regardless of the phone's VPN.
/// Images are decoded off the main thread at the size they are shown, not full resolution.
final class ImageLoader {
    static let shared = ImageLoader()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 150
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    func image(url: URL, api: API?, pixel: Int = 200) async -> UIImage? {
        let key = "\(url.absoluteString)@\(pixel)" as NSString
        if let c = cache.object(forKey: key) { return c }
        guard let api else { return nil }
        // Detached: SwiftUI cancels a view's .task on re-render, which must not abort the download.
        let img: UIImage? = await Task.detached(priority: .utility) {
            guard let data = try? await api.call("img", query: ["u": url.absoluteString]),
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixel,
            ]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map(UIImage.init(cgImage:))
        }.value
        if let img { cache.setObject(img, forKey: key, cost: Int(img.size.width * img.size.height * 4 * img.scale * img.scale)) }
        return img
    }
}
