import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let musicViolet = Color(hex: 0x7C3AED)
    static let musicIndigo = Color(hex: 0x4F46E5)
    static let musicPink = Color(hex: 0xEC4899)
    static let musicOrange = Color(hex: 0xF97316)
    static let ytRed = Color(hex: 0xFF0000)
}

struct Palette {
    let oled: Bool
    let primary = Color(hex: 0xD946EF)
    let text = Color(hex: 0xF5F0FF)
    let secondary = Color(hex: 0xA99BC9)
    let error = Color(hex: 0xF87171)
    var background: Color { oled ? .black : Color(hex: 0x0B0714) }
    var surface: Color { oled ? Color(hex: 0x0A0A0A) : Color(hex: 0x161025) }
    var outline: Color { oled ? Color(hex: 0x241C3F) : Color(hex: 0x2D2350) }
    var gradient: LinearGradient {
        LinearGradient(colors: [oled ? Color(hex: 0x14091F) : Color(hex: 0x2A1250), background], startPoint: .top, endPoint: .bottom)
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette(oled: false) }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct SubText: View {
    @Environment(\.palette) private var p
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundColor(p.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Card: ViewModifier {
    @Environment(\.palette) private var p
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(p.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(p.outline))
    }
}
extension View {
    func card(_ radius: CGFloat = 16) -> some View { modifier(Card(radius: radius)) }
}

struct Chip: View {
    @Environment(\.palette) private var p
    let text: String
    var icon: String?
    let selected: Bool
    let tint: Color
    var outlined = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 14)) }
                Text(text).font(.system(size: 14, weight: selected ? .semibold : .regular)).lineLimit(1)
            }
            .foregroundColor(selected ? tint : p.secondary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(selected ? tint.opacity(0.18) : .clear))
            .overlay(Capsule().stroke(outlined ? (selected ? tint : p.outline) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Pill: View {
    let text: String
    let icon: String
    let background: Color
    var foreground: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(text, systemImage: icon).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                .foregroundColor(foreground).padding(.horizontal, 14).padding(.vertical, 10)
                .background(Capsule().fill(background))
        }.buttonStyle(.plain)
    }
}

struct SearchField: View {
    @Environment(\.palette) private var p
    @Binding var text: String
    let placeholder: String
    let onSearch: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(p.secondary)
            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(p.secondary))
                .submitLabel(.search).autocorrectionDisabled().textInputAutocapitalization(.never)
                .foregroundColor(p.text).onSubmit(onSearch)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Wyczyść")
            }
        }
        .padding(.horizontal, 14).frame(height: 44)
        .background(Capsule().fill(p.surface)).overlay(Capsule().stroke(p.outline))
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    var size: CGFloat = 18
    var tint: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).foregroundColor(tint).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Wspólny wygląd ekranów: tło, pasek tytułu i mini-odtwarzacz na dole.
struct ScreenStyle: ViewModifier {
    @Environment(\.palette) private var p
    let title: String
    let miniPlayer: Bool
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) { if miniPlayer { MiniPlayer() } }
            .background(p.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(p.surface, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}
extension View {
    func screen(_ title: String, miniPlayer: Bool = true) -> some View { modifier(ScreenStyle(title: title, miniPlayer: miniPlayer)) }
}
