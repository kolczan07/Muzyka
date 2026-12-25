import SwiftUI

/// Okładki i loga stacji: pamięć podręczna w RAM i na dysku.
@MainActor
final class ImageLoader {
    static let shared = ImageLoader()
    private let memory = NSCache<NSString, UIImage>()
    private var failed = Set<String>()
    private let session: URLSession

    init() {
        memory.totalCostLimit = 60_000_000
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 4_000_000, diskCapacity: 80_000_000)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 8
        session = URLSession(configuration: c)
    }

    /// Ta sama okładka w wyższej rozdzielczości.
    static func large(_ url: String) -> String {
        url.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w600-h600", options: .regularExpression)
    }

    func cached(_ url: String) -> UIImage? { memory.object(forKey: url as NSString) }

    func load(_ url: String) async -> UIImage? {
        if let i = cached(url) { return i }
        guard url.hasPrefix("http"), !failed.contains(url), let u = URL(string: url) else { return nil }
        do {
            let (data, response) = try await session.data(from: u)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 3_000_000, let img = UIImage(data: data) else {
                failed.insert(url)
                return nil
            }
            let ready = await img.byPreparingThumbnail(ofSize: Self.fit(img.size, 600)) ?? img
            memory.setObject(ready, forKey: url as NSString, cost: Int(ready.size.width * ready.size.height * 4))
            return ready
        } catch {
            return nil // brak sieci: przy następnym wyświetleniu próbujemy znowu
        }
    }

    private static func fit(_ s: CGSize, _ side: CGFloat) -> CGSize {
        let k = min(1, side / max(s.width, s.height, 1))
        return CGSize(width: max(1, s.width * k), height: max(1, s.height * k))
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: String
    var mode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let i = image ?? ImageLoader.shared.cached(url) {
                Color.clear.overlay(Image(uiImage: i).resizable().aspectRatio(contentMode: mode)).clipped()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            image = nil
            image = await ImageLoader.shared.load(url)
        }
    }
}
