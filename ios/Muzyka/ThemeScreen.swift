import SwiftUI

struct ThemeScreen: View {
    @EnvironmentObject private var store: Store
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header("Wygląd aplikacji")
                option("Klubowy", "Ciemny fiolet z różowymi akcentami", !store.oled) { store.oled = false } preview: { MiniHome(oled: false) }
                option("Ciemny OLED", "Czarne tło, oszczędza baterię na ekranach OLED", store.oled) { store.oled = true } preview: { MiniHome(oled: true) }
                header("Duży odtwarzacz")
                option("Klasyczny", "Duża okładka i okrągły przycisk odtwarzania", !store.winampSkin) { store.winampSkin = false } preview: { MiniClassic() }
                option("Winamp", "Skórka jak w Winampie 2: wyświetlacz LCD, widmo i lista utworów", store.winampSkin) { store.winampSkin = true } preview: { MiniWinamp() }
                SubText("Skórka dotyczy ekranu „Teraz gra”, który otwiera się z mini-odtwarzacza.")
            }.padding(.vertical, 14)
        }
        .screen("Motyw", miniPlayer: false)
    }

    private func header(_ t: String) -> some View { Text(t).font(.system(size: 16, weight: .bold)).foregroundColor(p.text).padding(.top, 8) }

    private func option<V: View>(_ title: String, _ desc: String, _ selected: Bool, action: @escaping () -> Void, @ViewBuilder preview: () -> V) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                preview().frame(width: 78, height: 140).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? p.primary : p.outline, lineWidth: selected ? 2 : 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 16, weight: .bold)).foregroundColor(p.text)
                    SubText(desc).multilineTextAlignment(.leading)
                }
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").font(.system(size: 22)).foregroundColor(selected ? p.primary : p.secondary)
            }.padding(12).card().contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct MiniHome: View {
    let oled: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [.musicOrange, .musicPink, .musicViolet], startPoint: .leading, endPoint: .trailing)).frame(width: 34, height: 7)
            Circle().fill(Color(hex: 0x120C22)).overlay(Circle().fill(Color.musicPink).padding(14)).frame(width: 44, height: 44).frame(maxWidth: .infinity)
            RoundedRectangle(cornerRadius: 7).fill(LinearGradient(colors: [.musicViolet, .musicIndigo], startPoint: .leading, endPoint: .trailing)).frame(height: 24)
            RoundedRectangle(cornerRadius: 7).fill(LinearGradient(colors: [.musicPink, .musicOrange], startPoint: .leading, endPoint: .trailing)).frame(height: 24)
            Spacer(minLength: 0)
        }.padding(6).background(Palette(oled: oled).gradient)
    }
}

private struct MiniClassic: View {
    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.12)).frame(height: 62)
            Capsule().fill(.white).frame(width: 44, height: 5)
            Capsule().fill(.white.opacity(0.2)).frame(height: 4)
            Circle().fill(Palette(oled: false).primary).frame(width: 24, height: 24)
            Spacer(minLength: 0)
        }.padding(8).background(Palette(oled: false).gradient)
    }
}

private struct MiniWinamp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle().fill(Wa.bar1).frame(height: 7)
            ZStack(alignment: .bottomTrailing) {
                Color.black
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach([8, 14, 20, 12, 17, 9, 15], id: \.self) { h in Rectangle().fill(Wa.lcd).frame(width: 4, height: CGFloat(h)) }
                }.padding(3)
            }.frame(height: 34)
            Color(hex: 0x0B0E18).frame(height: 5)
            HStack(spacing: 2) { ForEach(0..<5, id: \.self) { _ in Color(hex: 0x59627F).frame(height: 9) } }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(0..<4, id: \.self) { i in (i == 1 ? Wa.selection : Wa.lcd).frame(width: i == 1 ? 58 : 46, height: 4) }
                Spacer(minLength: 0)
            }.padding(3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color.black)
        }.padding(4).background(Color(hex: 0x232838))
    }
}
