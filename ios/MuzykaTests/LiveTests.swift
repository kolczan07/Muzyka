import AVFoundation
import XCTest
@testable import Muzyka

/// Prawdziwe zapytania do YouTube i bazy stacji. Osobny krok w Actions, bo serwery GitHuba bywają blokowane.
final class LiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE"] == "1", "Tylko z LIVE=1")
    }

    func testRadio() async throws {
        let l = await RadioBrowser.search("RMF", onlyPoland: true)
        XCTAssertFalse(try XCTUnwrap(l).isEmpty)
    }

    func testSearchAndMix() async throws {
        let songs = try await YouTubeMusic.shared.search("Dżem Whisky")
        let first = try XCTUnwrap(songs.first)
        print("LIVE utwory: \(songs.count), pierwszy: \(first.artist) - \(first.title), \(first.durationSec) s")
        XCTAssertGreaterThan(first.durationSec, 0)
        let mix = try await YouTubeMusic.shared.related(first.id)
        print("LIVE podobne: \(mix.count)")
        XCTAssertFalse(mix.isEmpty)
    }

    func testPlaylists() async throws {
        let hits = try await YouTubeMusic.shared.searchPlaylists("polski rock")
        let first = try XCTUnwrap(hits.first)
        let tracks = try await YouTubeMusic.shared.playlistTracks(first.id)
        print("LIVE playlisty: \(hits.count), w pierwszej utworów: \(tracks.count)")
        XCTAssertFalse(tracks.isEmpty)
    }

    /// Mówi, dlaczego YouTube nie wydaje strumienia temu serwerowi.
    func testPlayability() async throws {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!)
        let html = String(decoding: data, as: UTF8.self)
        let range = html.range(of: #""playabilityStatus":\{.{0,220}"#, options: .regularExpression)
        print("LIVE status: \(range.map { String(html[$0]) } ?? "brak pola, strona \(html.count) znaków")")
    }

    @MainActor
    func testRadioPlayback() async throws {
        let found = await RadioBrowser.search("", onlyPoland: true)
        let stations = try XCTUnwrap(found)
        let e = PlayerEngine.shared
        var ok = 0
        for s in stations.prefix(8) {
            e.play(s)
            for _ in 0..<24 where e.isLoading { try await Task.sleep(nanoseconds: 500_000_000) }
            let plays = !e.isLoading && e.isPlaying && e.error.isEmpty
            ok += plays ? 1 : 0
            print("LIVE radio \(s.name): \(plays ? "gra" : "nie gra \(e.error)")")
        }
        e.stop()
        XCTAssertGreaterThanOrEqual(ok, 5)
    }

    @MainActor
    func testPlayback() async throws {
        let songs = try await YouTubeMusic.shared.search("Dżem Whisky")
        let e = PlayerEngine.shared
        e.play([try XCTUnwrap(songs.first)])
        for _ in 0..<60 where e.clock.position < 3 && e.error.isEmpty { try await Task.sleep(nanoseconds: 500_000_000) }
        print("LIVE odtwarzanie: pozycja \(e.clock.position), długość \(e.clock.duration), błąd: \(e.error)")
        XCTAssertEqual(e.error, "")
        XCTAssertGreaterThanOrEqual(e.clock.position, 3)
        e.stop()
    }
}
