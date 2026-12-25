import Foundation

/// Ustawienia, ulubione, playlisty i historia. Wszystko lokalnie w telefonie, bez logowania.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    private static let historyMax = 100
    private let defaults: UserDefaults

    @Published var favorites: [Station] { didSet { save(favorites, "fav") } }
    @Published private(set) var playlists: [Playlist] { didSet { save(playlists, "playlists") } }
    @Published private(set) var history: [Track] { didSet { save(history, "history") } }
    /// Utwory włączone świadomie (nie przez autoodtwarzanie): na nich opierają się propozycje.
    private(set) var picks: [Track] { didSet { save(picks, "picks") } }
    @Published var oled: Bool { didSet { defaults.set(oled, forKey: "oled") } }
    @Published var winampSkin: Bool { didSet { defaults.set(winampSkin, forKey: "winamp") } }
    @Published var autoplay: Bool { didSet { defaults.set(autoplay, forKey: "autoplay") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func load<T: Decodable>(_ key: String) -> [T] {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([T].self, from: $0) } ?? []
        }
        favorites = load("fav")
        playlists = load("playlists")
        history = load("history")
        picks = load("picks")
        oled = defaults.bool(forKey: "oled")
        winampSkin = defaults.bool(forKey: "winamp")
        autoplay = defaults.object(forKey: "autoplay") as? Bool ?? true
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    func isFavorite(_ s: Station) -> Bool { favorites.contains { $0.url == s.url } }

    func toggleFavorite(_ s: Station) {
        if isFavorite(s) { favorites.removeAll { $0.url == s.url } } else { favorites.append(s) }
    }

    func playlist(_ id: String) -> Playlist? { playlists.first { $0.id == id } }

    @discardableResult
    func createPlaylist(_ name: String, tracks: [Track] = []) -> String {
        let p = Playlist(id: UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces), tracks: [])
        playlists.append(p)
        add(tracks, to: p.id)
        return p.id
    }

    func add(_ tracks: [Track], to id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        var known = Set(playlists[i].tracks.map(\.id))
        let fresh = tracks.filter { known.insert($0.id).inserted }
        if !fresh.isEmpty { playlists[i].tracks += fresh }
    }

    func remove(_ track: Track, from id: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].tracks.removeAll { $0.id == track.id }
    }

    func deletePlaylist(_ id: String) { playlists.removeAll { $0.id == id } }

    func played(_ t: Track, auto: Bool) {
        history = Array(([t] + history.filter { $0.id != t.id }).prefix(Self.historyMax))
        if !auto { picks = Array(([t] + picks.filter { $0.id != t.id }).prefix(Self.historyMax)) }
    }

    func removeFromHistory(_ id: String) {
        history.removeAll { $0.id == id }
        picks.removeAll { $0.id == id }
    }

    func clearHistory() {
        history = []
        picks = []
    }
}
