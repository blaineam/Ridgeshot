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
    private var held: (tier: SuiteTier?, ownsForGood: Bool) = (nil, false)
    private let defaults: UserDefaults
    private static let cacheKey = "ridgeshot.playerWon.cached"
    private let access: SuiteAccess?

    var isActive: Bool { lock.withLock { covered } }

    /// The plan in force, as of the last refresh, so the paywall never sells it twice.
    var plan: (tier: SuiteTier?, ownsForGood: Bool) { lock.withLock { held } }

    /// `access` is nil when the verifier cannot be built (no bundled Apple
    /// root); the bridge then never unlocks anything, which is the safe side.
    init(access: SuiteAccess?, defaults: UserDefaults = .standard) {
        self.access = access
        self.defaults = defaults
        self.covered = defaults.bool(forKey: Self.cacheKey)
    }

    /// Re-reads every source and caches the answer. Returns the new value.
    @discardableResult
    func refresh() async -> Bool {
        guard let access else { return isActive }
        await access.refresh()
        let now = await access.covers(bundleID: Self.bundleID)
        let current = await access.current
        let plan: (tier: SuiteTier?, ownsForGood: Bool) = now ? (current?.tier, current?.isLifetime == true) : (nil, false)
        lock.withLock { covered = now; held = plan }
        defaults.set(now, forKey: Self.cacheKey)
        return now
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
            return PlayerWonEntitlement(access: nil)
        }
        #if DEBUG
        let environments: Set<SuiteEnvironment> = [.production, .sandbox, .xcode]
        #else
        // TestFlight purchases are sandbox transactions; allowing them keeps
        // review and beta builds testable, and a sandbox entitlement can only
        // be minted by Apple's sandbox, never by a production purchase.
        let environments: Set<SuiteEnvironment> = [.production, .sandbox]
        #endif
        let verifier = SuiteVerifier(trust: AppleChainTrust(rootCertificateDER: der),
                                     allowedBundleIDs: catalog.sellingBundleIDs,
                                     acceptedEnvironments: environments)
        let access = SuiteAccess(
            verifier: verifier,
            stores: [KeychainEntitlementStore(accessGroup: "8ZVSPZYSVF.com.blainemiller.suite",
                                                  service: "com.blainemiller.suite.entitlement"),
                     CloudKitEntitlementStore(containerID: "iCloud.com.blainemiller.suite")],
            own: StoreKitSuiteSource(bundleID: PackBundle.id),
            catalog: catalog)
        return PlayerWonEntitlement(access: access)
    }

    /// Subscription products this game sells: Player Won and Ultimate, monthly
    /// and yearly (`SuiteProductID.sellable(in: .game)`).
    static var sellableProductIDs: [String] {
        StoreKitSuiteSource.productIDs(bundleID: PackBundle.id, family: .game)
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
