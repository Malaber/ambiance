import XCTest

@MainActor
final class SceneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        #if os(tvOS)
        if name.contains("testStarter") {
            app.launchEnvironment["AMBIANCE_KEEP_PLAYER_CONTROLS"] = "1"
        }
        #else
        app.launchEnvironment["AMBIANCE_KEEP_PLAYER_CONTROLS"] = "1"
        #endif
        #if os(macOS)
        app.launchEnvironment["AMBIANCE_UI_TESTING"] = "1"
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        #else
        app.launchArguments = ["--ui-testing", "-AppleLanguages", "(en)"]
        #endif
        #if os(tvOS)
        if name.contains("testRemoteOpensSettingsAndAudioDiagnostics") {
            app.launchArguments = ["--ui-testing", "-AppleLanguages", "(de)"]
        }
        #endif
        app.launch()
        #if os(macOS)
        XCTAssertTrue(app.windows["Ambiance"].waitForExistence(timeout: 12), app.debugDescription)
        #endif
    }

    override func tearDown() async throws {
        #if os(iOS)
        app.terminate()
        #endif
        try await super.tearDown()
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

    func testStoreScreenshot() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AMBIANCE_STORE_SCREENSHOTS"] == "1")
        XCTAssertTrue(app.buttons["scene.northern-lake"].waitForExistence(timeout: 20))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Store gallery"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testStarter() {
        activate("scene.northern-lake")
        #if os(tvOS)
        let toggle = app.buttons["player.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 5))
        XCTAssertGreaterThan(toggle.frame.midY, app.frame.maxY * 0.70)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 5))
        XCUIRemote.shared.press(.menu)
        #else
        activate("player.toggle")
        activate("player.mute")
        activate("player.browse")
        activate("player.expand")
        let preview = app.buttons["player.expand"]
        XCTAssertTrue(preview.waitForNonExistence(timeout: 5), app.debugDescription)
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
    func testRemoteOpensSettingsAndAudioDiagnostics() {
        let remote = XCUIRemote.shared
        let starter = app.buttons["scene.northern-lake"]
        XCTAssertTrue(starter.wait(for: \.hasFocus, toEqual: true, timeout: 12))
        let search = app.textFields["gallery.search"]
        for _ in 0..<8 {
            if search.exists && search.hasFocus { break }
            remote.press(.up)
        }
        XCTAssertTrue(search.hasFocus, app.debugDescription)
        let settings = app.buttons["gallery.settings"]
        remote.press(.right)
        XCTAssertTrue(settings.wait(for: \.hasFocus, toEqual: true, timeout: 8))
        remote.press(.left)
        XCTAssertTrue(search.wait(for: \.hasFocus, toEqual: true, timeout: 8))
        remote.press(.right)
        XCTAssertTrue(settings.wait(for: \.hasFocus, toEqual: true, timeout: 8))
        remote.press(.select)
        let diagnostics = app.buttons["settings.audioDiagnostics"]
        XCTAssertTrue(diagnostics.wait(for: \.hasFocus, toEqual: true, timeout: 8), app.debugDescription)
        XCTAssertEqual(diagnostics.label, "Audiodiagnose")
        let rowIDs = ["audioDiagnostics", "shuffle", "interval", "awake", "framing", "mute", "done"]
        for (index, id) in rowIDs.enumerated() {
            if index > 0 { remote.press(.down) }
            XCTAssertTrue(app.buttons["settings.\(id)"].wait(for: \.hasFocus, toEqual: true, timeout: 8))
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "German Settings focused row - \(id)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        for _ in rowIDs.dropFirst() { remote.press(.up) }
        XCTAssertTrue(diagnostics.wait(for: \.hasFocus, toEqual: true, timeout: 8))
        remote.press(.select)
        XCTAssertTrue(app.buttons["diagnostics.pcm"].waitForExistence(timeout: 8))
        remote.press(.menu)
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 8))
        remote.press(.menu)
        XCTAssertTrue(settings.wait(for: \.hasFocus, toEqual: true, timeout: 8))
    }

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
    private func selectFitFraming() {
        activate("gallery.settings")
        activate("settings.framing")
        activate("Fit original aspect ratio")
        activate("Done")
    }

    func testFitPlaybackInLandscape() {
        selectFitFraming()
        activate("scene.northern-lake")
        let playPause = app.buttons["player.toggle"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 12))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let window = self.app.windows.firstMatch.frame
            let control = playPause.frame
            return window.width > window.height && window.contains(control) &&
                control.midY > window.midY && playPause.isHittable
        }, object: nil)
        wait(for: [settled], timeout: 12)
        activate("player.toggle")
        activate("player.mute")
        XCTAssertEqual(app.buttons["player.mute"].label, "Unmute")
        activate("player.close")
    }

    func testFitControlsWithinCurrentWindow() {
        selectFitFraming()
        activate("scene.northern-lake")
        let close = app.buttons["player.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 12))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(close.frame))
        XCTAssertTrue(close.isHittable)
        activate("player.close")
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    func testAudioDiagnosticsReportsPlaybackAndRating() {
        activate("gallery.settings")
        activate("settings.audioDiagnostics")
        activate("diagnostics.pcm")
        let details = app.staticTexts["diagnostics.details"]
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            details.exists && details.label.contains("PCM 2 ch") && details.label.contains("advanced")
        }, object: nil)
        wait(for: [advanced], timeout: 12)
        let heard = app.buttons["diagnostics.heard"]
        for _ in 0..<4 {
            if heard.isHittable { break }
            app.swipeUp()
        }
        activate("diagnostics.heard")
        activate("diagnostics.results")
        let summary = app.staticTexts["diagnostics.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("Default / PCM tone"))
        XCTAssertTrue(summary.label.contains("Heard"))
        XCTAssertTrue(app.buttons["diagnostics.copy"].exists)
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
        XCTAssertTrue(play.wait(for: \.isEnabled, toEqual: false, timeout: 8),
                      "The scene button must reject duplicate clicks while downloading")
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Play Gentle Rain", timeout: 20))
        XCTAssertFalse(app.buttons["player.close"].exists)
        activate(id)
        XCTAssertTrue(app.buttons["player.toggle"].waitForExistence(timeout: 12))
        activate("player.close")
        activate("favorite.gentle-rain")
        XCTAssertEqual(app.buttons["favorite.gentle-rain"].label, "Remove favorite")
    }
    #endif
}
