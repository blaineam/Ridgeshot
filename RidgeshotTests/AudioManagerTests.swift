import XCTest
import AVFoundation
@testable import Ridgeshot

/// The SFX player pool across AVAudioEngineConfigurationChange.
///
/// Background: the 1.3.5 App Store crash (iPad13,18, iOS 27.0.1, "Role:
/// Non UI" — the app was backgrounded). A configuration change fired while
/// no output hardware was available, so `outputNode.outputFormat(forBus:)`
/// reported a 0 Hz / 0-channel format. `buildSFXPool` handed that straight
/// to `connect(_:to:format:)`, which raises
/// "required condition is false: IsFormatSampleRateAndChannelCountValid(format)"
/// — an NSException, so SIGABRT.
@MainActor
final class AudioManagerTests: XCTestCase {

    /// What the output node reports with no output device: 0 Hz, 0 channels.
    private var noHardwareFormat: AVAudioFormat { AVAudioFormat() }

    func testConfigChangeWithNoOutputHardwareDoesNotAbort() {
        let audio = AudioManager()
        XCTAssertEqual(audio.sfxPlayers.count, 4, "pool built at init")

        // Before the fix this line raised the NSException from the report.
        audio.rebuildSFXPool(connecting: noHardwareFormat)

        XCTAssertTrue(audio.sfxPlayers.isEmpty,
                      "no pool can be connected while the hardware format is unusable")
        XCTAssertNil(audio.sfxFormat)
        XCTAssertGreaterThan(audio.sfxSampleRate, 0,
                             "SFX synthesis never runs at 0 Hz")
    }

    func testPoolComesBackOnTheNextUsableConfigChange() {
        let audio = AudioManager()
        audio.rebuildSFXPool(connecting: noHardwareFormat)
        XCTAssertTrue(audio.sfxPlayers.isEmpty)

        let fortyEight = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        audio.rebuildSFXPool(connecting: fortyEight)

        XCTAssertEqual(audio.sfxPlayers.count, 4)
        XCTAssertEqual(audio.sfxSampleRate, 48_000)
    }

    func testEmptyPoolIsRebuiltLazilyFromTheLiveFormat() {
        let audio = AudioManager()
        audio.rebuildSFXPool(connecting: noHardwareFormat)
        XCTAssertTrue(audio.sfxPlayers.isEmpty)

        // The simulator's output node reports a usable format, so the
        // deferred rebuild (next SFX / next foreground) succeeds.
        audio.ensureSFXPool()

        XCTAssertEqual(audio.sfxPlayers.count, 4)
        XCTAssertNotNil(audio.sfxFormat)
    }

    func testCacheIsResynthesisedWhenThePoolReconnectsAtANewRate() {
        let audio = AudioManager()
        // Whichever rate the simulator runs at, reconnect at the other one.
        let newRate: Double = audio.sfxSampleRate == 48_000 ? 44_100 : 48_000
        audio.rebuildSFXPool(connecting: AVAudioFormat(standardFormatWithSampleRate: newRate, channels: 2)!)

        let deadline = Date().addingTimeInterval(20)
        while audio.cachedSFXRate != newRate && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(audio.cachedSFXRate, newRate,
                       "SFX buffers are re-synthesised at the pool's new connection rate, so they still pass the format check")
    }

    func testUsableForConnectionPolicy() {
        XCTAssertFalse(noHardwareFormat.isUsableForConnection)
        XCTAssertTrue(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!.isUsableForConnection)
        XCTAssertTrue(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!.isUsableForConnection)
    }
}
