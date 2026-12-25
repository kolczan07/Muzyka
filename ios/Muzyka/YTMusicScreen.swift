import SwiftUI

struct Thumb: View {
    let url: String
    let size: CGFloat
    var body: some View {
        RemoteImage(url: url) {
            Color.ytRed.opacity(0.14).overlay(Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundColor(.ytRed))
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
    }
}

struct TrackRow: View {
    @Environment(\.palette) private var p
    let track: Track
    let current: Bool
    let actionIcon: String
    let actionLabel: String
    var selecting = false
    var selected = false
    let onPlay: () -> Void
    let onAction: () -> Void
    var onLongPress: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                if selecting { Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundColor(selected ? .ytRed : p.secondary) }
                Thumb(url: track.thumb, size: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).font(.system(size: 15, weight: .semibold)).foregroundColor(p.text).lineLimit(1)
                    Text(track.artist + (track.durationSec > 0 ? "  ·  \(formatTime(Double(track.durationSec)))" : ""))
                        .font(.system(size: 12)).foregroundColor(current ? .ytRed : p.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onPlay)
            .onLongPressGesture { onLongPress?() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            if !selecting { IconButton(icon: actionIcon, label: actionLabel, tint: p.secondary, action: onAction) }
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 7)
        .background(selected ? Color.ytRed.opacity(0.18) : current ? Color.ytRed.opacity(0.1) : .clear)
        .overlay(alignment: .bottom) { p.outline.frame(height: 1).padding(.leading, 70) }
    }
}

/// Utwory czekające na wybór playlisty.
struct AddRequest: Identifiable {
    let id = UUID()
    let tracks: [Track]
}

