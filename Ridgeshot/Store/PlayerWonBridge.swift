import Foundation
import MillerSuite
import RidgeshotCore
import StoreKit

/// Player Won (and Ultimate) subscription coverage, from the shared
/// `_shared/MillerSuite` package. The package's `SuiteAccess` actor verifies
/// Apple's own signed transactions (this app's, plus the ones another suite
/// app left in the shared keychain group); this wrapper only caches its
/// answer into a Bool so the synchronous `PackEntitlementSource` seam stays
/// cheap. Refresh at launch, on foreground and on `Transaction.updates`.
final class PlayerWonEntitlement: PackEntitlementSource, @unchecked Sendable {
    static let bundleID = PackBundle.id
    private let lock = NSLock()
    private var covered: Bool
    private var planBox = PlanBox()
    private let defaults: UserDefaults
    private static let cacheKey = "ridgeshot.playerWon.cached"
    /// Re-reads every source, counting only purchases from these environments, and says whether this game is covered.
    typealias Coverage = @Sendable (Set<SuiteEnvironment>) async -> Bool
    private let coverage: Coverage?
    private let install: @Sendable () async -> SuiteEnvironment?
    private let isDebug: Bool

    var isActive: Bool { lock.withLock { covered } }

    /// The plan in force, as of the last refresh, so the paywall never sells it twice.
    var plan: (tier: SuiteTier?, ownsForGood: Bool) { lock.withLock { covered } ? planBox.value : (nil, false) }

    /// `coverage` is nil when the verifier cannot be built (no bundled Apple
    /// root); the bridge then never unlocks anything, which is the safe side.
    /// `install` says which store this copy came from, nil when that can't be read.
    init(coverage: Coverage?, install: @escaping @Sendable () async -> SuiteEnvironment? = { await InstallEnvironment.current() },
         isDebug: Bool = PlayerWonEntitlement.isDebugBuild, defaults: UserDefaults = .standard) {
        self.coverage = coverage
        self.install = install
        self.isDebug = isDebug
        self.defaults = defaults
        self.covered = defaults.bool(forKey: Self.cacheKey)
    }

    /// Re-reads every source and caches the answer. Returns the new value.
    @discardableResult
    func refresh() async -> Bool {
        guard let coverage else { return isActive }
        let now: Bool
        if isDebug {
            now = await coverage([.production, .sandbox, .xcode])
        } else if let environment = await install() {
            now = await coverage(Self.accepted(by: environment))
        } else {
            // Not known yet: a store purchase counts, and what is unlocked stays for as long as its own purchase lasts.
            now = await coverage(isActive ? [.production, .sandbox] : [.production])
        }
        lock.withLock { covered = now }
        defaults.set(now, forKey: Self.cacheKey)
        return now
    }

    /// An App Store install counts store purchases only. TestFlight and App Review installs run in Apple's sandbox,
    /// where a purchase is a sandbox one, so there it has to unlock too.
    static func accepted(by install: SuiteEnvironment) -> Set<SuiteEnvironment> {
        install == .production ? [.production] : [.production, .sandbox]
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// The owner's private app registry ships inside the app (never in the public MillerSuite
    /// package). If it is somehow missing the catalog is empty: nothing is covered, which fails safe.
    static let catalog: SuiteCatalog = {
        guard let url = Bundle.main.url(forResource: "miller-suite-registry", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? SuiteCatalog(registryJSON: data) else { return SuiteCatalog() }
        return catalog
    }()

    /// Production wiring: Apple Root CA G3 bundled with the app, the shared
    /// keychain access group, this app's own StoreKit subscriptions.
    static func make() -> PlayerWonEntitlement {
        guard let url = Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer"),
              let der = try? Data(contentsOf: url) else {
            return PlayerWonEntitlement(coverage: nil)
        }
        let box = PlanBox()
        let bridge = PlayerWonEntitlement(coverage: { environments in
            let access = SuiteAccess(
                verifier: SuiteVerifier(trust: AppleChainTrust(rootCertificateDER: der),
                                        allowedBundleIDs: catalog.sellingBundleIDs,
                                        acceptedEnvironments: environments),
                stores: [KeychainEntitlementStore(accessGroup: "8ZVSPZYSVF.com.blainemiller.suite",
                                                  service: "com.blainemiller.suite.entitlement"),
                         CloudKitEntitlementStore(containerID: "iCloud.com.blainemiller.suite")],
                own: StoreKitSuiteSource(bundleID: PackBundle.id),
                catalog: catalog)
            await access.refresh()
            let covered = await access.covers(bundleID: bundleID)
            let current = await access.current
            box.value = covered ? (current?.tier, current?.isLifetime == true) : (nil, false)
            return covered
        })
        bridge.planBox = box
        return bridge
    }

    /// Subscription products this game sells: Player Won and Ultimate, monthly
    /// and yearly (`SuiteProductID.sellable(in: .game)`).
    static var sellableProductIDs: [String] {
        StoreKitSuiteSource.productIDs(bundleID: PackBundle.id, family: .game)
    }
}

/// The plan found by the last look, handed from the look itself to the bridge.
private final class PlanBox: @unchecked Sendable {
    private let lock = NSLock()
    private var plan: (tier: SuiteTier?, ownsForGood: Bool) = (nil, false)
    var value: (tier: SuiteTier?, ownsForGood: Bool) {
        get { lock.withLock { plan } }
        set { lock.withLock { plan = newValue } }
    }
}

/// Which App Store this copy was installed from, as Apple signed it.
enum InstallEnvironment {
    static func current() async -> SuiteEnvironment? {
        if case .verified(let app)? = try? await AppTransaction.shared { return map(app.environment) }
        // No app receipt to read: StoreKit still signs each purchase of this copy with the store it was made in.
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result { return map(tx.environment) }
        }
        return nil
    }

    private static func map(_ environment: AppStore.Environment) -> SuiteEnvironment? {
        switch environment {
        case .production: return .production
        case .sandbox: return .sandbox
        case .xcode: return .xcode
        default: return nil
        }
    }
}

enum PackBundle {
    static let id = "com.blainemiller.ridgeshot"
}

// MARK: - Offering the plans

/// Shows the packs and plans on its own, rarely, to someone who keeps playing and has bought nothing (the shared rule: MillerSuite, SuiteOffer.swift).
/// A finished match is the win; the menu is the calm moment, so it can never land on a match or a result.
@MainActor
enum PlansOffer {
    static let center = makeCenter()

    private static func makeCenter() -> SuiteOfferCenter {
        let center = SuiteOfferCenter(
            policy: SuiteOfferPolicy(appID: PackBundle.id, rules: SuiteOfferRules(daysOfUse: 1, wins: 1, repeats: [.init(days: 30, wins: 20), .init(days: 90, wins: 20)])),
            productIDs: PlayerWonEntitlement.sellableProductIDs + PackID.allCases.map(\.productID),
            ownership: {
                let store = PackStore.shared
                await store.refresh()
                return await .check(alreadyPaid: store.hasPaid)
            })
        center.isEnabled = !UITestMode.isActive
        return center
    }
}

extension PackStore {
    /// Whether anything was ever paid for here: the game while it had a price, a pack or a plan. The free pack is not a purchase.
    var hasPaid: Bool { isLegacyBuyer || bundleActive }
}
