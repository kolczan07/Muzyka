import SwiftUI

@main
struct MuzykaApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var player = PlayerEngine.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environment(\.palette, Palette(oled: store.oled))
                .preferredColorScheme(.dark)
                .tint(Palette(oled: store.oled).primary)
        }
    }
}

final class Navigator: ObservableObject {
    @Published var path: [Route] = []
    @Published var showPlayer = false
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var player: PlayerEngine
    @StateObject private var nav = Navigator()
    @State private var splash = true

    var body: some View {
        ZStack {
            NavigationStack(path: $nav.path) {
                HomeScreen()
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .radio: RadioScreen()
                        case .ytMusic: YTMusicScreen()
                        case .about: AboutScreen()
                        case .theme: ThemeScreen()
                        case .history: PlaylistScreen(id: nil)
                        case .playlist(let id): PlaylistScreen(id: id)
                        case .remotePlaylist(let hit): RemotePlaylistScreen(hit: hit)
                        }
                    }
            }
            if splash { BootLogo().transition(.opacity).zIndex(1) }
        }
        .fullScreenCover(isPresented: $nav.showPlayer) {
            PlayerScreen()
                .environmentObject(store)
                .environmentObject(player)
                .environment(\.palette, Palette(oled: store.oled))
        }
        .environmentObject(nav)
        .task {
            #if DEBUG
            if let s = UserDefaults.standard.string(forKey: "screen") { splash = false; await openForScreenshot(s); return }
            #endif
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.easeOut(duration: 0.3)) { splash = false }
        }
    }

    #if DEBUG
    /// Zrzuty ekranu w GitHub Actions: uruchomienie z argumentem „-screen <nazwa>”.
    private func openForScreenshot(_ name: String) async {
        let samples = (1...6).map {
            Track(id: "sample\($0)", title: "Przykładowy utwór \($0)", artist: $0 % 2 == 0 ? "Wykonawca A" : "Wykonawca B", thumb: "", durationSec: 180 + $0 * 7)
        }
        switch name {
        case "radio": nav.path = [.radio]
        case "ytmusic":
            if store.playlists.isEmpty { store.createPlaylist("Na budowę", tracks: samples) }
            nav.path = [.ytMusic]
        case "playlist":
            nav.path = [.ytMusic, .playlist(store.playlists.first?.id ?? store.createPlaylist("Na budowę", tracks: samples))]
        case "theme": nav.path = [.theme]
        case "about": nav.path = [.about]
        case "player", "winamp":
            store.winampSkin = name == "winamp"
            player.play(samples)
            nav.showPlayer = true
        default: break
        }
    }
    #endif
}