struct AddToPlaylistSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p
    let tracks: [Track]
    var onDone: () -> Void = {}
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section(tracks.count == 1 ? tracks[0].title : "Wybrane utwory: \(tracks.count)") {
                    Button { naming = true } label: { Label("Nowa playlista", systemImage: "plus") }
                    ForEach(store.playlists) { pl in
                        Button { store.add(tracks, to: pl.id); finish() } label: {
                            HStack {
                                Text(pl.name).foregroundColor(p.text)
                                Spacer()
                                if tracks.allSatisfy({ t in pl.tracks.contains { $0.id == t.id } }) { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }.listRowBackground(p.surface)
            }
            .scrollContentBackground(.hidden).background(p.background)
            .navigationTitle("Dodaj do playlisty").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } } }
            .alert("Nowa playlista", isPresented: $naming) {
                TextField("Nazwa", text: $name)
                Button("Utwórz") {
                    guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    store.createPlaylist(name, tracks: tracks)
                    finish()
                }
                Button("Anuluj", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func finish() { onDone(); dismiss() }
}

struct YTMusicScreen: View {
    enum Tab { case forYou, playlists, search }
    enum Mode { case songs, playlists }

    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: Navigator
    @Environment(\.palette) private var p
    @State private var tab: Tab?
    @State private var query = ""
    @State private var mode = Mode.songs
    @State private var songs: [Track] = []
    @State private var hits: [PlaylistHit] = []
    @State private var status = "Wpisz wykonawcę lub tytuł i wyszukaj."
    @State private var searching: Task<Void, Never>?
    @State private var selected = Set<String>()
    @State private var adding: AddRequest?
    @State private var naming = false
    @State private var name = ""

    /// Gdy są playlisty, to one są widokiem głównym; bez nich propozycje, a na świeżej instalacji wyszukiwarka.
    private var active: Tab { tab ?? (!store.playlists.isEmpty ? .playlists : !store.history.isEmpty ? .forYou : .search) }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Chip(text: "Dla Ciebie", icon: "sparkles", selected: active == .forYou, tint: .ytRed) { tab = .forYou; selected = [] }
                Chip(text: "Playlisty", icon: "music.note.list", selected: active == .playlists, tint: .ytRed) { tab = .playlists; selected = [] }
                Chip(text: "Szukaj", icon: "magnifyingglass", selected: active == .search, tint: .ytRed) { tab = .search }
                Spacer(minLength: 0)
            }.padding(.top, 8)
            if player.isTrack, !player.error.isEmpty {
                Text(player.error).font(.system(size: 12)).foregroundColor(p.error).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
            }
            switch active {
            case .forYou: ForYouTab { adding = AddRequest(tracks: [$0]) }
            case .playlists: playlistsTab
            case .search: searchTab
            }
        }
        .onAppear { if tab == nil { tab = active } }
        .screen("YT Music")
        .sheet(item: $adding) { r in AddToPlaylistSheet(tracks: r.tracks) { selected = [] } }
        .alert("Nowa playlista", isPresented: $naming) {
            TextField("Nazwa", text: $name)
            Button("Utwórz") { if !name.trimmingCharacters(in: .whitespaces).isEmpty { store.createPlaylist(name) } }
            Button("Anuluj", role: .cancel) {}
        }
    }

    // MARK: playlisty

    private var playlistsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Pill(text: "Nowa playlista", icon: "plus", background: p.primary.opacity(0.16), foreground: p.primary) { name = ""; naming = true }
                LazyVStack(spacing: 0) {
                    listRow("Historia odtwarzania", trackCount(store.history.count), "clock.arrow.circlepath", p.primary) { nav.path.append(.history) }
                    ForEach(store.playlists) { pl in
                        listRow(pl.name, trackCount(pl.tracks.count), "music.note.list", .ytRed) { nav.path.append(.playlist(pl.id)) }
                    }
                }.card()
            }
        }
    }

    private func listRow(_ title: String, _ sub: String, _ icon: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundColor(tint).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(p.text).lineLimit(1)
                    Text(sub).font(.system(size: 12)).foregroundColor(p.secondary)
                }
                Spacer(minLength: 0)
            }.padding(12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { p.outline.frame(height: 1).padding(.leading, 64) }
    }

    // MARK: wyszukiwarka

    @ViewBuilder private var searchTab: some View {
        SearchField(text: $query, placeholder: mode == .songs ? "Szukaj utworów, np. Dżem, Coldplay" : "Nazwa albo link do playlisty") { search() }
        HStack(spacing: 8) {
            Chip(text: "Utwory", selected: mode == .songs, tint: .ytRed, outlined: true) { switchMode(.songs) }
            Chip(text: "Playlisty", selected: mode == .playlists, tint: .ytRed, outlined: true) { switchMode(.playlists) }
            Spacer()
        }
        if !status.isEmpty { SubText(status) }
        if mode == .songs {
            if !selected.isEmpty { selectionBar }
            if !songs.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { i, t in
                            TrackRow(track: t, current: player.isTrack && player.current?.track.id == t.id, actionIcon: "plus", actionLabel: "Dodaj do playlisty",
                                     selecting: !selected.isEmpty, selected: selected.contains(t.id),
                                     onPlay: { selected.isEmpty ? player.playPicked(songs, at: i) : flip(t.id) },
                                     onAction: { adding = AddRequest(tracks: [t]) }, onLongPress: { selected.insert(t.id) })
                        }
                    }.card()
                }.scrollDismissesKeyboard(.immediately)
            }
        } else if !hits.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(hits) { h in
                        Button { nav.path.append(.remotePlaylist(h)) } label: {
                            HStack(spacing: 12) {
                                Thumb(url: h.thumb, size: 46)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(h.name).font(.system(size: 15, weight: .semibold)).foregroundColor(p.text).lineLimit(2).multilineTextAlignment(.leading)
                                    if !h.by.isEmpty { Text(h.by).font(.system(size: 12)).foregroundColor(p.secondary).lineLimit(1) }
                                }
                                Spacer(minLength: 0)
                            }.padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { p.outline.frame(height: 1).padding(.leading, 70) }
                    }
                }.card()
            }.scrollDismissesKeyboard(.immediately)
        }
    }

    private var selectionBar: some View {
        let picked = songs.filter { selected.contains($0.id) }
        return VStack(spacing: 8) {
            HStack {
                Text("Zaznaczono: \(picked.count)").font(.system(size: 14, weight: .semibold)).foregroundColor(p.text)
                Spacer()
                IconButton(icon: "xmark", label: "Anuluj zaznaczenie", size: 14, tint: p.secondary) { selected = [] }
            }.frame(height: 24)
            HStack {
                Button("Wszystkie") { selected = Set(songs.map(\.id)) }
                Spacer()
                Button("Do kolejki") {
                    let queued = player.enqueue(picked)
                    status = queued ? "Dodano do kolejki: \(picked.count)" : ""
                    selected = []
                }
                Spacer()
                Button("Do playlisty") { adding = AddRequest(tracks: picked) }
            }.font(.system(size: 14, weight: .medium))
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color.ytRed.opacity(0.12)))
    }

    private func flip(_ id: String) { if selected.remove(id) == nil { selected.insert(id) } }

    private func switchMode(_ m: Mode) {
        guard mode != m else { return }
        mode = m
        selected = []
        status = m == .playlists && hits.isEmpty ? "Wpisz nazwę (np. „disco polo hity”) albo wklej link do playlisty z YouTube." : ""
        if !query.isEmpty { search() }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        // wklejony link do playlisty: otwieramy ją od razu
        if q.hasPrefix("http"), let id = URLComponents(string: q)?.queryItems?.first(where: { $0.name == "list" })?.value {
            nav.path.append(.remotePlaylist(PlaylistHit(id: id, name: "Playlista z linku", thumb: "", by: "")))
            return
        }
        searching?.cancel()
        selected = []
        status = "Szukam…"
        let m = mode
        searching = Task {
            do {
                let found: Int
                if m == .songs {
                    let r = try await YouTubeMusic.shared.search(q).uniqued()
                    if Task.isCancelled { return }
                    songs = r
                    found = r.count
                } else {
                    let r = try await YouTubeMusic.shared.searchPlaylists(q).uniqued()
                    if Task.isCancelled { return }
                    hits = r
                    found = r.count
                }
                status = found == 0 ? "Nic nie znaleziono." : ""
            } catch {
                if Task.isCancelled { return }
                status = "Błąd wyszukiwania: \(error.localizedDescription)"
            }
        }
    }
}

