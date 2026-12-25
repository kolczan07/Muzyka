import AVFoundation
import MediaPlayer
import SwiftUI

/// Paleta w stylu klasycznego odtwarzacza z lat 90.
enum Wa {
    static let desk = Color(hex: 0x05070D), face = Color(hex: 0x39405A), light = Color(hex: 0x7A84A6), dark = Color(hex: 0x12152A)
    static let bar1 = Color(hex: 0x4B5C98), bar2 = Color(hex: 0x1A2147), lcd = Color(hex: 0x22E000), lcdDim = Color(hex: 0x062406)
    static let selection = Color(hex: 0x0000C6), text = Color(hex: 0xD8DCEC)
    static func font(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .monospaced) }
    static func time(_ s: Double) -> String {
        let n = s.isFinite ? max(0, Int(s)) : 0
        return String(format: "%02d:%02d", min(99, n / 60), n % 60)
    }
}

/// Wypukła albo wklęsła ramka.
private struct Bevel: ViewModifier {
    let raised: Bool
    let face: Color
    func body(content: Content) -> some View {
        content.background(Canvas { ctx, s in
            let w = 1.5
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(face))
            let hi = raised ? Wa.light : Wa.dark, lo = raised ? Wa.dark : Wa.light
            ctx.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: w)), with: .color(hi))
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: s.height)), with: .color(hi))
            ctx.fill(Path(CGRect(x: 0, y: s.height - w, width: s.width, height: w)), with: .color(lo))
            ctx.fill(Path(CGRect(x: s.width - w, y: 0, width: w, height: s.height)), with: .color(lo))
        })
    }
}
private extension View {
    func bevel(_ raised: Bool = true, _ face: Color = Wa.face) -> some View { modifier(Bevel(raised: raised, face: face)) }
}

/// Głośność systemowa. iOS pozwala ją zmieniać tylko przez systemowy suwak, więc trzymamy go ukrytego.
@MainActor
private final class SystemVolume: ObservableObject {
    @Published var value = AVAudioSession.sharedInstance().outputVolume
    let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
    private var observer: NSKeyValueObservation?
    init() {
        observer = AVAudioSession.sharedInstance().observe(\.outputVolume, options: .new) { [weak self] _, change in
            guard let v = change.newValue else { return }
            Task { @MainActor in self?.value = v }
        }
    }
    func set(_ v: Float) {
        value = v
        view.subviews.compactMap { $0 as? UISlider }.first?.setValue(v, animated: false)
    }
}
private struct HiddenVolumeView: UIViewRepresentable {
    let view: MPVolumeView
    func makeUIView(context: Context) -> MPVolumeView { view }
    func updateUIView(_ v: MPVolumeView, context: Context) {}
}

struct WinampPlayer: View {
    @EnvironmentObject private var player: PlayerEngine
    @ObservedObject var clock: PlaybackClock
    @Environment(\.dismiss) private var dismiss
    @StateObject private var volume = SystemVolume()
    @State private var drag: Double?
    @State private var showRemaining = false

    private var live: Bool { player.station != nil || clock.duration <= 0 }
    private var position: Double { drag.map { $0 * clock.duration } ?? clock.position }

    private var timeText: String {
        if player.isEmpty || live { return "--:--" }
        return showRemaining ? "-" + Wa.time(clock.duration - position) : Wa.time(position)
    }

    private var line: String { [player.artist, player.title].filter { !$0.isEmpty }.joined(separator: " - ") }

