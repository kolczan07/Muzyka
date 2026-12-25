import Foundation
import YouTubeKit

/// Wygodne chodzenie po odpowiedziach JSON o zmiennej budowie: brak pola daje nil zamiast błędu.
struct JSON {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw }
    init(data: Data) { raw = try? JSONSerialization.jsonObject(with: data) }

    subscript(_ key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    subscript(_ index: Int) -> JSON {
        guard let a = raw as? [Any], a.indices.contains(index) else { return JSON(nil) }
        return JSON(a[index])
    }
    var array: [JSON] { (raw as? [Any] ?? []).map { JSON($0) } }
    var string: String? { raw as? String }
    var exists: Bool { raw != nil }

    /// Tekst w formacie YouTube: {simpleText} albo {runs: [{text}]}.
    var text: String {
        self["simpleText"].string ?? self["runs"].array.compactMap { $0["text"].string }.joined()
    }

    /// Wszystkie wartości pod podanym kluczem, na dowolnej głębokości.
    func all(_ key: String) -> [JSON] {
        if let d = raw as? [String: Any] {
            var out: [JSON] = []
            if let v = d[key] { out.append(JSON(v)) }
            for v in d.values { out += JSON(v).all(key) }
            return out
        }
        return array.flatMap { $0.all(key) }
    }
}

/// Czytanie odpowiedzi YouTube. Oddzielone od sieci, żeby dało się je testować.
enum YTParser {
    static func duration(_ s: String) -> Int? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isASCII), let n = Int(p), n >= 0 else { return nil }
            total = total * 60 + n
        }
        return total
    }

    static func cleanArtist(_ s: String) -> String {
        s.hasSuffix(" - Topic") ? String(s.dropLast(" - Topic".count)) : s
    }

    private static func bestThumb(_ thumbs: JSON) -> String {
        thumbs.array.max { ($0["height"].raw as? Int ?? 0) < ($1["height"].raw as? Int ?? 0) }?["url"].string ?? ""
    }

    private static func searchItems(_ root: JSON) -> [JSON] {
        root["contents"]["tabbedSearchResultsRenderer"]["tabs"][0]["tabRenderer"]["content"]["sectionListRenderer"]["contents"]
            .array.flatMap { $0["musicShelfRenderer"]["contents"].array }
            .map { $0["musicResponsiveListItemRenderer"] }
            .filter(\.exists)
    }

    private static func column(_ item: JSON, _ i: Int) -> JSON {
        item["flexColumns"][i]["musicResponsiveListItemFlexColumnRenderer"]["text"]
    }

    private static func itemThumb(_ item: JSON) -> String {
        bestThumb(item["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"])
    }

    static func songs(_ root: JSON) -> [Track] {
        searchItems(root).compactMap { item in
            guard let id = item["playlistItemData"]["videoId"].string else { return nil }
            // opis: „Wykonawca & Wykonawca • Album • 4:02”
            let runs = column(item, 1)["runs"].array.compactMap { $0["text"].string }
            let artist = runs.prefix { $0.trimmingCharacters(in: .whitespaces) != "•" }.joined()
            return Track(id: id, title: column(item, 0).text, artist: cleanArtist(artist), thumb: itemThumb(item),
                         durationSec: runs.last.flatMap(duration) ?? 0)
        }
    }

    static func playlists(_ root: JSON) -> [PlaylistHit] {
        searchItems(root).compactMap { item in
            let play = item["overlay"]["musicItemThumbnailOverlayRenderer"]["content"]["musicPlayButtonRenderer"]["playNavigationEndpoint"]
            var id = play["watchPlaylistEndpoint"]["playlistId"].string
            if id == nil, let b = item["navigationEndpoint"]["browseEndpoint"]["browseId"].string, b.hasPrefix("VL") {
                id = String(b.dropFirst(2))
            }
            guard let id else { return nil }
            return PlaylistHit(id: id, name: column(item, 0).text, thumb: itemThumb(item),
                               by: column(item, 1)["runs"][0]["text"].string ?? "")
        }
    }

    static func mix(_ root: JSON) -> [Track] {
        root["contents"]["twoColumnWatchNextResults"]["playlist"]["playlist"]["contents"].array.compactMap { c in
            let v = c["playlistPanelVideoRenderer"]
            guard let id = v["videoId"].string ?? v["navigationEndpoint"]["watchEndpoint"]["videoId"].string else { return nil }
            return Track(id: id, title: v["title"].text, artist: cleanArtist(v["longBylineText"].text),
                         thumb: bestThumb(v["thumbnail"]["thumbnails"]), durationSec: duration(v["lengthText"].text) ?? 0)
        }
    }

    static func playlistPage(_ root: JSON) -> (tracks: [Track], next: String?) {
        let items = root["onResponseReceivedActions"].array.flatMap { a in
            a["appendContinuationItemsAction"]["continuationItems"].array + a["reloadContinuationItemsCommand"]["continuationItems"].array
        }
        let tracks: [Track] = items.compactMap { item in
            let l = item["lockupViewModel"]
            if let id = l["contentId"].string, l["contentType"].string == "LOCKUP_CONTENT_TYPE_VIDEO" {
                let meta = l["metadata"]["lockupMetadataViewModel"]
                let by = meta["metadata"]["contentMetadataViewModel"]["metadataRows"][0]["metadataParts"][0]["text"]["content"].string ?? ""
                let len = l["contentImage"].all("thumbnailBadgeViewModel").compactMap { $0["text"].string.flatMap(duration) }.first
                return Track(id: id, title: meta["title"]["content"].string ?? "", artist: cleanArtist(by),
                             thumb: bestThumb(l["contentImage"]["thumbnailViewModel"]["image"]["sources"]), durationSec: len ?? 0)
            }
            let v = item["playlistVideoRenderer"]
            guard let id = v["videoId"].string else { return nil }
            return Track(id: id, title: v["title"].text, artist: cleanArtist(v["shortBylineText"].text),
                         thumb: bestThumb(v["thumbnail"]["thumbnails"]), durationSec: v["lengthSeconds"].string.flatMap { Int($0) } ?? 0)
        }
        let last = items.last ?? JSON(nil)
        let more = JSON([last["continuationItemRenderer"].raw, last["continuationItemViewModel"].raw].compactMap { $0 })
        return (tracks, more.all("continuationCommand").compactMap { $0["token"].string }.first)
    }

    /// Token pierwszej strony playlisty (protobuf w base64), taki sam, jaki buduje NewPipeExtractor na Androidzie.
    static func playlistToken(_ id: String) -> String {
        func varint(_ n: Int) -> [UInt8] {
            var n = n, out: [UInt8] = []
            repeat { let b = UInt8(n & 0x7f); n >>= 7; out.append(n > 0 ? b | 0x80 : b) } while n > 0
            return out
        }
        func field(_ number: Int, _ body: [UInt8]) -> [UInt8] { varint(number << 3 | 2) + varint(body.count) + body }
        let inner = field(2, Array("VL\(id)".utf8)) + field(3, Array("CADCBgIIAA%3D%3D".utf8)) + field(35, Array(id.utf8))
        return Data(field(80226972, inner)).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "%3D")
    }
}

