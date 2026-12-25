import Foundation

struct Station: Codable, Hashable {
    var name: String
    var url: String
    var logo: String = ""
}

struct Track: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    var thumb: String
    var durationSec: Int
}

struct Playlist: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var tracks: [Track]
}

/// Gotowa playlista z YouTube Music znaleziona w wyszukiwarce.
struct PlaylistHit: Hashable, Identifiable {
    var id: String
    var name: String
    var thumb: String
    var by: String
}

enum Route: Hashable {
    case radio, ytMusic, about, theme
    case history
    case playlist(String)
    case remotePlaylist(PlaylistHit)
}

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func formatTime(_ seconds: Double) -> String {
    let s = seconds.isFinite ? max(0, Int(seconds)) : 0
    return String(format: "%d:%02d", s / 60, s % 60)
}

func trackCount(_ n: Int) -> String {
    switch n {
    case 0: return "Pusta"
    case 1: return "1 utwór"
    default: return "\(n) utw."
    }
}
