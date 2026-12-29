import XCTest

@MainActor
final class SceneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        #if os(macOS)
        app.launchEnvironment["AMBIANCE_UI_TESTING"] = "1"
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        #else
        app.launchArguments = ["--ui-testing", "-AppleLanguages", "(en)"]
        #endif
        app.launch()
    }

    private func activate(_ id: String) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 12), id)
        #if os(tvOS)
        let remote = XCUIRemote.shared
        for direction: XCUIRemote.Button in [.down, .down, .left, .up, .right] {
            if button.hasFocus { break }
            remote.press(direction)
        }
        XCTAssertTrue(button.hasFocus)
        remote.press(.select)
        #elseif os(macOS)
        button.click()
        #else
        button.tap()
        #endif
    }

    func testStarter() {
        activate("scene.northern-lake")
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 12))
        #if os(tvOS)
        let toggle = app.buttons["player.toggle"]
        XCTAssertGreaterThan(toggle.frame.midY, app.frame.maxY * 0.70)
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 5))
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 5))
        XCUIRemote.shared.press(.menu)
        #else
        activate("player.toggle")
        activate("player.mute")
        activate("player.browse")
        activate("player.expand")
        activate("player.close")
        #endif
        XCTAssertTrue(app.buttons["player.close"].waitForNonExistence(timeout: 5))
        let starter = app.buttons["scene.northern-lake"]
        XCTAssertTrue(starter.waitForExistence(timeout: 5))
        #if os(tvOS)
        XCTAssertTrue(starter.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        #endif
    }

    #if os(tvOS)
    func testVideoKeepsMovingWithControlsHidden() async throws {
        activate("scene.northern-lake")
        let surface = app.buttons["player.surface"]
        XCTAssertTrue(surface.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["player.close"].exists)
        let firstFrame = XCUIScreen.main.screenshot().pngRepresentation
        try await Task.sleep(for: .seconds(17))
        XCTAssertTrue(surface.exists)
        XCTAssertNotEqual(XCUIScreen.main.screenshot().pngRepresentation, firstFrame)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 5))
    }
    #endif

    #if !os(tvOS)
    #if os(iOS)
    func testFitPlaybackInLandscape() {
        app.buttons["gallery.settings"].tap()
        app.buttons["settings.framing"].tap()
        app.buttons["Fit original aspect ratio"].tap()
        app.buttons["Done"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        activate("scene.northern-lake")
        let playPause = app.buttons["player.toggle"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 12))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertGreaterThan(playPause.frame.midY, app.frame.midY)
        XCTAssertTrue(app.frame.contains(playPause.frame))
        activate("player.toggle")
        activate("player.mute")
        XCTAssertEqual(app.buttons["player.mute"].label, "Unmute")
        activate("player.close")
    }

    func testSearchAndShuffleSettings() {
        app.buttons["gallery.settings"].tap()
        let shuffle = app.switches["settings.shuffle"]
        XCTAssertTrue(shuffle.waitForExistence(timeout: 5))
        shuffle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: shuffle)
        wait(for: [enabled], timeout: 5)
        XCTAssertTrue(app.buttons["settings.interval"].exists)
        app.buttons["Done"].tap()

        app.buttons["gallery.origin"].tap()
        app.buttons["Captured"].tap()
        let alaskan = app.buttons["scene.alaskan-aurora"]
        XCTAssertTrue(alaskan.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scene.northern-lake"].exists)

        let search = app.textFields["gallery.search"]
        search.tap()
        search.typeText("Ocean")
        XCTAssertTrue(app.buttons["scene.rugged-ocean-coast"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scene.northern-lake"].exists)
    }
    #endif

    func testExplicitDownloadDoesNotPlay() {
        let id = "scene.gentle-rain"
        activate(id)
        let play = app.buttons[id]
        let downloading = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Downloading"), object: play)
        wait(for: [downloading], timeout: 2)
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Play Gentle Rain", timeout: 5))
        XCTAssertFalse(app.buttons["player.close"].exists)
        activate(id)
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 12))
        activate("player.close")
        activate("favorite.gentle-rain")
        XCTAssertEqual(app.buttons["favorite.gentle-rain"].label, "Remove favorite")
    }
    #endif
}
