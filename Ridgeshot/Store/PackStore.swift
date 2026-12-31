//
//  PackStore.swift
//  Ridgeshot
//
//  Optional one-time packs. Every board, mode, scene and leaderboard is free;
//  a pack adds cosmetic gear or a curated range. See RidgeshotCore/Packs.
//
//  Unlock sources, any one is enough:
//    * the pack was bought (non-consumable, family shareable);
//    * it is the player's one free pick (keychain + iCloud key-value store);
//    * a Player Won subscription covers every pack while it lasts.
//
//  Owner rule (2026-12-10): Ridgeshot was a $4.99 paid app. Anyone who PAID
//  keeps everything that is live today (all of it is free for everyone), and
//  every new pack costs money for everyone. The grandfathering flag is
//  recorded from AppTransaction so a future change cannot forget them.
//

import Foundation
import StoreKit
import MillerSuite
import RidgeshotCore

struct PackOffer: Equatable, Identifiable {
    let id: String          // product id
    let displayName: String
    let displayPrice: String
    /// Billing facts for a subscription, read from StoreKit (never hard-coded):
    /// App Review 3.1.2(c) wants the trial length, the price billed after it
    /// and the renewal terms next to the subscribe button.
    var billing: Billing? = nil

    struct Billing: Equatable {
        enum Period: Equatable { case monthly, yearly }
        let period: Period
        let trialDays: Int
    }
}

/// Where entitlement facts come from, so tests can drive the store.
protocol PackStoreSource {
    func originalAppVersion() async -> String?
    func ownedProductIDs() async -> Set<String>
    func offers(for ids: [String]) async -> [PackOffer]
    func purchase(_ productID: String) async throws -> Bool
    func sync() async
}

struct StoreKitPackSource: PackStoreSource {
    func originalAppVersion() async -> String? {
        guard case .verified(let tx)? = try? await AppTransaction.shared else { return nil }
        return tx.originalAppVersion
    }

    func ownedProductIDs() async -> Set<String> {
        var out: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil { out.insert(tx.productID) }
        }
        return out
    }

    func offers(for ids: [String]) async -> [PackOffer] {
        let products = (try? await Product.products(for: ids)) ?? []
        return products.map { product in
            PackOffer(id: product.id, displayName: product.displayName, displayPrice: product.displayPrice,
                      billing: Self.billing(for: product))
        }
    }

    /// Period and free-trial length straight from the product; nil for one-time packs.
    static func billing(for product: Product) -> PackOffer.Billing? {
        guard let sub = product.subscription else { return nil }
        let period: PackOffer.Billing.Period = sub.subscriptionPeriod.unit == .year ? .yearly : .monthly
        var trialDays = 0
        if let intro = sub.introductoryOffer, intro.paymentMode == .freeTrial {
            let v = intro.period.value
            switch intro.period.unit {
            case .day: trialDays = v
            case .week: trialDays = v * 7
            case .month: trialDays = v * 30
            case .year: trialDays = v * 365
            @unknown default: trialDays = 0
            }
        }
        return PackOffer.Billing(period: period, trialDays: trialDays)
    }

    func purchase(_ productID: String) async throws -> Bool {
        guard let product = try await Product.products(for: [productID]).first else { return false }
        switch try await product.purchase() {
        case .success(.verified(let tx)):
            await tx.finish()
            return true
        default:
            return false
        }
    }

    func sync() async { try? await AppStore.sync() }
}

@MainActor
final class PackStore: ObservableObject {
    static let shared = PackStore()

    /// Packs usable right now (bought, free pick, or covered by a bundle).
    @Published private(set) var unlocked: Set<PackID>
    @Published private(set) var freeClaim: PackID?
    @Published private(set) var isLegacyBuyer = false
    @Published private(set) var bundleActive = false
    @Published private(set) var offers: [PackID: PackOffer] = [:]
    @Published private(set) var suiteOffers: [PackOffer] = []
    @Published private(set) var isWorking = false
    @Published var message: String?

    private var owned: Set<PackID>
    private let source: PackStoreSource
    private let ledger: FreeClaimLedger
    private let cache: PackUnlockCache
    private var bundles: [any PackEntitlementSource]
    private var playerWon: PlayerWonEntitlement?
    private var updates: Task<Void, Never>?

