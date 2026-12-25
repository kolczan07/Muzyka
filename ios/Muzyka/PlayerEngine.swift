import AVFoundation
import MediaPlayer
import UIKit

/// Pozycja odtwarzania osobno, żeby kilka odświeżeń na sekundę nie przerysowywało list.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
    @Published var duration: Double = 0
}

/// Jeden odtwarzacz dla radia i YT Music: kolejka, crossfade, autoodtwarzanie, ekran blokady.
@MainActor
final class PlayerEngine: NSObject, ObservableObject {
    static let shared = PlayerEngine(store: .shared)

    enum RepeatMode { case off, all, one }
    struct QueueItem: Identifiable, Equatable {
        let id = UUID()
        let track: Track
        /// Utwór dołożony jako propozycja, a nie wybrany przez użytkownika.
        let auto: Bool
    }

    let clock = PlaybackClock()
    @Published private(set) var queue: [QueueItem] = []
    @Published private(set) var index = -1
    @Published private(set) var station: Station?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var error = ""
    @Published private(set) var shuffle = false
    @Published private(set) var repeatMode = RepeatMode.off

    private let store: Store
    /// Skąd brać adres utworu i propozycje; testy podstawiają tu własne pliki.
    private let resolve: (String) async throws -> URL
    private let related: (String) async throws -> [Track]
    private var main = AVPlayer()
    private var tail: AVPlayer?
    private var tailStarted: Date?
    private var tailFade = 4.0
    private var order: [UUID] = []
    private var token = 0
    private var ended = false
    private var retried = false
    private var skipped = 0
    private var started = false
    private var reconnects: [Date] = []
    private var pausedAt: Date?
    private var resumeAfterInterruption = false
    private var artwork: (url: String, image: MPMediaItemArtwork)?
    private var prefetching: String?
    private var background = UIBackgroundTaskIdentifier.invalid

    private var suggesting = false
    private var suggestSeed: UUID?
    private var suggestTries = 0
    private var suggestAfter = Date.distantPast

    var current: QueueItem? { queue.indices.contains(index) ? queue[index] : nil }
    var isTrack: Bool { station == nil && current != nil }
    var isEmpty: Bool { station == nil && current == nil }
    var title: String { station?.name ?? current?.track.title ?? "" }
    var artist: String { station != nil ? "Radio" : current?.track.artist ?? "" }
    var artURL: String { station?.logo ?? current?.track.thumb ?? "" }

