import AVFoundation
import XCTest
@testable import Muzyka
@testable import YouTubeKit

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

    /// Które utwory dostają strumień i co YouTube odpowiada poszczególnym klientom.
    func testStreams() async throws {
        let found = try await YouTubeMusic.shared.search("Dżem Whisky")
        var ok = 0
        let ids = ["dQw4w9WgXcQ", "9bZkp7q19f0"] + found.prefix(3).map(\.id)
        for id in ids {
            do {
                let streams = try await YouTube(videoID: id, methods: [.local]).streams
                let audio = streams.filterAudioOnly().filter { $0.fileExtension == .m4a }.count
                print("LIVE \(id): strumieni \(streams.count), audio m4a \(audio)")
                ok += 1
            } catch {
                print("LIVE \(id): \(error)")
                let infos = (try? await YouTube(videoID: id, methods: [.local]).videoInfos) ?? []
                for v in infos {
                    print("LIVE   \(v.playabilityStatus?.status ?? "-"): \(v.playabilityStatus?.reason ?? "-"), dane: \(v.streamingData != nil)")
                }
            }
        }
        XCTAssertEqual(ok, ids.count)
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
