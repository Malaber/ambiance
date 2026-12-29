import Foundation
import XCTest
@testable import AmbianceCore

final class CoreTests: XCTestCase {
    let lake = #"{"id":"lake","title":"lake","detail":"water","poster":"lake.jpg","category":"night","path":"lake.mp4","bytes":42,"duration":2}"#
    func testCatalog() throws {
        func parse(_ records: [String]) throws -> [AmbienceScene] {
            try AmbienceScene.catalog(Data("[\(records.joined(separator: ","))]".utf8))
        }
        let rain = lake.replacingOccurrences(of: "lake", with: "rain")
            .replacingOccurrences(of: "{", with: #"{"pack":"Rain","#)
        XCTAssertEqual(try parse([lake, rain]).map(\.id), ["lake", "rain"])
        XCTAssertThrowsError(try parse([]))
        XCTAssertThrowsError(try parse([lake, lake]))
        XCTAssertThrowsError(try parse([rain, rain.replacingOccurrences(of: "rain", with: "storm")]))
        for path in ["../path", "/absolute", "LAKE.mp4"] {
            XCTAssertThrowsError(try parse([lake, rain.replacingOccurrences(of: "rain.mp4", with: path)]))
        }
    }

    func testSceneSearchCombinesOriginSubjectAndLocalizedTerms() throws {
        let tagged = lake.replacingOccurrences(of: "{", with: #"{"subjects":["Lakes","Night"],"origin":"Rendered","#)
        let scene = try XCTUnwrap(AmbienceScene.catalog(Data("[\(tagged)]".utf8)).first)
        XCTAssertTrue(scene.matches(subject: "Night", origin: "Rendered", words: ["lake", "Polarlicht"], labels: ["Polarlicht"]))
        XCTAssertFalse(scene.matches(subject: "Night", origin: "Captured", words: [], labels: []))
        XCTAssertFalse(scene.matches(subject: "Ocean", origin: nil, words: [], labels: []))
    }

    func testPersistence() throws {
        var p = Preferences()
        XCTAssertEqual(Preferences.restore(Data("bad".utf8)), p)
        XCTAssertEqual(Preferences.restore(nil), p)
        p.toggleFavorite("lake")
        p.muted = true
        p.lastPlayed = "rain"
        p.fill = false
        p.keepAwake = false
        let data = try JSONEncoder().encode(p)
        XCTAssertEqual(Preferences.restore(data), p)
        p.toggleFavorite("lake")
        XCTAssertTrue(p.favorites.isEmpty)
        let future = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "1", with: "2")
        XCTAssertEqual(Preferences.restore(Data(future.utf8)), Preferences())
    }

    func testInterruptedTransferAndLateCallbacks() throws {
        var state = MediaState()
        state.local = .absent
        XCTAssertFalse(state.playable)
        let first = try XCTUnwrap(state.begin())
        XCTAssertNil(state.begin())
        state.update(.paused, for: first)
        state.update(.idle, for: first)
        let retry = try XCTUnwrap(state.begin())
        state.update(.downloading(0.5), for: retry)
        state.update(.failed("offline"), for: first)
        XCTAssertEqual(state.transfer, .downloading(0.5))
        state.update(.failed("storage"), for: retry)
        state.update(.queued, for: retry)
        XCTAssertFalse(state.transfer.busy)
    }

    func testFailedUpdatePreservesPlaybackAndPausedHoldBlocksRemoval() throws {
        var state = MediaState()
        state.local = .ready
        let update = try XCTUnwrap(state.begin())
        XCTAssertTrue(state.playable)
        XCTAssertNil(state.begin(removal: true))
        state.update(.failed("offline"), for: update)
        XCTAssertTrue(state.playable)
        state.held = true
        XCTAssertNil(state.begin(removal: true))
        state.held = false
        let token = try XCTUnwrap(state.begin(removal: true))
        XCTAssertFalse(state.playable)
        XCTAssertNil(state.begin())
        state.update(.idle, for: token)
        state.local = .unreadable
        XCTAssertTrue(state.removable)
        XCTAssertFalse(state.playable)
    }
}
