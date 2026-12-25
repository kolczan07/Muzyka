import Foundation
import WebKit

enum RadioBrowser {
    private static let hosts = ["de1", "nl1", "at1"].map { "https://\($0).api.radio-browser.info" }

    private struct Row: Decodable {
        let name: String?
        let url_resolved: String?
        let favicon: String?
    }

    static func decode(_ data: Data) throws -> [Station] {
        try JSONDecoder().decode([Row].self, from: data).compactMap { r in
            guard let url = r.url_resolved, url.hasPrefix("https://") || url.hasPrefix("http://stream.open.fm/") else { return nil }
            let name = (r.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let logo = (r.favicon ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Station(name: name.isEmpty ? "Stacja" : name, url: url, logo: logo.hasPrefix("http") ? logo : "")
        }
    }

    /// nil = żaden serwer bazy stacji nie odpowiedział.
    static func search(_ query: String, onlyPoland: Bool) async -> [Station]? {
        let q = query.trimmingCharacters(in: .whitespaces)
        for host in hosts {
            var c = URLComponents(string: host + "/json/stations/search")!
            c.queryItems = [.init(name: "hidebroken", value: "true"), .init(name: "order", value: "clickcount"),
                            .init(name: "reverse", value: "true"), .init(name: "limit", value: "40")]
            if !q.isEmpty { c.queryItems?.append(.init(name: "name", value: q)) }
            if onlyPoland { c.queryItems?.append(.init(name: "countrycode", value: "PL")) }
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            var r = URLRequest(url: c.url!, timeoutInterval: 10)
            r.setValue("Muzyka/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
               let list = try? decode(data) { return list }
        }
        return nil
    }

    /// getradio.reconv.pl odpowiada tylko przeglądarce i dopiero ona dostaje przekierowanie na właściwy strumień.
    @MainActor
    static func resolve(_ url: String) async -> String {
        guard let u = URL(string: url), u.host?.hasSuffix("reconv.pl") == true else { return url }
        return await RedirectResolver().resolve(u) ?? url
    }
}

@MainActor
private final class RedirectResolver: NSObject, WKNavigationDelegate {
    private var web: WKWebView?
    private var done: ((String?) -> Void)?
    private var start: URL?

    func resolve(_ url: URL) async -> String? {
        start = url
        return await withCheckedContinuation { cont in
            done = { cont.resume(returning: $0) }
            let w = WKWebView()
            w.navigationDelegate = self
            web = w
            w.load(URLRequest(url: url, timeoutInterval: 12))
            Task { try? await Task.sleep(nanoseconds: 12_000_000_000); self.finish(nil) }
        }
    }

    private func finish(_ result: String?) {
        guard let d = done else { return }
        done = nil
        web?.navigationDelegate = nil
        web?.stopLoading()
        web = nil
        d(result)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = action.request.url, u != start, action.targetFrame?.isMainFrame != false {
            decisionHandler(.cancel)
            finish(u.absoluteString)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(nil) }
}
