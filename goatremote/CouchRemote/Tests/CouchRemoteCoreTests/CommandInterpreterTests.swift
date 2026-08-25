import XCTest
@testable import CouchRemoteCore

final class CommandInterpreterTests: XCTestCase {
    let interpreter = CommandInterpreter()

    func testOpenYouTube() {
        XCTAssertEqual(
            interpreter.interpret("Go to YouTube in a new tab"),
            .openURL(URL(string: "https://www.youtube.com")!)
        )
    }

    func testOpenTerminal() {
        XCTAssertEqual(interpreter.interpret("Open terminal"), .openApp("Terminal"))
    }

    func testSearchSpotify() {
        let intent = interpreter.interpret("Search for Tame Impala on Spotify")
        guard case .openURL(let url) = intent else { return XCTFail("\(intent)") }
        XCTAssertTrue(url.absoluteString.contains("open.spotify.com/search"))
        XCTAssertTrue(url.absoluteString.contains("Tame") || url.absoluteString.lowercased().contains("tame"))
    }

    func testNewTab() {
        XCTAssertEqual(interpreter.interpret("Open a new tab in Chrome"), .keystroke(keys: "cmd+t", times: 1))
    }

    func testThirdTab() {
        XCTAssertEqual(interpreter.interpret("Switch to the third tab"), .keystroke(keys: "cmd+3", times: 1))
    }

    func testUndoThrice() {
        XCTAssertEqual(interpreter.interpret("Press cmd+z 3 times"), .keystroke(keys: "cmd+z", times: 3))
    }

    func testFullscreenAndEscape() {
        XCTAssertEqual(interpreter.interpret("Fullscreen"), .keystroke(keys: "ctrl+cmd+f", times: 1))
        XCTAssertEqual(interpreter.interpret("Press escape"), .keystroke(keys: "escape", times: 1))
    }

    func testSystemSettings() {
        XCTAssertEqual(interpreter.interpret("Open system settings"), .openApp("System Settings"))
    }

    func testDictationFallback() {
        XCTAssertEqual(
            interpreter.interpret("the cat sat on the mat"),
            .type("the cat sat on the mat")
        )
    }

    func testVisionCommandsStayUnsupported() {
        guard case .unsupported = interpreter.interpret("Click the pink elephant") else {
            return XCTFail("vision command should not pretend to work")
        }
    }

    func testScroll() {
        XCTAssertEqual(interpreter.interpret("Scroll down"), .scroll(dx: 0, dy: -8))
    }
}