/// Własna playlista, a gdy `id` jest nil, historia odtwarzania.
struct PlaylistScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss
    let id: String?
    @State private var confirm = false

    var body: some View {
        let list = id.map { store.playlist($0) }
        let name = id == nil ? "Historia odtwarzania" : list??.name ?? ""
        let tracks = id == nil ? store.history : list??.tracks ?? []
        VStack(alignment: .leading, spacing: 8) {
            if tracks.isEmpty {
                SubText(id == nil ? "Historia jest pusta. Zagraj coś, a pojawi się tutaj." : "Playlista jest pusta. W zakładce Szukaj dotknij „+” przy utworze, żeby ją uzupełnić.")
            } else {
                Pill(text: "Odtwarzaj wszystko", icon: "play.fill", background: .ytRed) { player.play(tracks) }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                            TrackRow(track: t, current: player.isTrack && player.current?.track.id == t.id, actionIcon: "trash",
                                     actionLabel: id == nil ? "Usuń z historii" : "Usuń z playlisty", onPlay: { player.play(tracks, at: i) },
                                     onAction: { if let id { store.remove(t, from: id) } else { store.removeFromHistory(t.id) } })
                        }
                    }.card()
                }
            }
        }
        .padding(.top, 10)
        .screen(name)
        .toolbar {
            Button { confirm = true } label: { Image(systemName: "trash") }.accessibilityLabel(id == nil ? "Wyczyść historię" : "Usuń playlistę")
        }
        .alert(id == nil ? "Wyczyścić historię?" : "Usunąć playlistę?", isPresented: $confirm) {
            Button(id == nil ? "Wyczyść" : "Usuń", role: .destructive) {
                if let id { dismiss(); store.deletePlaylist(id) } else { store.clearHistory() }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text(id == nil ? "Lista ostatnio odtwarzanych utworów zostanie usunięta z tego telefonu." : "„\(name)” zostanie usunięta z tego telefonu.")
        }
    }
}

/// Gotowa playlista z YouTube Music.
struct RemotePlaylistScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.palette) private var p
    let hit: PlaylistHit
    @State private var tracks: [Track] = []
    @State private var status = "Wczytuję playlistę…"
    @State private var saved = false
    @State private var adding: AddRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !status.isEmpty { SubText(status) }
            if !tracks.isEmpty {
                HStack {
                    Pill(text: "Odtwarzaj", icon: "play.fill", background: .ytRed) { player.play(tracks) }
                    Pill(text: saved ? "Zapisano" : "Zapisz jako moją", icon: saved ? "checkmark" : "plus", background: p.primary.opacity(0.16), foreground: p.primary) {
                        store.createPlaylist(hit.name.isEmpty ? "Playlista" : hit.name, tracks: tracks)
                        saved = true
                    }.disabled(saved)
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                            TrackRow(track: t, current: player.isTrack && player.current?.track.id == t.id, actionIcon: "plus", actionLabel: "Dodaj do playlisty",
                                     onPlay: { player.play(tracks, at: i) }, onAction: { adding = AddRequest(tracks: [t]) })
                        }
                    }.card()
                }
            }
        }
        .padding(.top, 10)
        .screen(hit.name)
        .sheet(item: $adding) { AddToPlaylistSheet(tracks: $0.tracks) }
        .task {
            guard tracks.isEmpty else { return }
            do {
                tracks = try await YouTubeMusic.shared.playlistTracks(hit.id)
                status = tracks.isEmpty ? "Playlista jest pusta albo nie udało się jej wczytać." : ""
            } catch {
                if !Task.isCancelled { status = "Nie udało się wczytać playlisty: \(error.localizedDescription)" }
            }
        }
    }
}