    private var marquee: String {
        if player.isEmpty { return "*** NIC NIE GRA ***" }
        if !player.error.isEmpty { return "*** BŁĄD ODTWARZANIA ***" }
        return (player.isTrack ? "\(player.index + 1). " : "") + line + (live ? "" : " (\(Wa.time(clock.duration)))")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                window("WINAMP", onClose: { dismiss() }) { mainWindow }
                window("WINAMP PLAYLIST EDITOR", onClose: nil) { playlistWindow }
            }.padding(8).frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity)
        .background(Wa.desk.ignoresSafeArea())
        .background(HiddenVolumeView(view: volume.view).frame(width: 1, height: 1).opacity(0.01).accessibilityHidden(true))
    }

    private var mainWindow: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: player.isEmpty ? "stop.fill" : player.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 10)).foregroundColor(Wa.lcd).frame(width: 14)
                        SevenSegment(text: timeText).contentShape(Rectangle()).onTapGesture { showRemaining.toggle() }
                            .accessibilityElement().accessibilityLabel("Czas").accessibilityValue(timeText)
                    }.frame(height: 30)
                    Spectrum(active: player.isPlaying && !player.isLoading)
                }
                .padding(5).frame(maxWidth: .infinity).bevel(false, .black)
                VStack(spacing: 0) {
                    Marquee(text: marquee).padding(.horizontal, 4).frame(height: 22).bevel(false, .black)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) { lcd(player.station == nil ? "YT MUSIC" : "RADIO"); lcd(live ? "LIVE" : "STEREO") }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Text("VOL").font(Wa.font(9)).foregroundColor(Wa.text)
                        WaSlider(value: Double(volume.value), label: "Głośność", fill: LinearGradient(colors: [Wa.lcd, Color(hex: 0xE0E000), Color(hex: 0xE02000)], startPoint: .leading, endPoint: .trailing)) { volume.set(Float($0)) }
                    }
                }.frame(maxWidth: .infinity)
            }.frame(height: 88)
            WaSlider(value: live ? 0 : min(1, max(0, drag ?? clock.position / clock.duration)), label: "Pozycja utworu", enabled: !live && !player.isEmpty,
                     onEnd: { if let d = drag { player.seek(d * clock.duration); drag = nil } }) { drag = $0 }
            HStack(spacing: 3) {
                button("backward.end.fill", "Poprzedni", enabled: player.isTrack) { player.previous() }
                button("play.fill", "Odtwarzaj", active: player.isPlaying) { player.resume() }
                button("pause.fill", "Pauza") { player.pause() }
                button("stop.fill", "Stop") { player.pause(); player.seek(0) }
                button("forward.end.fill", "Następny", enabled: player.isTrack) { player.next() }
            }
            HStack(spacing: 3) {
                toggle("SHUFFLE", player.shuffle) { player.toggleShuffle() }
                toggle(player.repeatMode == .one ? "REPEAT 1" : "REPEAT", player.repeatMode != .off) { player.cycleRepeat() }
            }
        }
    }

    private var playlistWindow: some View {
        VStack(spacing: 4) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if player.isEmpty {
                        row("Lista jest pusta.", "", false) {}
                    } else if player.station != nil {
                        row("1. \(line)", "LIVE", true) {}
                    } else {
                        ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, q in
                            row("\(i + 1). \(q.track.artist) - \(q.track.title)", q.track.durationSec > 0 ? Wa.time(Double(q.track.durationSec)) : "", i == player.index) { player.jump(to: i) }
                        }
                    }
                }.padding(2)
            }.frame(height: 300).bevel(false, .black)
            HStack {
                Text(player.queue.isEmpty ? "0/1" : "\(player.index + 1)/\(player.queue.count)")
                Spacer()
                Text(live ? "--:--" : Wa.time(clock.duration))
            }.font(Wa.font(11)).foregroundColor(Wa.lcd).padding(.horizontal, 6).padding(.vertical, 3).bevel(false, .black)
        }
    }

    private func window<C: View>(_ title: String, onClose: (() -> Void)?, @ViewBuilder content: () -> C) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Stripes()
                Text(title).font(Wa.font(10)).kerning(1).foregroundColor(Wa.text).fixedSize()
                Stripes()
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(Wa.text).frame(width: 26, height: 20).bevel()
                    }.buttonStyle(.plain).accessibilityLabel("Zamknij")
                }
            }
            .padding(.horizontal, 2).frame(height: onClose == nil ? 18 : 24)
            .background(LinearGradient(colors: [Wa.bar1, Wa.bar2], startPoint: .leading, endPoint: .trailing))
            content()
        }.padding(4).bevel()
    }

    private func lcd(_ t: String) -> some View {
        Text(t).font(Wa.font(9)).foregroundColor(Wa.lcd).lineLimit(1).frame(maxWidth: .infinity).frame(height: 16).bevel(false, .black)
    }

    private func row(_ t: String, _ right: String, _ current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(t).lineLimit(1)
                Spacer(minLength: 4)
                Text(right)
            }
            .font(Wa.font(13)).foregroundColor(current ? .white : Wa.lcd).padding(.horizontal, 4).padding(.vertical, 4)
            .background(current ? Wa.selection : .clear).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func button(_ icon: String, _ label: String, enabled: Bool = true, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15)).foregroundColor(active ? Wa.lcd : Wa.text.opacity(enabled ? 1 : 0.3)).frame(maxWidth: .infinity).frame(height: 38)
        }.buttonStyle(WaPress(down: active)).disabled(!enabled).accessibilityLabel(label)
    }

    private func toggle(_ t: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(Wa.font(11)).foregroundColor(!player.isTrack ? Wa.text.opacity(0.3) : on ? Wa.lcd : Wa.text).frame(maxWidth: .infinity).frame(height: 30)
        }.buttonStyle(WaPress(down: on)).disabled(!player.isTrack).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct WaPress: ButtonStyle {
    let down: Bool
    func makeBody(configuration: Configuration) -> some View { configuration.label.bevel(!(down || configuration.isPressed)) }
}

