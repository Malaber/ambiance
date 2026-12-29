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
        let firstFrame = XCUIScreen.main.screenshot().pngRepresentation
        try await Task.sleep(for: .seconds(17))
        XCTAssertTrue(surface.exists)
        XCTAssertNotEqual(XCUIScreen.main.screenshot().pngRepresentation, firstFrame)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 5))
    }
    #endif

    #if !os(tvOS)
    func testExplicitDownloadDoesNotPlay() {
        let id = "scene.gentle-rain"
        activate(id)
        let play = app.buttons[id]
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
