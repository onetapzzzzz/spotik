import Foundation

/// One track as the UI needs it, built from go-librespot or the Spotify Web API.
struct Track: Identifiable, Hashable {
    var id: String { uri }
    let uri: String
    let name: String
    let artists: String
    let album: String
    let cover: URL?
    let durationMs: Int

    /// Spotify serves covers in several sizes; the id prefix selects it (1e02 = 300px, b273 = 640px).
    var largeCover: URL? {
        guard let cover else { return nil }
        return URL(string: cover.absoluteString.replacingOccurrences(of: "ab67616d00001e02", with: "ab67616d0000b273")
            .replacingOccurrences(of: "ab67616d00004851", with: "ab67616d0000b273"))
    }
}

struct LibrespotTrack: Decodable {
    let uri: String
    let name: String
    let artist_names: [String]
    let album_name: String
    let album_cover_url: String?
    let duration: Int
    let position: Int?
    let codec: String?
    let bitrate: Int?
    let format: String?

    var track: Track {
        Track(uri: uri, name: name, artists: artist_names.joined(separator: ", "), album: album_name,
              cover: album_cover_url.flatMap(URL.init), durationMs: duration)
    }
}

struct PlayerStatus: Decodable {
    let paused: Bool
    let stopped: Bool
    let buffering: Bool
    let shuffle_context: Bool
    let repeat_context: Bool
    let repeat_track: Bool
    let volume: Int?
    let volume_steps: Int?
    let username: String?
    let context_uri: String?
    let device_name: String?
    let track: LibrespotTrack?
    let next_track: LibrespotTrack?
}

struct Playlist: Decodable, Identifiable, Hashable {
    var id: String { uri }
    let uri: String
    let name: String
    let image_url: String?
    let length: Int?
    let owner_username: String?

    /// Spotify user ids are opaque hashes; show something readable.
    var ownerName: String {
        guard let o = owner_username, !o.isEmpty else { return "" }
        return o.count > 16 && o.allSatisfy({ $0.isLetter || $0.isNumber }) ? "Вы" : o
    }
}

struct PlaylistPage: Decodable {
    let items: [Playlist]
    let total: Int
}

struct ContextTracks: Decodable {
    struct Entry: Decodable {
        let uri: String
        let track: LibrespotTrack?
    }
    let ready: Bool
    let cached: Int
    let length: Int
    let tracks: [Entry]
}

struct SearchResponse: Decodable {
    struct Image: Decodable { let url: String }
    struct Artist: Decodable { let name: String }
    struct Album: Decodable { let name: String; let images: [Image] }
    struct Item: Decodable {
        let uri: String
        let name: String
        let artists: [Artist]
        let album: Album
        let duration_ms: Int
    }
    struct Tracks: Decodable { let items: [Item] }
    let tracks: Tracks

    var result: [Track] {
        tracks.items.map {
            Track(uri: $0.uri, name: $0.name, artists: $0.artists.map(\.name).joined(separator: ", "),
                  album: $0.album.name, cover: ($0.album.images.dropFirst().first ?? $0.album.images.first).flatMap { URL(string: $0.url) },
                  durationMs: $0.duration_ms)
        }
    }
}
