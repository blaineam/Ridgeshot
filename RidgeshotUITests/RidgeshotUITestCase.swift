import XCTest
import StoreKitTest

/// Base class for the Ridgeshot XCUITests. Every launch goes through the
/// DEBUG-only `-UITestMode` path (Ridgeshot/UITestMode.swift): wiped
/// defaults, Game Center signed out, silent audio, sway-free rifle, fixed
/// English / US locale. No test sleeps — every wait is on an element or a
/// predicate.
class RidgeshotUITestCase: XCTestCase {

    /// The scheme's StoreKit configuration applies to Run only, so each UI test opens the local store itself.
    private var store: SKTestSession?

    private func openStore() {
        do {
            let session = try SKTestSession(configurationFileNamed: "Ridgeshot")
            session.resetToDefaultState()
            session.disableDialogs = true
            session.clearTransactions()
            store = session
        } catch { XCTFail("the local store did not open: \(error)") }
    }

    var app: XCUIApplication!

    /// SceneKit range mounts are the slow part (seconds on a loaded host),
    /// and a landed shot waits on the bullet-flight cinematic.
    let uiTimeout: TimeInterval = 20
    let sceneTimeout: TimeInterval = 60

    override func setUp() {
        openStore()
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        super.tearDown()
    }

    /// Launch the app in UI-test mode.
    /// - Parameters:
    ///   - route: `-UITestRoute` (menu, game-solo, results, …).
    ///   - age: `-UITestAgeGate` (adult, minor, verifiable-adult, …); nil = undetermined, unverifiable.
    ///   - tutorialSeen: false shows the first-run coachmarks.
    ///   - replay: keep the opponent-shot replay cinematic.
    ///   - keepDefaults: skip the defaults wipe (persistence checks).
    @discardableResult
    func launch(route: String = "menu",
                age: String? = nil,
                tutorialSeen: Bool = true,
                replay: Bool = false,
                keepDefaults: Bool = false,
                extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-UITestMode",
                    "-UITestRoute", route,
                    "-UITestTutorialSeen", tutorialSeen ? "YES" : "NO",
                    "-AppleLanguages", "(en)",
                    "-AppleLocale", "en_US"]
        if let age { args += ["-UITestAgeGate", age] }
        if replay { args += ["-UITestReplay", "YES"] }
        if keepDefaults { args += ["-UITestKeepDefaults", "YES"] }
        args += extraArgs
        app.launchArguments = args
        app.launch()
        self.app = app
        return app
    }

    /// Terminate and relaunch keeping whatever the previous launch persisted.
    @discardableResult
    func relaunchKeepingDefaults(route: String = "menu", age: String? = nil) -> XCUIApplication {
        app.terminate()
        return launch(route: route, age: age, keepDefaults: true)
    }

    // MARK: - Queries

    func text(_ id: String) -> XCUIElement { app.staticTexts[id] }
    func button(_ id: String) -> XCUIElement { app.buttons[id] }

    // MARK: - Waits

    @discardableResult
    func waitFor(_ element: XCUIElement, timeout: TimeInterval? = nil,
                 file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout ?? uiTimeout),
                      "Timed out waiting for \(element)", file: file, line: line)
        return element
    }

    func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval? = nil,
                        file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: timeout ?? uiTimeout), .completed,
                       "\(element) never went away", file: file, line: line)
    }

    /// Wait until `element`'s label equals `label`.
    func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval? = nil,
                      file: StaticString = #filePath, line: UInt = #line) {
        let match = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", label), object: element)
        let result = XCTWaiter().wait(for: [match], timeout: timeout ?? uiTimeout)
        XCTAssertEqual(result, .completed,
                       "Expected label \"\(label)\", got \"\(element.exists ? element.label : "<missing>")\"",
                       file: file, line: line)
    }

    func waitUntilSelected(_ element: XCUIElement, timeout: TimeInterval? = nil,
                           file: StaticString = #filePath, line: UInt = #line) {
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND selected == true"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: timeout ?? uiTimeout), .completed,
                       "\(element) never became selected", file: file, line: line)
    }

    // MARK: - Gameplay

    /// Wait for the range to finish loading: the aim indicator shows its
    /// idle prompt once the ShotEngine and SceneKit view are up.
    func waitForRange(file: StaticString = #filePath, line: UInt = #line) {
        waitForLabel(text("game.aimIndicator"), "Press and hold to aim",
                     timeout: sceneTimeout, file: file, line: line)
    }

    /// Press-and-hold in the middle of the screen (the rifle control
    /// surface), then lift to break the shot. 1.2 s covers the ~0.3 s
    /// shoulder ramp with margin; the test-mode rifle never overdraws.
    func fireShot() {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
    }

    /// Integer value of a numeric label (scores).
    func intValue(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> Int {
        guard let value = Int(element.label) else {
            XCTFail("\(element) label \"\(element.label)\" is not an integer", file: file, line: line)
            return .min
        }
        return value
    }

    // MARK: - Menu helpers

    func waitForMenu(file: StaticString = #filePath, line: UInt = #line) {
        waitFor(button("menu.solo"), file: file, line: line)
    }

    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        waitFor(button("menu.settings"), file: file, line: line).tap()
        waitFor(button("settings.done"), file: file, line: line)
    }

    /// Scroll the frontmost scrollable until `element` is hittable (Form
    /// rows below the fold aren't materialised until scrolled to).
    @discardableResult
    func scrollTo(_ element: XCUIElement, maxSwipes: Int = 8,
                  file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < maxSwipes {
            // Drag inside the list: on iPad a swipe on the whole app can miss the sheet.
            let list = app.collectionViews.firstMatch
            if list.exists {
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                    .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)),
                           withVelocity: .slow, thenHoldForDuration: 0.1)
            } else {
                app.swipeUp()
            }
            swipes += 1
        }
        XCTAssertTrue(element.exists && element.isHittable,
                      "Could not scroll to \(element)", file: file, line: line)
        return element
    }

    /// Flip a SwiftUI Form Toggle. Tapping the row's centre lands on the
    /// label (a no-op); tap the switch knob at the trailing edge instead.
    func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func switchValue(_ toggle: XCUIElement) -> String {
        toggle.value as? String ?? ""
    }
}