private struct Stripes: View {
    var body: some View {
        Canvas { ctx, s in
            for y in stride(from: 5.0, to: s.height - 3, by: 3) {
                ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 1)), with: .color(Color(hex: 0x98A4D6).opacity(0.55)))
            }
        }
    }
}

/// Przewijany tytuł; krótki stoi w miejscu.
private struct Marquee: View {
    let text: String
    @State private var width: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            let scrolls = width > geo.size.width
            TimelineView(.animation(paused: !scrolls)) { tl in
                let span = width + 40
                let shift = scrolls ? (tl.date.timeIntervalSinceReferenceDate * 40).truncatingRemainder(dividingBy: span) : 0
                HStack(spacing: 40) {
                    label.background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { width = $0 } })
                    if scrolls { label }
                }.offset(x: -shift).frame(height: geo.size.height)
            }
        }.clipped().accessibilityElement().accessibilityLabel(text)
    }
    private var label: some View { Text(text).font(Wa.font(12)).foregroundColor(Wa.lcd).lineLimit(1).fixedSize() }
}

private struct WaSlider: View {
    let value: Double
    let label: String
    var enabled = true
    var fill: LinearGradient?
    var onEnd: () -> Void = {}
    let onChange: (Double) -> Void
    private let thumb: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let room = max(1, geo.size.width - thumb)
            ZStack(alignment: .leading) {
                Color.clear.frame(height: 8).bevel(false, Color(hex: 0x0A0C16))
                if let fill { fill.frame(width: max(0, (geo.size.width - 4) * value), height: 4).padding(.leading, 2) }
                Color.clear.frame(width: thumb, height: 20).bevel(true, Color(hex: enabled ? 0x8C94B4 : 0x4B5068)).offset(x: room * value)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { if enabled { onChange(min(1, max(0, ($0.location.x - thumb / 2) / room))) } }.onEnded { _ in if enabled { onEnd() } })
        }
        .frame(height: 26)
        .accessibilityElement().accessibilityLabel(label).accessibilityValue("\(Int(value * 100))%")
        .accessibilityAdjustableAction { d in
            guard enabled else { return }
            onChange(min(1, max(0, value + (d == .increment ? 0.05 : -0.05))))
            onEnd()
        }
    }
}

