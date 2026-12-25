import SwiftUI

struct RadioScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.palette) private var p
    @State private var searchTab = false
    @State private var query = ""
    @State private var onlyPoland = true
    @State private var results: [Station] = []
    @State private var status = ""
    @State private var favStatus = ""
    @State private var searchRun = 0

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Chip(text: "Ulubione", icon: "star.fill", selected: !searchTab, tint: p.primary) { searchTab = false }
                Chip(text: "Szukaj", icon: "magnifyingglass", selected: searchTab, tint: p.primary) { searchTab = true }
                Spacer()
            }.padding(.top, 8)
            if searchTab {
                HStack(spacing: 8) {
                    SearchField(text: $query, placeholder: "np. Eska, RMF, Zet") { searchRun += 1 }
                    Chip(text: "Polska", selected: onlyPoland, tint: p.primary, outlined: true) { onlyPoland.toggle(); searchRun += 1 }
                        .accessibilityLabel("Tylko Polska")
                }
                if !status.isEmpty { SubText(status) }
                if !results.isEmpty { list(results) }
            } else {
                if !favStatus.isEmpty { SubText(favStatus) }
                if store.favorites.isEmpty {
                    SubText("Brak ulubionych. Dotknij gwiazdki przy stacji w zakładce Szukaj, żeby dodać.")
                } else {
                    list(store.favorites)
                }
            }
        }
        .screen("Radio internetowe")
        .toolbar {
            if !searchTab, !store.favorites.isEmpty {
                Button { Task { await refreshFavorites() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Odśwież adresy i loga stacji")
            }
        }
        .task(id: searchRun) { await search() }
    }

    private func list(_ stations: [Station]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(stations, id: \.url) { s in
                    StationRow(station: s, current: player.station?.url == s.url, favorite: store.isFavorite(s),
                               onPlay: { player.play(s) }, onFavorite: { store.toggleFavorite(s) })
                }
            }.card()
        }.scrollDismissesKeyboard(.immediately)
    }

    private func search() async {
        status = "Szukam…"
        let r = await RadioBrowser.search(query, onlyPoland: onlyPoland)
        if Task.isCancelled { return }
        var seen = Set<String>()
        results = (r ?? []).filter { seen.insert($0.url).inserted }
        status = r == nil ? "Brak połączenia z bazą stacji." : results.isEmpty ? "Nic nie znaleziono." : ""
    }

    /// Ulubione trzymają adres z chwili dodania, więc odświeżamy go z bazy po nazwie stacji.
    private func refreshFavorites() async {
        favStatus = "Odświeżam ulubione…"
        var addresses = 0, logos = 0
        for old in store.favorites {
            guard let found = await RadioBrowser.search(old.name, onlyPoland: false)?.first(where: { $0.name.lowercased() == old.name.lowercased() }),
                  let i = store.favorites.firstIndex(of: old) else { continue }
            if found.url != old.url, !store.isFavorite(found) { store.favorites[i] = found; addresses += 1 }
            else if old.logo.isEmpty, !found.logo.isEmpty { store.favorites[i].logo = found.logo; logos += 1 }
        }
        favStatus = addresses + logos == 0 ? "Adresy są aktualne." : "Zaktualizowano adresy: \(addresses), pobrano loga: \(logos)"
    }
}

struct StationAvatar: View {
    @Environment(\.palette) private var p
    let station: Station
    let size: CGFloat
    let active: Bool
    private static let colors: [UInt32] = [0x2563EB, 0x0D9488, 0xD97706, 0xDB2777, 0x7C3AED, 0x16A34A]

    var body: some View {
        let sum = station.name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        let tint = Color(hex: Self.colors[sum % Self.colors.count])
        RemoteImage(url: station.logo, mode: .fit) {
            ZStack {
                tint.opacity(0.2)
                if active { Image(systemName: "waveform").foregroundColor(tint) } else {
                    Text(station.name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?").fontWeight(.bold).foregroundColor(tint)
                }
            }.padding(-5)
        }
        .padding(5).frame(width: size, height: size)
        .background(station.logo.isEmpty ? Color.clear : .white)
        .clipShape(Circle()).overlay(Circle().stroke(p.outline))
        .accessibilityHidden(true)
    }
}

private struct StationRow: View {
    @Environment(\.palette) private var p
    let station: Station
    let current: Bool
    let favorite: Bool
    let onPlay: () -> Void
    let onFavorite: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    StationAvatar(station: station, size: 40, active: current)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(station.name).font(.system(size: 15, weight: .semibold)).foregroundColor(p.text).lineLimit(1)
                        if current { Text("Teraz gra").font(.system(size: 12)).foregroundColor(p.primary) }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            IconButton(icon: favorite ? "star.fill" : "star", label: favorite ? "Usuń z ulubionych" : "Dodaj do ulubionych",
                       tint: favorite ? p.primary : p.secondary, action: onFavorite)
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 7)
        .background(current ? p.primary.opacity(0.1) : .clear)
        .overlay(alignment: .bottom) { p.outline.frame(height: 1).padding(.leading, 64) }
    }
}
