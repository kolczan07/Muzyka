import AVFoundation
import XCTest
@testable import Muzyka

/// Kolejka, crossfade i autoodtwarzanie na krótkich plikach zrobionych na miejscu, bez sieci.
@MainActor
final class PlayerTests: XCTestCase {
    private func tone(_ name: String, seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1))
        let frames = AVAudioFrameCount(22050 * seconds)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = sin(Float(i) * 0.12) * 0.1 }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    private func track(_ id: String, _ seconds: Int) -> Track { Track(id: id, title: id, artist: "Test", thumb: "", durationSec: seconds) }

    private func engine(_ files: [String: URL], autoplay: Bool = false, related: [Track] = []) throws -> (PlayerEngine, Store) {
        let store = Store(defaults: try XCTUnwrap(UserDefaults(suiteName: "test-\(UUID().uuidString)")))
        store.autoplay = autoplay
        return (PlayerEngine(store: store, resolve: { id in
            guard let u = files[id] else { throw AppError("brak pliku") }
            return u
        }, related: { _ in related }), store)
    }

    private func wait(_ seconds: Double, until done: () -> Bool) async throws -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return done()
    }

    func testPlaysThroughQueueAndStops() async throws {
        let (e, store) = try engine(["a": tone("a", seconds: 5), "b": tone("b", seconds: 5)])
        e.play([track("a", 5), track("b", 5)])
        let moved = try await wait(20) { e.current?.track.id == "b" }
        XCTAssertTrue(moved)
        XCTAssertTrue(e.isPlaying)
        let finished = try await wait(20) { !e.isPlaying }
        XCTAssertTrue(finished)
        XCTAssertEqual(e.error, "")
        XCTAssertEqual(store.history.map(\.id), ["b", "a"])
        e.stop()
    }

    /// Długość z pliku dwa razy większa od prawdziwej: przejście ma nastąpić według tej z wyszukiwarki.
    func testWrongFileLength() async throws {
        let (e, _) = try engine(["a": tone("a", seconds: 12), "b": tone("b", seconds: 5)])
        e.play([track("a", 6), track("b", 5)])
        let moved = try await wait(9) { e.current?.track.id == "b" }
        XCTAssertTrue(moved)
        e.stop()
    }

    func testAutoplayAddsSimilar() async throws {
        let (e, store) = try engine(["a": tone("a", seconds: 4), "x": tone("x", seconds: 5)], autoplay: true, related: [track("x", 5)])
        e.play([track("a", 4)])
        let moved = try await wait(20) { e.current?.track.id == "x" }
        XCTAssertTrue(moved)
        XCTAssertEqual(e.current?.auto, true)
        XCTAssertEqual(store.picks.map(\.id), ["a"])
        e.stop()
    }

    func testPauseSeekAndRepeatOne() async throws {
        let (e, _) = try engine(["a": tone("a", seconds: 6)])
        e.cycleRepeat(); e.cycleRepeat()
        XCTAssertEqual(e.repeatMode, .one)
        e.play([track("a", 6)])
        let started = try await wait(10) { e.clock.position > 0.5 }
        XCTAssertTrue(started)
        e.pause()
        let at = e.clock.position
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertEqual(e.clock.position, at, accuracy: 0.4)
        e.seek(5)
        e.resume()
        let looped = try await wait(6) { e.isPlaying && e.clock.position > 0.3 && e.clock.position < 3 }
        XCTAssertTrue(looped)
        e.stop()
        XCTAssertTrue(e.isEmpty)
    }

    func testBrokenTrackShowsError() async throws {
        let (e, _) = try engine([:])
        e.play([track("a", 5)])
        let failed = try await wait(5) { !e.error.isEmpty }
        XCTAssertTrue(failed)
        XCTAssertFalse(e.isPlaying)
        e.stop()
    }

    func testEnqueueGoesBeforeSuggestions() throws {
        let (e, _) = try engine([:])
        e.play([track("a", 5), track("s", 5)], restAuto: true)
        XCTAssertTrue(e.enqueue([track("b", 5)]))
        XCTAssertEqual(e.queue.map(\.track.id), ["a", "b", "s"])
        e.toggleShuffle()
        XCTAssertEqual(e.current?.track.id, "a")
        e.stop()
    }
}
