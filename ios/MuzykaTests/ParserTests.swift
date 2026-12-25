import XCTest
@testable import Muzyka

final class ParserTests: XCTestCase {
    private func json(_ s: String) -> JSON { JSON(data: Data(s.utf8)) }

    private func searchPage(_ item: String) -> JSON {
        json(#"{"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"itemSectionRenderer":{}},{"musicShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":\#(item)}]}}]}}}}]}}}"#)
    }

    func testDuration() {
        XCTAssertEqual(YTParser.duration("4:02"), 242)
        XCTAssertEqual(YTParser.duration("1:00:05"), 3605)
        XCTAssertNil(YTParser.duration("Juice"))
        XCTAssertNil(YTParser.duration("NA ŻYWO"))
    }

    func testSongs() {
        let r = YTParser.songs(searchPage(#"""
        {"playlistItemData":{"videoId":"abcdefghijk"},
         "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"https://x/s","height":60},{"url":"https://x/l","height":120}]}}},
         "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Tytuł"}]}}},
         {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"A"},{"text":" & "},{"text":"B"},{"text":" • "},{"text":"Album"},{"text":" • "},{"text":"4:02"}]}}}]}
        """#))
        XCTAssertEqual(r, [Track(id: "abcdefghijk", title: "Tytuł", artist: "A & B", thumb: "https://x/l", durationSec: 242)])
    }

    func testPlaylistHits() {
        let r = YTParser.playlists(searchPage(#"""
        {"navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL123"}},
         "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Hity"}]}}},
         {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Jan"},{"text":" • "},{"text":"363k"}]}}}]}
        """#))
        XCTAssertEqual(r, [PlaylistHit(id: "PL123", name: "Hity", thumb: "", by: "Jan")])
    }

    func testMix() {
        let r = YTParser.mix(json(#"{"contents":{"twoColumnWatchNextResults":{"playlist":{"playlist":{"contents":[{"playlistPanelVideoRenderer":{"title":{"simpleText":"T"},"longBylineText":{"runs":[{"text":"Zespół - Topic"}]},"lengthText":{"simpleText":"4:10"},"navigationEndpoint":{"watchEndpoint":{"videoId":"id1"}}}},{"inne":{}}]}}}}}"#))
        XCTAssertEqual(r, [Track(id: "id1", title: "T", artist: "Zespół", thumb: "", durationSec: 250)])
    }

    func testPlaylistPage() {
        let r = YTParser.playlistPage(json(#"{"onResponseReceivedActions":[{"appendContinuationItemsAction":{"continuationItems":[{"lockupViewModel":{"contentId":"id2","contentType":"LOCKUP_CONTENT_TYPE_VIDEO","contentImage":{"thumbnailViewModel":{"overlays":[{"thumbnailBottomOverlayViewModel":{"badges":[{"thumbnailBadgeViewModel":{"text":"2:49"}}]}}]}},"metadata":{"lockupMetadataViewModel":{"title":{"content":"T2"},"metadata":{"contentMetadataViewModel":{"metadataRows":[{"metadataParts":[{"text":{"content":"K"}}]}]}}}}}},{"continuationItemViewModel":{"continuationCommand":{"innertubeCommand":{"continuationCommand":{"token":"DALEJ"}}}}}]}}]}"#))
        XCTAssertEqual(r.tracks, [Track(id: "id2", title: "T2", artist: "K", thumb: "", durationSec: 169)])
        XCTAssertEqual(r.next, "DALEJ")
    }

    func testPlaylistToken() {
        XCTAssertEqual(YTParser.playlistToken("PLWwAypAcFRgKAIIFqBr9oy-ZYZnixa_Fj"),
                       "4qmFsgJdEiRWTFBMV3dBeXBBY0ZSZ0tBSUlGcUJyOW95LVpZWm5peGFfRmoaEENBRENCZ0lJQUElM0QlM0SaAiJQTFd3QXlwQWNGUmdLQUlJRnFCcjlveS1aWVpuaXhhX0Zq")
    }

    func testStations() throws {
        let data = Data(#"[{"name":" RMF ","url_resolved":"https://a/b","favicon":""},{"name":"","url_resolved":"https://c/d","favicon":"https://l"},{"name":"X","url_resolved":"http://e"}]"#.utf8)
        XCTAssertEqual(try RadioBrowser.decode(data), [Station(name: "RMF", url: "https://a/b"), Station(name: "Stacja", url: "https://c/d", logo: "https://l")])
    }

    func testRecommender() {
        func t(_ id: String, _ a: String) -> Track { Track(id: id, title: id, artist: a, thumb: "", durationSec: 200) }
        XCTAssertEqual(Recommender.seeds(picks: [t("1", "A"), t("2", "B")], history: [t("3", "b"), t("1", "A")]).map(\.id), ["2", "1"])
        XCTAssertEqual(Recommender.interleave([[t("1", "A"), t("2", "A")], [t("3", "B"), t("1", "A")]], known: ["2"]).map(\.id), ["1", "3"])
    }

    @MainActor
    func testStoreKeepsPlaylists() throws {
        let name = "test-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        let t = Track(id: "1", title: "T", artist: "A", thumb: "", durationSec: 1)
        let s = Store(defaults: d)
        let id = s.createPlaylist("Moja", tracks: [t, t])
        s.played(t, auto: true)
        let again = Store(defaults: d)
        XCTAssertEqual(again.playlist(id)?.tracks, [t])
        XCTAssertEqual(again.history, [t])
        XCTAssertTrue(again.picks.isEmpty)
    }
}
