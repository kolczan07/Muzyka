import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var nav: Navigator
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Muzyka").font(.system(size: 38, weight: .heavy))
                        .foregroundStyle(LinearGradient(colors: [.musicOrange, .musicPink, .musicViolet], startPoint: .leading, endPoint: .trailing))
                    Text("Co dziś gramy?").font(.system(size: 15)).foregroundColor(p.secondary)
                }
                Spacer()
                IconButton(icon: "paintpalette.fill", label: "Motyw", size: 20, tint: p.secondary) { nav.path.append(.theme) }
                IconButton(icon: "info.circle.fill", label: "O aplikacji", size: 20, tint: p.secondary) { nav.path.append(.about) }
            }
            Vinyl().frame(maxWidth: 190, maxHeight: 190).padding(.vertical, 22)
            tile("Radio", "Stacje internetowe i ulubione", "radio.fill", [.musicViolet, .musicIndigo]) { nav.path.append(.radio) }
            Spacer().frame(height: 14)
            tile("YT Music", "Szukaj, playlisty, bez reklam", "play.fill", [.musicPink, .musicOrange]) { nav.path.append(.ytMusic) }
            Spacer(minLength: 12)
            EqualizerBars(bars: 7, barWidth: 6).frame(width: 70, height: 28)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer().padding(.horizontal, 14) }
        .background(p.gradient.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func tile(_ title: String, _ sub: String, _ icon: String, _ colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 26)).frame(width: 56, height: 56)
                    .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.2)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 22, weight: .heavy))
                    Text(sub).font(.system(size: 14)).opacity(0.85)
                }
                Spacer(minLength: 0)
            }
            .foregroundColor(.white).padding(20)
            .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain)
    }
}

/// Obracająca się płyta winylowa.
struct Vinyl: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let angle = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7) / 7 * 360
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                func circle(_ k: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)) }
                ctx.fill(circle(1), with: .color(Color(hex: 0x120C22)))
                for k in stride(from: 0.95, to: 0.4, by: -0.07) { ctx.stroke(circle(k), with: .color(Color(hex: 0x2A2045)), lineWidth: 0.6) }
                ctx.fill(circle(0.34), with: .linearGradient(Gradient(colors: [.musicOrange, .musicPink, .musicViolet]),
                                                             startPoint: CGPoint(x: c.x - r * 0.34, y: c.y - r * 0.34), endPoint: CGPoint(x: c.x + r * 0.34, y: c.y + r * 0.34)))
                ctx.fill(circle(0.06), with: .color(Color(hex: 0x0B0714)))
                var shine = Path()
                shine.move(to: c)
                shine.addArc(center: c, radius: r, startAngle: .degrees(-50), endAngle: .degrees(-10), clockwise: false)
                ctx.fill(shine, with: .color(.white.opacity(0.07)))
            }
            .rotationEffect(.degrees(angle))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Animowany korektor z kolorowych słupków.
struct EqualizerBars: View {
    var bars = 5
    var barWidth: CGFloat = 8
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let gap = (size.width - barWidth * CGFloat(bars)) / CGFloat(max(1, bars - 1))
                for i in 0..<bars {
                    let period = 0.42 + Double(i) * 0.13
                    let k = 0.6 - 0.4 * cos(tl.date.timeIntervalSinceReferenceDate / period * .pi)
                    let h = size.height * k
                    let rect = CGRect(x: CGFloat(i) * (barWidth + gap), y: size.height - h, width: barWidth, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                             with: .linearGradient(Gradient(colors: [.musicPink, .musicViolet]), startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
        }.accessibilityHidden(true)
    }
}

/// Ekran startowy: korektor i litery nazwy wjeżdżające po kolei.
struct BootLogo: View {
    @State private var shown = false
    var body: some View {
        VStack(spacing: 0) {
            EqualizerBars(bars: 5, barWidth: 12).frame(width: 90, height: 70).padding(.bottom, 24)
            HStack(spacing: 0) {
                ForEach(Array("Muzyka".enumerated()), id: \.offset) { i, ch in
                    Text(String(ch)).font(.system(size: 40, weight: .heavy)).foregroundColor(.white)
                        .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 24)
                        .animation(.easeOut(duration: 0.35).delay(0.1 + Double(i) * 0.09), value: shown)
                }
            }
            Text("RADIO  •  YT MUSIC").font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0xA99BC9)).padding(.top, 8)
                .opacity(shown ? 1 : 0).animation(.easeOut(duration: 0.5).delay(0.8), value: shown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x0B0714).ignoresSafeArea())
        .onAppear { shown = true }
    }
}

struct AboutScreen: View {
    @Environment(\.palette) private var p
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Muzyka").font(.headline).foregroundColor(p.text)
                SubText("Wersja \(version) • Radio i YouTube Music bez reklam")
            }.padding(16).card()
            VStack(alignment: .leading, spacing: 10) {
                Text("Aktualizacje").font(.headline).foregroundColor(p.text)
                SubText("iPhone nie pozwala aplikacji zaktualizować samej siebie. Dodaj to źródło w SideStore, a nowe wersje pojawią się tam same.")
                HStack {
                    Pill(text: "Kopiuj źródło", icon: "doc.on.doc", background: p.primary.opacity(0.18), foreground: p.primary) {
                        UIPasteboard.general.string = "https://github.com/kolczan07/muzyka/releases/download/ios/apps.json"
                    }
                    Link(destination: URL(string: "https://github.com/kolczan07/muzyka/releases/tag/ios")!) {
                        Label("Pobierz IPA", systemImage: "arrow.down.circle").font(.system(size: 14, weight: .semibold)).padding(10)
                    }
                }
            }.padding(16).card()
        }
        .padding(.top, 14)
        .screen("O aplikacji", miniPlayer: false)
    }
}
