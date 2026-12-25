import SwiftUI

enum Recommender {
    /// Do czterech wykonawców, których słuchasz najczęściej; każdy z ostatnio wybranym utworem.
    static func seeds(picks: [Track], history: [Track]) -> [Track] {
        let all = (picks + history).uniqued().filter { !$0.artist.trimmingCharacters(in: .whitespaces).isEmpty }
        let count = Dictionary(grouping: all) { $0.artist.lowercased() }.mapValues(\.count)
        var seen = Set<String>()
        let firsts = all.filter { seen.insert($0.artist.lowercased()).inserted }
        return Array(firsts.enumerated().sorted { a, b in
            let x = count[a.element.artist.lowercased()] ?? 0, y = count[b.element.artist.lowercased()] ?? 0
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element).prefix(4))
    }

    /// Przeplata listy, pomijając powtórki i utwory już znane.
    static func interleave(_ parts: [[Track]], known: Set<String>) -> [Track] {
        let longest = parts.map(\.count).max() ?? 0
        let mixed = (0..<longest).flatMap { i in parts.compactMap { $0.indices.contains(i) ? $0[i] : nil } }
        return Array(mixed.uniqued().filter { !known.contains($0.id) }.prefix(20))
    }

    static func recommend(from seeds: [Track], known: Set<String>) async -> [Track] {
        let parts = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (i, s) in seeds.enumerated() {
                group.addTask { (i, (try? await YouTubeMusic.shared.related(s.id)) ?? []) }
            }
            var out = [[Track]](repeating: [], count: seeds.count)
            for await (i, l) in group { out[i] = l }
            return out
        }
        return interleave(parts, known: known)
    }
}

/// Propozycje pamiętane przez pół godziny, żeby przełączanie zakładek nie pobierało ich od nowa.
@MainActor
private enum ForYouCache {
    static var tracks: [Track] = []
    static var time = Date.distantPast
    static var isFresh: Bool { !tracks.isEmpty && Date().timeIntervalSince(time) < 1800 }
}

struct ForYouTab: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.palette) private var p
    let onAdd: (Track) -> Void
    @State private var seeds: [Track] = []
    @State private var tracks: [Track] = []
    @State private var loading = false
    @State private var mixLoading: String?
    @State private var message = ""

    var body: some View {
        VStack(spacing: 8) {
            ScrollView {
                if seeds.isEmpty {
                    SubText("Zagraj kilka utworów z zakładki Szukaj albo ze swoich playlist, a pojawią się tu miksy i propozycje.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        title("Miksy dla Ciebie")
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(seeds) { s in mixCard(s) }
                        }
                        HStack {
                            title("Może Ci się spodobać")
                            Spacer()
                            IconButton(icon: "arrow.clockwise", label: "Odśwież propozycje", tint: p.secondary) {
                                if !loading { Task { await load(refresh: true) } }
                            }
                        }
                        if loading { SubText("Szukam propozycji…") }
                        if !message.isEmpty { SubText(message) }
                        if !tracks.isEmpty {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                                    TrackRow(track: t, current: player.isTrack && player.current?.track.id == t.id, actionIcon: "plus", actionLabel: "Dodaj do playlisty",
                                             onPlay: { player.playPicked(tracks, at: i) }, onAction: { onAdd(t) })
                                }
                            }.card()
                        }
                    }
                }
            }
            Toggle(isOn: $store.autoplay) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Autoodtwarzanie").font(.system(size: 14, weight: .semibold)).foregroundColor(p.text)
                    Text("Po końcu kolejki graj podobne").font(.system(size: 12)).foregroundColor(p.secondary)
                }
            }
            .tint(.ytRed).padding(.horizontal, 14).padding(.vertical, 8).card().padding(.bottom, player.isEmpty ? 10 : 0)
        }
        // lista miksów liczona przy wejściu na zakładkę, żeby nie przeskakiwała pod palcem
        .task(id: store.history.isEmpty) {
            seeds = Recommender.seeds(picks: store.picks, history: store.history)
            await load(refresh: false)
        }
    }

    private func title(_ t: String) -> some View { Text(t).font(.system(size: 15, weight: .semibold)).foregroundColor(p.text) }

    private func mixCard(_ s: Track) -> some View {
        Button { playMix(s) } label: {
            HStack(spacing: 8) {
                Thumb(url: s.thumb, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mix: \(s.artist)").font(.system(size: 13, weight: .semibold)).foregroundColor(p.text).lineLimit(2).multilineTextAlignment(.leading)
                    if mixLoading == s.id { Text("Wczytuję…").font(.system(size: 11)).foregroundColor(.ytRed) }
                }
                Spacer(minLength: 0)
            }.padding(8).frame(maxHeight: .infinity).card()
        }.buttonStyle(.plain)
    }

    private func playMix(_ seed: Track) {
        guard mixLoading == nil else { return }
        mixLoading = seed.id
        message = ""
        Task {
            do { player.play([seed] + (try await YouTubeMusic.shared.related(seed.id)), restAuto: true) } catch {
                message = "Nie udało się wczytać miksu: \(error.localizedDescription)"
            }
            mixLoading = nil
        }
    }

    private func load(refresh: Bool) async {
        guard !seeds.isEmpty else { tracks = []; return }
        if !refresh, ForYouCache.isFresh { tracks = ForYouCache.tracks; return }
        loading = true
        message = ""
        defer { loading = false }
        let picks = store.picks.isEmpty ? store.history : store.picks
        // po „Odśwież” bierzemy losowe z ostatnio słuchanych, żeby pojawiło się coś innego
        let from = Array((refresh ? picks.prefix(30).shuffled() : seeds).prefix(3))
        let known = Set((store.history + picks + store.playlists.flatMap(\.tracks)).map(\.id))
        let r = await Recommender.recommend(from: from, known: known)
        if Task.isCancelled { return }
        if r.isEmpty {
            message = "Nie udało się pobrać propozycji. Sprawdź internet i spróbuj odświeżyć."
        } else {
            tracks = r
            ForYouCache.tracks = r
            ForYouCache.time = Date()
        }
    }
}