/// Czas w postaci siedmiosegmentowych cyfr.
private struct SevenSegment: View {
    let text: String
    private static let digits = ["abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"]
    var body: some View {
        Canvas { ctx, size in
            let h = size.height, digit = h * 0.52, colon = h * 0.26, gap = h * 0.14
            let total = text.reduce(0) { $0 + ($1 == ":" ? colon : digit) + gap }
            let k = min(1, size.width / max(1, total))
            let t = h * 0.13 * k
            var x: CGFloat = 0
            for ch in text {
                if ch == ":" {
                    for y in [0.33, 0.67] { ctx.fill(Path(ellipseIn: CGRect(x: x + colon * k / 2 - t * 0.6, y: h * y - t * 0.6, width: t * 1.2, height: t * 1.2)), with: .color(Wa.lcd)) }
                    x += (colon + gap) * k
                    continue
                }
                let lit = ch.wholeNumberValue.map { Self.digits[$0] } ?? (ch == "-" ? "g" : "")
                let l = x + t, r = x + digit * k - t, top = t, mid = h / 2, bottom = h - t, d = t * 0.6
                func segment(_ name: Character, _ a: CGPoint, _ b: CGPoint) {
                    var path = Path()
                    path.move(to: a)
                    path.addLine(to: b)
                    ctx.stroke(path, with: .color(lit.contains(name) ? Wa.lcd : Wa.lcdDim), style: StrokeStyle(lineWidth: t, lineCap: .square))
                }
                segment("a", CGPoint(x: l, y: top), CGPoint(x: r, y: top))
                segment("g", CGPoint(x: l, y: mid), CGPoint(x: r, y: mid))
                segment("d", CGPoint(x: l, y: bottom), CGPoint(x: r, y: bottom))
                segment("f", CGPoint(x: l, y: top + d), CGPoint(x: l, y: mid - d))
                segment("b", CGPoint(x: r, y: top + d), CGPoint(x: r, y: mid - d))
                segment("e", CGPoint(x: l, y: mid + d), CGPoint(x: l, y: bottom - d))
                segment("c", CGPoint(x: r, y: mid + d), CGPoint(x: r, y: bottom - d))
                x += (digit + gap) * k
            }
        }
    }
}

/// Widmo to animacja (aplikacja nie ma dostępu do surowego dźwięku), rusza się tylko podczas odtwarzania.
private struct Spectrum: View {
    let active: Bool
    private static let bars = 19
    @State private var levels = [Double](repeating: 0, count: bars)
    @State private var peaks = [Double](repeating: 0, count: bars)

    var body: some View {
        Canvas { ctx, size in
            let w = size.width / Double(Self.bars), seg = 3.0, step = 4.0
            let rows = max(1, Int(size.height / step))
            func block(_ i: Int, _ r: Int, _ c: Color) {
                ctx.fill(Path(CGRect(x: Double(i) * w, y: size.height - Double(r + 1) * step + 1, width: w - 1, height: seg)), with: .color(c))
            }
            for i in 0..<Self.bars {
                for r in 0..<Int((levels[i] * Double(rows)).rounded()) {
                    let f = Double(r) / Double(rows)
                    block(i, r, f < 0.5 ? Wa.lcd : f < 0.8 ? Color(hex: 0xE0E000) : Color(hex: 0xE02000))
                }
                let p = Int((peaks[i] * Double(rows)).rounded())
                if p > 0 { block(i, p - 1, Color(hex: 0xD0D0D0)) }
            }
        }
        .accessibilityHidden(true)
        .task(id: active) {
            while !Task.isCancelled {
                for i in 0..<Self.bars {
                    let target = active ? Double.random(in: 0...1) * (1 - Double(i) / Double(Self.bars) * 0.55) : 0
                    levels[i] = target > levels[i] ? levels[i] + (target - levels[i]) * 0.7 : max(0, levels[i] - 0.09)
                    peaks[i] = max(levels[i], peaks[i] - 0.025)
                }
                if !active, peaks.allSatisfy({ $0 <= 0 }) { return }
                try? await Task.sleep(nanoseconds: 70_000_000)
            }
        }
    }
}