/// YouTube Music bez logowania: wyszukiwarka, playlisty, miksy i adresy strumieni audio.
actor YouTubeMusic {
    static let shared = YouTubeMusic()
    private static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0"

    private struct Client {
        let name: String, id: String, version: String, origin: String
        static let web = Client(name: "WEB", id: "1", version: "2.20261029.11.00", origin: "https://www.youtube.com")
        static let music = Client(name: "WEB_REMIX", id: "67", version: "1.20260804.16.00", origin: "https://music.youtube.com")
    }

    private var urls: [String: (url: URL, time: Date)] = [:]
    private var pending: [String: Task<URL, Error>] = [:]
    private var mixes: [String: (tracks: [Track], time: Date)] = [:]

    private func post(_ client: Client, _ endpoint: String, _ body: [String: Any]) async throws -> JSON {
        var r = URLRequest(url: URL(string: "\(client.origin)/youtubei/v1/\(endpoint)?prettyPrint=false")!, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue(client.origin, forHTTPHeaderField: "Origin")
        r.setValue(client.origin, forHTTPHeaderField: "Referer")
        r.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        r.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        var full = body
        full["context"] = ["client": ["clientName": client.name, "clientVersion": client.version, "hl": "pl", "gl": "PL",
                                      "platform": "DESKTOP", "utcOffsetMinutes": 0] as [String: Any]]
        r.httpBody = try JSONSerialization.data(withJSONObject: full)
        let (data, response) = try await URLSession.shared.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AppError("YouTube prosi o weryfikację, spróbuj później") }
        guard (200..<300).contains(code) else { throw AppError("YouTube: HTTP \(code)") }
        let json = JSON(data: data)
        guard json.exists else { throw AppError("YouTube zwrócił nieczytelną odpowiedź") }
        return json
    }

    func search(_ q: String) async throws -> [Track] {
        YTParser.songs(try await post(.music, "search", ["query": q, "params": "Eg-KAQwIARAAGAAgACgAMABqChAEEAUQAxAKEAk%3D"]))
    }

    func searchPlaylists(_ q: String) async throws -> [PlaylistHit] {
        YTParser.playlists(try await post(.music, "search", ["query": q, "params": "Eg-KAQwIABAAGAAgACgBMABqChAEEAUQAxAKEAk%3D"]))
    }

    /// Utwory playlisty (do 500, kolejne strony dociągane automatycznie).
    func playlistTracks(_ id: String) async throws -> [Track] {
        if id.hasPrefix("RD") {
            return YTParser.mix(try await post(.web, "next", ["playlistId": id])).uniqued()
        }
        var out: [Track] = []
        var token: String? = YTParser.playlistToken(id)
        var pages = 0
        while let t = token, out.count < 500, pages < 10 {
            let page = YTParser.playlistPage(try await post(.web, "browse", ["continuation": t]))
            out += page.tracks
            token = page.next
            pages += 1
        }
        return out.uniqued()
    }

    /// Utwory podobne do podanego. Najpierw miks muzyczny, w razie niepowodzenia zwykły miks YouTube.
    func related(_ id: String) async throws -> [Track] {
        if let c = mixes[id], Date().timeIntervalSince(c.time) < 1800 { return c.tracks }
        var failure: Error?
        for prefix in ["RDAMVM", "RD"] {
            do {
                let root = try await post(.web, "next", ["videoId": id, "playlistId": prefix + id])
                // filtr długości odsiewa shorty, transmisje i wielogodzinne składanki
                let l = YTParser.mix(root).uniqued().filter { $0.id != id && (45...720).contains($0.durationSec) }
                if !l.isEmpty {
                    mixes[id] = (l, Date())
                    return l
                }
            } catch { failure = error }
        }
        if let failure { throw failure }
        return []
    }

    /// Adres strumienia m4a. Adresy wygasają po kilku godzinach, więc trzymamy je krótko.
    func streamURL(_ id: String) async throws -> URL {
        if let c = cachedURL(id) { return c }
        if let p = pending[id] { return try await p.value }
        let task = Task { () throws -> URL in
            let streams: [YouTubeKit.Stream]
            do { streams = try await YouTube(videoID: id, methods: [.local]).streams } catch let e as YouTubeKitError {
                throw AppError(Self.describe(e))
            }
            let audio = streams.filterAudioOnly().filter { $0.fileExtension == .m4a }.highestAudioBitrateStream()
            guard let best = audio ?? streams.filterVideoAndAudio().filter({ $0.isNativelyPlayable }).lowestResolutionStream()
            else { throw AppError("Brak strumienia audio") }
            try await best.waitUntilAvailable()
            return best.url
        }
        pending[id] = task
        defer { pending[id] = nil }
        let url = try await task.value
        urls[id] = (url, Date())
        return url
    }

    private static func describe(_ e: YouTubeKitError) -> String {
        switch e {
        case .videoUnavailable, .videoPrivate, .membersOnly, .recordingUnavailable: return "Ten utwór jest niedostępny"
        case .videoRegionBlocked: return "Ten utwór jest zablokowany w Twoim kraju"
        case .videoAgeRestricted: return "Ten utwór wymaga potwierdzenia wieku"
        default: return "YouTube nie wydał adresu utworu (\(e.rawValue))"
        }
    }

    func cachedURL(_ id: String) -> URL? {
        guard let c = urls[id], Date().timeIntervalSince(c.time) < 7200 else { return nil }
        return c.url
    }

    func forgetURL(_ id: String) { urls[id] = nil }
}

extension Array where Element: Identifiable {
    func uniqued() -> [Element] {
        var seen = Set<Element.ID>()
        return filter { seen.insert($0.id).inserted }
    }
}
