import SwiftUI

struct MiniPlayer: View {
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: Navigator
    @Environment(\.palette) private var p

    private var sub: String {
        if !player.error.isEmpty { return "Błąd odtwarzania" }
        if player.isLoading { return "Wczytuję…" }
        if player.station == nil { return player.artist }
        return player.isPlaying ? "Odtwarzanie" : "Wstrzymano"
    }

    var body: some View {
        if !player.isEmpty {
            let tint = player.station == nil ? Color.ytRed : p.primary
            HStack(spacing: 4) {
                Button { nav.showPlayer = true } label: {
                    HStack(spacing: 10) {
                        if let s = player.station { StationAvatar(station: s, size: 42, active: player.isPlaying) } else { Thumb(url: player.artURL, size: 42) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(player.title).font(.system(size: 14, weight: .bold)).foregroundColor(p.text).lineLimit(1)
                            Text(sub).font(.system(size: 12)).foregroundColor(player.error.isEmpty ? p.secondary : p.error).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Otwiera duży odtwarzacz")
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").foregroundColor(.white).frame(width: 42, height: 42).background(Circle().fill(tint))
                }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "Wstrzymaj" : "Odtwarzaj")
                if player.isTrack { IconButton(icon: "forward.end.fill", label: "Następny", tint: p.text) { player.next() } }
                IconButton(icon: "xmark", label: "Zamknij", size: 15, tint: p.secondary) { player.stop() }
            }
            .padding(.leading, 10).padding(.trailing, 2).padding(.vertical, 8).card(20).padding(.vertical, 8)
            .background(p.background.opacity(0.001))
        }
    }
}

struct PlayerScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine

    var body: some View {
        Group {
            if store.winampSkin { WinampPlayer(clock: player.clock) } else { ClassicPlayer(clock: player.clock) }
        }
        .preferredColorScheme(.dark)
    }
}

private struct ClassicPlayer: View {
    @EnvironmentObject private var player: PlayerEngine
    @ObservedObject var clock: PlaybackClock
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p
    @State private var drag: Double?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Teraz gra").font(.system(size: 15, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                HStack {
                    IconButton(icon: "chevron.down", label: "Zamknij odtwarzacz", size: 22, tint: .white) { dismiss() }
                    Spacer()
                }
            }.padding(.horizontal, 6)
            if player.isEmpty {
                Text("Nic nie gra. Wybierz utwór lub stację.").foregroundColor(.white.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        cover
                        Text(player.title).font(.system(size: 22, weight: .heavy)).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(2).padding(.top, 22)
                        Text(player.artist).font(.system(size: 15)).foregroundColor(.white.opacity(0.7)).lineLimit(1).padding(.top, 4)
                        if !player.error.isEmpty {
                            Text("Błąd odtwarzania: \(player.error)").font(.system(size: 13)).foregroundColor(p.error).multilineTextAlignment(.center).padding(.top, 6)
                        }
                        progress.padding(.top, 14)
                        controls.padding(.top, 10)
                        if player.queue.count > 1 { queue.padding(.top, 22) }
                    }.padding(.horizontal, 24).padding(.bottom, 24).frame(maxWidth: 560)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.gradient.ignoresSafeArea())
    }

    private var cover: some View {
        Color.white.opacity(0.08).aspectRatio(1, contentMode: .fit)
            .overlay(RemoteImage(url: ImageLoader.large(player.artURL), mode: player.station == nil ? .fill : .fit) {
                Image(systemName: "music.note").font(.system(size: 90)).foregroundColor(.white.opacity(0.5))
            })
            .clipShape(RoundedRectangle(cornerRadius: 24)).padding(.top, 8).accessibilityHidden(true)
    }

    @ViewBuilder private var progress: some View {
        if player.station != nil || clock.duration <= 0 {
            Text("NA ŻYWO").font(.system(size: 12, weight: .bold)).kerning(1).foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(p.primary.opacity(0.25)))
        } else {
            let shown = min(drag ?? clock.position, clock.duration)
            Slider(value: Binding(get: { shown }, set: { drag = $0 }), in: 0...clock.duration) { editing in
                if !editing, let d = drag { player.seek(d); drag = nil }
            }
            .tint(p.primary).accessibilityLabel("Pozycja utworu").accessibilityValue(formatTime(shown))
            HStack {
                Text(formatTime(shown))
                Spacer()
                Text(formatTime(clock.duration))
            }.font(.system(size: 12).monospacedDigit()).foregroundColor(.white.opacity(0.7))
        }
    }

    private var controls: some View {
        let yt = player.isTrack
        let dim = Color.white.opacity(0.2)
        return HStack {
            IconButton(icon: "shuffle", label: "Losowo", size: 20, tint: !yt ? dim : player.shuffle ? p.primary : .white.opacity(0.6)) { player.toggleShuffle() }.disabled(!yt)
            Spacer()
            IconButton(icon: "backward.end.fill", label: "Poprzedni", size: 28, tint: yt ? .white : dim) { player.previous() }.disabled(!yt)
            Spacer()
            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(p.primary)
                    if player.isLoading { ProgressView().tint(.white) } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 28)).foregroundColor(.white)
                    }
                }.frame(width: 68, height: 68)
            }.buttonStyle(.plain).accessibilityLabel(player.isPlaying ? "Wstrzymaj" : "Odtwarzaj")
            Spacer()
            IconButton(icon: "forward.end.fill", label: "Następny", size: 28, tint: yt ? .white : dim) { player.next() }.disabled(!yt)
            Spacer()
            IconButton(icon: player.repeatMode == .one ? "repeat.1" : "repeat", label: "Powtarzanie", size: 20,
                       tint: !yt ? dim : player.repeatMode != .off ? p.primary : .white.opacity(0.6)) { player.cycleRepeat() }.disabled(!yt)
        }
    }

    private var queue: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text("Kolejka · \(player.queue.count)").font(.system(size: 16, weight: .bold)).foregroundColor(.white).padding(.bottom, 6)
            ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, q in
                let current = i == player.index
                Button { player.jump(to: i) } label: {
                    HStack(spacing: 10) {
                        Thumb(url: q.track.thumb, size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(q.track.title).font(.system(size: 14, weight: .semibold)).foregroundColor(current ? p.primary : .white).lineLimit(1)
                            Text(q.track.artist).font(.system(size: 12)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12).fill(current ? p.primary.opacity(0.18) : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