    init(source: PackStoreSource = StoreKitPackSource(),
         ledger: FreeClaimLedger = FreeClaimLedger(stores: [KeychainFreeClaim(), CloudFreeClaim()]),
         cache: PackUnlockCache = PackUnlockCache(defaults: SharedDefaults.resolved),
         bundles: [any PackEntitlementSource] = [NoBundleEntitlement()]) {
        self.source = source
        self.ledger = ledger
        self.cache = cache
        self.bundles = bundles
        // Offline start: the last verified answer.
        self.owned = cache.owned
        self.unlocked = cache.unlocked
        self.freeClaim = ledger.current()
        #if DEBUG
        if Self.hermeticUnlocked { owned = Set(PackID.allCases); unlocked = owned }
        #endif
        recompute()
    }

    #if DEBUG
    /// Hermetic UI-test mode has no App Store, so it runs unlocked unless the
    /// test passes `-RidgeshotUITestFree 1` to see the free app.
    static var hermeticUnlocked: Bool {
        guard UITestMode.isActive else { return false }
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-RidgeshotUITestFree"), i + 1 < args.count else { return true }
        return args[i + 1] != "1"
    }
    #endif

    func isUnlocked(_ pack: PackID) -> Bool { unlocked.contains(pack) }

    /// Paid for something: a pack, a plan, or the app when it was paid. The free pick alone does not count.
    var ownsSomething: Bool { isLegacyBuyer || bundleActive || !owned.isEmpty }

    /// The Player Won or Ultimate plan in force, as of the last refresh.
    var playerWonPlan: (tier: SuiteTier?, ownsForGood: Bool) { playerWon?.plan ?? (nil, false) }

    /// Wire the Player Won subscription bundle. Call once at launch.
    func attachPlayerWon(_ entitlement: PlayerWonEntitlement) {
        playerWon = entitlement
        bundles = [entitlement]
        recompute()
    }

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let tx) = result { await tx.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        #if DEBUG
        if Self.hermeticUnlocked { return }
        #endif
        // Prices are asked for at once: nothing below (Apple's install record, the plan's iCloud copy) may hold them back.
        async let prices: Void = loadMissingOffers()
        let original = await source.originalAppVersion()
        isLegacyBuyer = PackAccess.isGrandfathered(originalAppVersion: original)
        let ids = await source.ownedProductIDs()
        owned = Set(ids.compactMap(PackID.init(productID:)))
        freeClaim = ledger.current()
        if let playerWon { await playerWon.refresh() }
        recompute()
        await prices
    }

    private func loadMissingOffers() async {
        if offers.isEmpty || suiteOffers.isEmpty { await loadOffers() }
    }

    private func loadOffers() async {
        let packIDs = PackID.allCases.map(\.productID)
        let loaded = await source.offers(for: packIDs)
        offers = Dictionary(uniqueKeysWithValues: loaded.compactMap { o in PackID(productID: o.id).map { ($0, o) } })
        let sub = await source.offers(for: PlayerWonEntitlement.sellableProductIDs)
        suiteOffers = sub.sorted { $0.id < $1.id }
    }

    /// The one-time Ultimate Lifetime offer, once the store returns it; nil hides its card.
    var lifetimeOffer: PackOffer? { Self.lifetimeOffer(in: suiteOffers) }
    /// The Player Won / Ultimate subscriptions, without the one-time lifetime.
    var subscriptionOffers: [PackOffer] { suiteOffers.filter { !Self.isLifetime($0.id) } }

    nonisolated static func isLifetime(_ productID: String) -> Bool { SuiteProductID.parse(productID)?.period == .lifetime }
    nonisolated static func lifetimeOffer(in offers: [PackOffer]) -> PackOffer? { offers.first { isLifetime($0.id) } }

    func buy(_ pack: PackID) async { await purchase(pack.productID) }
    func buySuite(_ offer: PackOffer) async { await purchase(offer.id) }

    private func purchase(_ productID: String) async {
        isWorking = true
        defer { isWorking = false }
        do {
            if try await source.purchase(productID) { await refresh() }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        await source.sync()
        await refresh()
        if unlocked.isEmpty { message = String(localized: "No earlier purchase was found for this Apple Account.") }
    }

    /// One-time free pick. Returns false when one was already made.
    @discardableResult
    func claimFree(_ pack: PackID) -> Bool {
        guard PackAccess.canClaimFree(pack, existingClaim: freeClaim, owned: owned) else { return false }
        guard ledger.claim(pack) else { return false }
        freeClaim = ledger.current()
        recompute()
        return true
    }

    var canClaimFree: Bool { freeClaim == nil }

    private func recompute() {
        bundleActive = bundles.contains { $0.isActive }
        var now = PackAccess.unlocked(owned: owned, freeClaim: freeClaim, bundleActive: bundleActive)
        #if DEBUG
        if Self.hermeticUnlocked { now = Set(PackID.allCases) }
        #endif
        unlocked = now
        cache.unlocked = now
        cache.owned = owned
    }
}
