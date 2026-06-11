import Foundation

/// Queue-until-active gate for events whose handling must not run while
/// the app is backgrounded.
///
/// Crash story: a Game Center turn event arriving while the app was in
/// the background used to start the opponent-shot replay immediately —
/// SceneKit transactions, SCNActions, and SFX from a non-active app.
/// iOS terminates background GPU access ("Background GPU access not
/// permitted"), so the replay had to be DEFERRED, not dropped: the event
/// is queued here and replayed in arrival order the moment the scene
/// phase returns to active.
///
/// Pure logic (no UIKit/SwiftUI) so the queue-until-active behaviour is
/// unit-testable on any platform. Not thread-safe by design — the owner
/// (GameSession, @MainActor) is the only caller.
public final class ScenePhaseGate<Event> {

    /// Whether the app is currently active (foreground, interactive).
    public private(set) var isActive: Bool

    /// Events waiting for the next transition to active.
    private var pending: [Event] = []

    /// Re-entrancy guard: a handler may submit follow-up events or flip
    /// the active flag; the drain loop below handles both without
    /// recursing.
    private var isDraining = false

    private let handler: (Event) -> Void

    public init(isActive: Bool = true, handler: @escaping (Event) -> Void) {
        self.isActive = isActive
        self.handler = handler
    }

    /// Number of events queued waiting for activation.
    public var pendingCount: Int { pending.count }

    /// Submit an event: handled immediately when active, queued while
    /// backgrounded/inactive (and replayed, in order, on activation).
    public func submit(_ event: Event) {
        pending.append(event)
        drainIfActive()
    }

    /// Update the scene-phase flag. Transitioning to active flushes the
    /// queued events in arrival order.
    public func setActive(_ active: Bool) {
        isActive = active
        drainIfActive()
    }

    private func drainIfActive() {
        guard isActive, !isDraining else { return }
        isDraining = true
        // `isActive` re-checked per iteration: a handler may background
        // the gate mid-drain, in which case the remainder stays queued.
        while isActive, !pending.isEmpty {
            let next = pending.removeFirst()
            handler(next)
        }
        isDraining = false
    }
}
