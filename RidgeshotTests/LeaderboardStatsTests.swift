import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// Lifetime stats roll-up (`LeaderboardStats.recordMatch`) on an injected
/// store. Note: as of this commit nothing in the app calls `recordMatch`
/// (finishMatch posts via GameCenterManager.submitMatchEnd directly) — the
/// tests pin the helper's contract so wiring it up later is safe.
@MainActor
final class LeaderboardStatsTests: XCTestCase {

    nonisolated(unsafe) private var scratch: ScratchDefaults!
    private var d: UserDefaults { scratch.defaults }

    override func setUp() {
        super.setUp()
        scratch = ScratchDefaults()
    }

    override func tearDown() {
        scratch.tearDown()
        super.tearDown()
    }

    private func match(p1: [Int], p2: [Int],
                       player1: Player = Player(id: "me", displayName: "Me"),
                       player2: Player = Player(id: "them", displayName: "Them")) -> Match {
        var m = Match(format: .classic, player1: player1, player2: player2)
        m.shotsByPlayer[.one] = p1.map { Fixtures.shot(score: $0) }
        m.shotsByPlayer[.two] = p2.map { Fixtures.shot(score: $0) }
        return m
    }

    func testOnlineMatchCountsOnlyTheLocalSlot() {
        let m = match(p1: [10, 10, 5], p2: [11, 11, 11, 11])
        let sub = LeaderboardStats.recordMatch(m, wasLocalWin: nil, localPlayerId: "me", defaults: d)
        XCTAssertEqual(sub.totalShotsAfter, 3)
        XCTAssertEqual(sub.totalBullseyes, 2)
        XCTAssertEqual(sub.bestMatchScore, 25)
        XCTAssertEqual(sub.averageScoreTimes100, 833)  // 25 * 100 / 3

        // Same match from the opponent's device counts THEIR shots.
        let other = ScratchDefaults(); defer { other.tearDown() }
        let theirs = LeaderboardStats.recordMatch(m, wasLocalWin: nil, localPlayerId: "them", defaults: other.defaults)
        XCTAssertEqual(theirs.totalShotsAfter, 4)
        XCTAssertEqual(theirs.totalBullseyes, 4)
        XCTAssertEqual(theirs.bestMatchScore, 44)
    }

    func testPassAndPlayCountsBothSlots() {
        let m = match(p1: [10, 3], p2: [9, 10, 2],
                      player1: .localGuest, player2: .localChallenger)
        let sub = LeaderboardStats.recordMatch(m, wasLocalWin: nil, localPlayerId: "G:unrelated", defaults: d)
        XCTAssertEqual(sub.totalShotsAfter, 5)
        XCTAssertEqual(sub.totalBullseyes, 2, "bullseye = score >= 10")
        XCTAssertEqual(sub.bestMatchScore, 21, "best of the two slots (13 vs 21)")
    }

    func testAverageStartsAtZeroAndAccumulatesAcrossMatches() {
        XCTAssertEqual(LeaderboardStats.averageScoreTimes100(in: d), 0)
        LeaderboardStats.recordMatch(match(p1: [10, 10], p2: []), wasLocalWin: nil, localPlayerId: "me", defaults: d)
        LeaderboardStats.recordMatch(match(p1: [4], p2: []), wasLocalWin: nil, localPlayerId: "me", defaults: d)
        XCTAssertEqual(LeaderboardStats.averageScoreTimes100(in: d), 800)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.totalBullseyes"), 2)
    }

    func testBestMatchScoreOnlyRises() {
        LeaderboardStats.recordMatch(match(p1: [10, 10, 10], p2: []), wasLocalWin: nil, localPlayerId: "me", defaults: d)
        let sub = LeaderboardStats.recordMatch(match(p1: [1], p2: []), wasLocalWin: nil, localPlayerId: "me", defaults: d)
        XCTAssertEqual(sub.bestMatchScore, 30)
    }

    func testWinStreakIncrementsResetsAndKeepsBest() {
        let m = match(p1: [5], p2: [4])
        func record(_ win: Bool?) -> LeaderboardStats.Submission {
            LeaderboardStats.recordMatch(m, wasLocalWin: win, localPlayerId: "me", defaults: d)
        }
        _ = record(true)
        _ = record(true)
        var sub = record(true)
        XCTAssertEqual(sub.bestStreak, 3)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.currentStreak"), 3)
        sub = record(false)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.currentStreak"), 0)
        XCTAssertEqual(sub.bestStreak, 3, "best survives a loss")
        sub = record(nil)   // pass-and-play / iMessage: streak untouched
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.currentStreak"), 0)
        _ = record(true)
        sub = record(true)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.currentStreak"), 2)
        XCTAssertEqual(sub.bestStreak, 3)
    }

    /// The persisted key strings must survive refactors, or an upgrade
    /// silently resets everyone's lifetime stats.
    func testPersistedKeyStringsArePinned() {
        LeaderboardStats.recordMatch(match(p1: [10, 7], p2: []), wasLocalWin: true, localPlayerId: "me", defaults: d)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.bestMatchScore"), 17)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.totalBullseyes"), 1)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.currentStreak"), 1)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.bestStreak"), 1)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.totalShots"), 2)
        XCTAssertEqual(d.integer(forKey: "ridgeshot.stats.totalScore"), 17)
    }

    func testRecordMatchDoesNotTouchStandardDefaultsWhenInjected() {
        let before = UserDefaults.standard.integer(forKey: "ridgeshot.stats.totalShots")
        LeaderboardStats.recordMatch(match(p1: [3, 3, 3], p2: []), wasLocalWin: nil, localPlayerId: "me", defaults: d)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "ridgeshot.stats.totalShots"), before)
    }
}
