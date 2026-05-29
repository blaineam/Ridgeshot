import UIKit

/// Thin wrapper around UIFeedbackGenerator. Single instance lives in the SwiftUI environment.
@MainActor
final class HapticsManager: ObservableObject {

    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "ridgeshot.haptics") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "ridgeshot.haptics") }
    }

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let notification = UINotificationFeedbackGenerator()

    init() {
        prepareAll()
    }

    func prepareAll() {
        [lightImpact, mediumImpact, heavyImpact, rigid, soft].forEach { $0.prepare() }
        notification.prepare()
    }

    func drawStarted() { fire(soft) }
    func fullDrawReached() { fire(mediumImpact) }
    func overdrawWarning() { fire(heavyImpact) }
    func arrowReleased() { fire(rigid) }
    func arrowLanded(score: Int) {
        if score >= 10 { notification.notificationOccurred(.success) }
        else if score == 0 { notification.notificationOccurred(.error) }
        else { fire(mediumImpact) }
    }
    func uiTick() { fire(lightImpact) }
    func uiSelect() { fire(soft) }

    private func fire(_ generator: UIImpactFeedbackGenerator) {
        guard enabled else { return }
        generator.impactOccurred()
    }
}
