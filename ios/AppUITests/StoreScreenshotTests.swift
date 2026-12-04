import XCTest

/// The App Store screenshots, from the fictional showcase library in one language. The counterpart of
/// android/app/src/androidTest/kotlin/com/meetlaud/app/StoreScreenshots.kt, with the same eight screens and names, so
/// `Tools/store-art` turns both into store pictures. Runs only when asked, through `Tools/store-screenshots-ios`,
/// which picks the simulator, the language, and a clean status bar.
@MainActor
final class StoreScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var folder: URL!
    private var regions: [String: [Int]] = [:]

    override func setUp() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["STORE_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_STORE_DIR to take the store screenshots")
        }
        folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        continueAfterFailure = false
        let language = environment["STORE_LANGUAGE"] ?? "en"
        let locale = environment["STORE_LOCALE"] ?? "en_US"
        app = XCUIApplication()
        app.launchArguments = [
            "--fake-capture", "--showcase", "--store", "-recorder.hasSeenConsent", "YES", "-models.hasSeenSetup", "YES",
            "-library.sort", "newest", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
        ]
        // Landscape on iPad, where the sidebar, the list, and the meeting all have room.
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        app.launch()
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private func shoot(_ name: String, settle: UInt32 = 1) throws {
        sleep(settle)
        // In the device's own orientation, so an iPad picture is on its side: Tools/store-screenshots-ios turns it.
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Where the elements with this identifier sit, together, in the screenshot's pixels: the store pictures enlarge
    /// that part. Written next to the screenshots as regions.json, as {"name": [left, top, right, bottom]}.
    private func region(
        _ name: String, _ identifier: String, skip: Int = 0, first: Int = .max, wide: Bool = false, above: CGFloat = 0,
    ) throws {
        let window = app.windows.firstMatch.frame
        let scale = XCUIScreen.main.screenshot().image.scale
        // Only what is on screen, whole: an element scrolled away reports a frame past the edge.
        let frames = app.descendants(matching: .any).matching(identifier: identifier).allElementsBoundByIndex
            .map(\.frame).filter { $0.minY > 0 && $0.maxY < window.maxY && $0.height > 8 }
            .dropFirst(skip).prefix(first)
        guard !frames.isEmpty else { return }
        // A small element, such as a timestamp, stands for its whole row, between the margins of the meeting's column:
        // the whole screen on iPhone, the right of the list on iPad.
        let column = app.descendants(matching: .any)["screen.detail"].firstMatch
        let start = column.exists ? column.frame.minX : 0
        let left = wide ? start + 16 : frames.map(\.minX).min()!
        let right = wide ? window.width - 16 : frames.map(\.maxX).max()!
        let top = frames.map(\.minY).min()! - above
        let bottom = frames.map(\.maxY).max()! + 6
        regions[name] = [left, top, right, bottom].map { Int(($0 * scale).rounded()) }
        let data = try JSONSerialization.data(withJSONObject: regions, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: folder.appendingPathComponent("regions.json"))
    }

    /// The drawer on iPhone, the sidebar on iPad.
    private func select(_ destination: String) {
        let item = app.buttons["drawer.item.\(destination)"]
        // Back to the top of the current section first: a pushed screen hides the drawer's button.
        for _ in 0 ..< 3 where !isPad && !app.buttons["drawer.toggle"].exists {
            app.navigationBars.buttons.firstMatch.tap()
        }
        if !item.waitForExistence(timeout: 1) {
            if app.buttons["drawer.toggle"].exists {
                app.buttons["drawer.toggle"].tap()
            } else {
                app.buttons["ToggleSidebar"].firstMatch.tapWhenReady()
            }
        }
        item.tapWhenReady()
        // Each section keeps what was open in it, such as AI models inside Settings.
        for _ in 0 ..< 3 where !isPad && !app.buttons["drawer.toggle"].waitForExistence(timeout: 1) {
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    private func tab(_ index: Int, of identifier: String) {
        let control = app.segmentedControls[identifier].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), identifier)
        control.buttons.element(boundBy: index).tap()
    }

    func testTakeScreenshots() throws {
        XCTAssertTrue(app.buttons["home.record"].waitForExistence(timeout: 10))
        if isPad {
            // The list's column is too narrow for the calendar card. Beside the list, the meeting's moments, so the
            // first picture is not an empty column.
            app.buttons["home.connect.hide"].tapWhenReady()
            app.buttons["recording.row"].firstMatch.tapWhenReady()
            tab(2, of: "detail.tabs")
        }
        try shoot("01-home")

        let row = app.buttons["recording.row"].firstMatch
        row.tapWhenReady()
        XCTAssertTrue(app.descendants(matching: .any)["screen.detail"].waitForExistence(timeout: 5))
        tab(0, of: "detail.tabs")
        XCTAssertTrue(app.descendants(matching: .any)["summary.task"].firstMatch.waitForExistence(timeout: 5))
        try shoot("03-summary")
        try region("summary", "summary.source", skip: 3, first: 2, wide: true, above: 44)

        tab(1, of: "detail.tabs")
        XCTAssertTrue(app.buttons["speaker.chip"].firstMatch.waitForExistence(timeout: 5))
        try shoot("02-transcript")
        try region("transcript", "transcript.segment", first: 2)

        // The seeded chat about this meeting, with its sources.
        app.buttons["detail.ask"].tapWhenReady()
        XCTAssertTrue(app.buttons["ask.citation"].firstMatch.waitForExistence(timeout: 10))
        try shoot("04-ask", settle: 2)
        try region("ask", "ask.citation")

        app.terminate()
        app.launch()
        select("settings")
        app.buttons["settings.models"].tapWhenReady()
        XCTAssertTrue(app.descendants(matching: .any)["screen.models"].waitForExistence(timeout: 5))
        try shoot("06-models")

        select("tools")
        tab(1, of: "tools.tabs")
        XCTAssertTrue(app.descendants(matching: .any)["template.card"].firstMatch.waitForExistence(timeout: 5))
        try shoot("07-templates")

        select("settings")
        let network = app.buttons["settings.network"]
        _ = network.waitForExistence(timeout: 2)
        app.reveal(network)
        network.tapWhenReady()
        XCTAssertTrue(app.descendants(matching: .any)["screen.network"].waitForExistence(timeout: 5))
        try shoot("08-network")

        select("home")
        app.buttons["home.record"].tapWhenReady()
        XCTAssertTrue(app.buttons["recorder.stop"].waitForExistence(timeout: 5))
        // Long enough for the level meter to fill the screen, as on Android.
        sleep(isPad ? 30 : 24)
        try shoot("05-recording", settle: 0)
    }
}
