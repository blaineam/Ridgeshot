import XCTest
@testable import RidgeshotCore

/// Regression tests for the background-crash fix: Game Center turn events
/// (which start SceneKit replays + audio) must be QUEUED while the app is
/// inactive and replayed in order on activation — never handled while
/// backgrounded, where SceneKit GPU work is fatal.
final class ScenePhaseGateTests: XCTestCase {

    func testActiveGateHandlesImmediately() {
        var handled: [Int] = []
        let gate = ScenePhaseGate<Int>(isActive: true) { handled.append($0) }
        gate.submit(1)
        gate.submit(2)
        XCTAssertEqual(handled, [1, 2])
        XCTAssertEqual(gate.pendingCount, 0)
    }

    func testInactiveGateQueuesInsteadOfHandling() {
        var handled: [Int] = []
        let gate = ScenePhaseGate<Int>(isActive: false) { handled.append($0) }
        gate.submit(1)
        gate.submit(2)
        XCTAssertTrue(handled.isEmpty, "no replay work may start while backgrounded")
        XCTAssertEqual(gate.pendingCount, 2)
    }

    func testActivationFlushesQueuedEventsInArrivalOrder() {
        var handled: [Int] = []
        let gate = ScenePhaseGate<Int>(isActive: false) { handled.append($0) }
        gate.submit(10)
        gate.submit(20)
        gate.submit(30)
        gate.setActive(true)
        XCTAssertEqual(handled, [10, 20, 30])
        XCTAssertEqual(gate.pendingCount, 0)
    }

    func testDeactivationStopsHandlingAgain() {
        var handled: [Int] = []
        let gate = ScenePhaseGate<Int>(isActive: true) { handled.append($0) }
        gate.submit(1)
        gate.setActive(false)
        gate.submit(2)
        XCTAssertEqual(handled, [1])
        XCTAssertEqual(gate.pendingCount, 1)
        gate.setActive(true)
        XCTAssertEqual(handled, [1, 2])
    }

    func testRepeatedActivationDoesNotDoubleHandle() {
        var handled: [Int] = []
        let gate = ScenePhaseGate<Int>(isActive: false) { handled.append($0) }
        gate.submit(7)
        gate.setActive(true)
        gate.setActive(true)
        gate.setActive(false)
        gate.setActive(true)
        XCTAssertEqual(handled, [7])
    }

    func testHandlerSubmittingFollowUpEventDoesNotRecurse() {
        var handled: [Int] = []
        var gate: ScenePhaseGate<Int>!
        gate = ScenePhaseGate<Int>(isActive: true) { value in
            handled.append(value)
            if value == 1 { gate.submit(2) }
        }
        gate.submit(1)
        XCTAssertEqual(handled, [1, 2])
        XCTAssertEqual(gate.pendingCount, 0)
    }

    func testHandlerBackgroundingMidDrainKeepsRemainderQueued() {
        var handled: [Int] = []
        var gate: ScenePhaseGate<Int>!
        gate = ScenePhaseGate<Int>(isActive: false) { value in
            handled.append(value)
            if value == 1 { gate.setActive(false) }
        }
        gate.submit(1)
        gate.submit(2)
        gate.setActive(true)
        XCTAssertEqual(handled, [1], "drain must stop when a handler re-backgrounds the gate")
        XCTAssertEqual(gate.pendingCount, 1)
        gate.setActive(true)
        XCTAssertEqual(handled, [1, 2])
    }
}