    init(store: Store,
         resolve: @escaping (String) async throws -> URL = { try await YouTubeMusic.shared.streamURL($0) },
         related: @escaping (String) async throws -> [Track] = { try await YouTubeMusic.shared.related($0) }) {
        self.store = store
        self.resolve = resolve
        self.related = related
        super.init()
        setUpRemoteCommands()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(itemEnded(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        nc.addObserver(self, selector: #selector(itemEnded(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        Task { [weak self] in
            var n = 0
            while let self {
                try? await Task.sleep(nanoseconds: 100_000_000)
                self.tick()
                n += 1
                if n % 10 == 0 { self.autoplayTick() }
            }
        }
    }

    // MARK: sterowanie

    /// `restAuto`: poza utworem startowym reszta to propozycje (miks).
    func play(_ tracks: [Track], at start: Int = 0, restAuto: Bool = false) {
        guard tracks.indices.contains(start) else { return }
        dropTail()
        queue = tracks.enumerated().map { QueueItem(track: $1, auto: restAuto && $0 != start) }
        suggestSeed = nil
        skipped = 0
        if shuffle { reshuffle(first: queue[start].id) }
        begin(start)
    }

    /// Pojedynczy wybrany utwór: przy autoodtwarzaniu dalej lecą podobne, bez niego reszta listy.
    func playPicked(_ tracks: [Track], at i: Int) {
        guard tracks.indices.contains(i) else { return }
        if store.autoplay && repeatMode == .off { play([tracks[i]]) } else { play(tracks, at: i) }
    }

    /// Dodaje utwory na koniec kolejki (przed propozycjami). Zwraca false, gdy zamiast tego zaczęło je grać.
    @discardableResult
    func enqueue(_ tracks: [Track]) -> Bool {
        guard isTrack, !ended else { play(tracks); return false }
        let items = tracks.map { QueueItem(track: $0, auto: false) }
        let after = index + 1
        let at = queue[after...].firstIndex(where: \.auto) ?? queue.count
        queue.insert(contentsOf: items, at: at)
        if shuffle { order += items.map(\.id) }
        return true
    }

    func play(_ s: Station) {
        dropTail()
        queue = []
        index = -1
        reconnects = []
        station = s
        connect(s)
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        dropTail()
        begin(i)
    }

    func toggle() { isPlaying ? pause() : resume() }

    func pause() {
        isPlaying = false
        pausedAt = Date()
        main.pause()
        tail?.pause()
        updateNowPlaying()
    }

    func resume() {
        guard !isEmpty else { return }
        if let s = station {
            // po dłuższej pauzie łączymy się od nowa, żeby radio grało na żywo, a nie z bufora
            if !error.isEmpty || main.currentItem == nil || Date().timeIntervalSince(pausedAt ?? .distantPast) > 5 { connect(s); return }
        } else if !error.isEmpty || ended || (main.currentItem == nil && !isLoading) {
            begin(index)
            return
        }
        isPlaying = true
        activateSession()
        main.play()
        tail?.play()
        updateNowPlaying()
    }

    func stop() {
        token += 1
        dropTail()
        replaceItem(nil)
        queue = []
        index = -1
        station = nil
        isPlaying = false
        isLoading = false
        error = ""
        clock.position = 0
        clock.duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        endBackground()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func next() {
        guard let n = neighbour(1) else { return }
        dropTail()
        begin(n)
    }

    func previous() {
        guard let n = neighbour(-1) else { seek(0); return }
        dropTail()
        begin(n)
    }

    func seek(_ seconds: Double) {
        guard isTrack else { return }
        if ended { begin(index); return }
        dropTail()
        clock.position = seconds
        main.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
    }

    func toggleShuffle() {
        shuffle.toggle()
        if shuffle, let c = current { reshuffle(first: c.id) }
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: kolejność

    private func reshuffle(first: UUID) {
        order = [first] + queue.map(\.id).filter { $0 != first }.shuffled()
    }

    private func neighbour(_ step: Int) -> Int? {
        guard let c = current else { return nil }
        let ids = shuffle ? order : queue.map(\.id)
        guard let at = ids.firstIndex(of: c.id) else { return nil }
        var n = at + step
        if !ids.indices.contains(n) {
            guard repeatMode == .all else { return nil }
            n = (n + ids.count) % ids.count
        }
        return queue.firstIndex { $0.id == ids[n] }
    }

    // MARK: ładowanie

    private func activateSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default)
        try? s.setActive(true)
    }

    /// Między utworami nic nie gra, a system uśpiłby aplikację przed pobraniem adresu.
    private func beginBackground() {
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endBackground() }
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func replaceItem(_ item: AVPlayerItem?) {
        started = false
        main.pause()
        main.replaceCurrentItem(with: item)
    }

    private func begin(_ i: Int, isRetry: Bool = false) {
        guard queue.indices.contains(i) else { return }
        token += 1
        let t = token
        index = i
        station = nil
        ended = false
        retried = isRetry
        error = ""
        isPlaying = true
        isLoading = true
        let item = queue[i]
        clock.position = 0
        clock.duration = Double(item.track.durationSec)
        if !isRetry { store.played(item.track, auto: item.auto) }
        replaceItem(nil)
        activateSession()
        beginBackground()
        updateNowPlaying()
        loadArtwork()
        Task {
            do {
                let url = try await resolve(item.track.id)
                guard t == token else { return }
                attach(AVPlayerItem(url: url), volume: 0)
            } catch {
                guard t == token else { return }
                failed(error.localizedDescription)
            }
        }
    }

    private func connect(_ s: Station) {
        token += 1
        let t = token
        ended = false
        error = ""
        isPlaying = true
        isLoading = true
        clock.position = 0
        clock.duration = 0
        replaceItem(nil)
        activateSession()
        beginBackground()
        updateNowPlaying()
        loadArtwork()
        Task {
            let real = await RadioBrowser.resolve(s.url)
            guard t == token else { return }
            guard let url = URL(string: real) else { failed("Nieprawidłowy adres stacji"); return }
            var options: [String: Any] = [:]
            // OpenFM sprawdza, skąd przychodzi zapytanie
            if let h = url.host, h.hasSuffix("open.fm") || h.hasSuffix("reconv.pl") {
                options["AVURLAssetHTTPHeaderFieldsKey"] = ["Referer": "https://open.fm/", "Origin": "https://open.fm"]
            }
            attach(AVPlayerItem(asset: AVURLAsset(url: url, options: options)), volume: 1)
        }
    }

    private func attach(_ item: AVPlayerItem, volume: Float) {
        replaceItem(item)
        main.volume = volume
        if isPlaying { main.play() }
    }

    private func failed(_ message: String) {
        if station != nil {
            if reconnect() { return }
        } else if let c = current {
            // adres mógł wygasnąć: jedna próba ze świeżym
            if !retried {
                let i = index
                let t = token
                Task {
                    await YouTubeMusic.shared.forgetURL(c.track.id)
                    if t == token { begin(i, isRetry: true) }
                }
                return
            }
            // propozycja, której nie da się odtworzyć, nie może zatrzymać muzyki
            if c.auto, skipped < 3, let n = neighbour(1) {
                skipped += 1
                begin(n)
                return
            }
        }
        error = message
        isPlaying = false
        isLoading = false
        replaceItem(nil)
        endBackground()
        updateNowPlaying()
    }

    /// Radio: ponowne połączenie, najwyżej 3 razy na minutę.
    private func reconnect() -> Bool {
        guard let s = station, isPlaying else { return false }
        reconnects.removeAll { Date().timeIntervalSince($0) > 60 }
        guard reconnects.count < 3 else { return false }
        reconnects.append(Date())
        connect(s)
        return true
    }

    // MARK: przebieg odtwarzania

    private func tick() {
        fadeTail()
        guard let item = main.currentItem else { return }
        if item.status == .failed {
            let message = item.error?.localizedDescription ?? "Nie udało się odtworzyć"
            replaceItem(nil)
            failed(message)
            return
        }
        let playingNow = main.timeControlStatus == .playing
        let loading = isPlaying && !playingNow
        if loading != isLoading { isLoading = loading }
        if playingNow, !started {
            started = true
            retried = false
            skipped = 0
            endBackground()
            updateNowPlaying()
        }
        guard isTrack, let c = current else { return }

        let pos = main.currentTime().seconds
        guard pos.isFinite else { return }
        // AVPlayer potrafi podać podwojoną długość plików z YouTube, dlatego wierzymy długości z wyszukiwarki
        var dur = item.duration.seconds
        let known = Double(c.track.durationSec)
        if !dur.isFinite || dur <= 0 { dur = known } else if known > 0, dur > known * 1.5 { dur = known }
        if abs(clock.position - pos) >= 0.25 { clock.position = pos }
        if abs(clock.duration - dur) >= 0.5 { clock.duration = dur; updateNowPlaying() }
        guard isPlaying, playingNow, dur > 0 else { return }

        let remaining = dur - pos
        let fade = min(4, dur / 3)
        if tailStarted == nil { main.volume = Float(min(1, max(0, pos / 1.5))) }
        if remaining <= 0.05 { advance(); return }
        guard repeatMode != .one, let n = neighbour(1), n != index else { return }
        let nextId = queue[n].track.id
        if remaining < 25, prefetching != nextId {
            prefetching = nextId
            Task { _ = try? await resolve(nextId) }
        }
        if remaining <= fade, tail == nil {
            // końcówka gra dalej w drugim odtwarzaczu, a główny od razu startuje z następnym utworem
            tail = main
            tailFade = max(0.5, remaining)
            tailStarted = nil
            main = AVPlayer()
            begin(n)
        }
    }

    private func fadeTail() {
        guard let t = tail else { return }
        if tailStarted == nil {
            guard started else {
                if t.timeControlStatus != .playing, isPlaying { dropTail() }
                return
            }
            tailStarted = Date()
        }
        let k = Date().timeIntervalSince(tailStarted ?? Date()) / tailFade
        if k >= 1 { dropTail(); main.volume = 1; return }
        t.volume = Float(1 - k)
        main.volume = Float(k)
    }

    private func dropTail() {
        tail?.pause()
        tail?.replaceCurrentItem(with: nil)
        tail = nil
        tailStarted = nil
    }

    private func advance() {
        if repeatMode == .one || (repeatMode == .all && queue.count == 1) {
            main.seek(to: .zero)
            main.play()
            clock.position = 0
            updateNowPlaying()
        } else if let n = neighbour(1) {
            begin(n)
        } else {
            token += 1
            ended = true
            isPlaying = false
            isLoading = false
            replaceItem(nil)
            if store.autoplay { beginBackground() } // propozycje mogą jeszcze dojść
            updateNowPlaying()
        }
    }

    @objc nonisolated private func itemEnded(_ n: Notification) {
        let item = n.object as? AVPlayerItem
        let failure = (n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
        let isFailure = n.name == .AVPlayerItemFailedToPlayToEndTime
        Task { @MainActor in
            guard let item, item === self.main.currentItem else { return }
            if isFailure || self.station != nil {
                self.failed(failure ?? "Stacja przerwała nadawanie")
            } else {
                self.advance()
            }
        }
    }

    // MARK: autoodtwarzanie podobnych

    private var wantsMore: Bool {
        store.autoplay && isTrack && repeatMode == .off && error.isEmpty && (isPlaying || ended) && neighbour(1) == nil
    }

    private func autoplayTick() {
        guard !suggesting, wantsMore, let seed = current else { return }
        if seed.id != suggestSeed {
            suggestSeed = seed.id
            suggestTries = 0
            suggestAfter = .distantPast
        }
        guard suggestTries < 4, Date() >= suggestAfter else {
            if ended { endBackground() }
            return
        }
        suggestTries += 1
        suggesting = true
        Task {
            let found = (try? await related(seed.track.id)) ?? []
            suggesting = false
            suggestAfter = Date().addingTimeInterval(Double(5 * suggestTries * suggestTries))
            // w międzyczasie użytkownik mógł zmienić kolejkę albo wyłączyć autoodtwarzanie
            guard wantsMore, current?.id == seed.id else { return }
            let queued = Set(queue.map(\.track.id))
            let recent = Set(store.history.prefix(40).map(\.id))
            let fresh = found.filter { !queued.contains($0.id) }
            let unheard = fresh.filter { !recent.contains($0.id) }
            let add = (unheard.isEmpty ? fresh : unheard).prefix(10).map { QueueItem(track: $0, auto: true) }
            guard !add.isEmpty else { return }
            let first = queue.count
            queue += add
            if shuffle { order += add.map(\.id) }
            if ended { begin(first) }
        }
    }

    // MARK: system: ekran blokady, przerwania, słuchawki

    private func setUpRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerEngine) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
        }
        on(c.playCommand) { $0.resume() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let t = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(t) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard !isEmpty else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying && started ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: station != nil
        ]
        if station == nil {
            info[MPMediaItemPropertyPlaybackDuration] = clock.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clock.position
        }
        if let a = artwork, a.url == artURL { info[MPMediaItemPropertyArtwork] = a.image }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let c = MPRemoteCommandCenter.shared()
        c.nextTrackCommand.isEnabled = isTrack
        c.previousTrackCommand.isEnabled = isTrack
        c.changePlaybackPositionCommand.isEnabled = isTrack
    }

    private func loadArtwork() {
        let url = artURL
        guard !url.isEmpty, artwork?.url != url else { return }
        Task {
            guard let img = await ImageLoader.shared.load(ImageLoader.large(url)), url == artURL else { return }
            artwork = (url, Self.makeArtwork(img))
            updateNowPlaying()
        }
    }

    /// nonisolated: system woła ten blok z wątku w tle
    nonisolated private static func makeArtwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }

    @objc nonisolated private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        Task { @MainActor in
            if type == .began {
                self.resumeAfterInterruption = self.isPlaying
                if self.isPlaying { self.pause() }
            } else if self.resumeAfterInterruption, options.contains(.shouldResume) {
                self.resumeAfterInterruption = false
                self.resume()
            }
        }
    }

    @objc nonisolated private func routeChanged(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        // wyjęte słuchawki albo rozłączony Bluetooth: cisza zamiast głośnika
        Task { @MainActor in if self.isPlaying { self.pause() } }
    }
}
