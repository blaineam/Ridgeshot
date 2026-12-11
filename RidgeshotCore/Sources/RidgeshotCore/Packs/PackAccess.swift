import Foundation

/// Pure access rules. No StoreKit here, so every decision is unit-tested on
/// the Mac without a simulator.
public enum PackAccess {

    /// The first build that sells packs. Ridgeshot was a $4.99 paid app, so
    /// anyone whose ORIGINAL install is an earlier build paid up front.
    /// Set to (highest build already in App Store Connect) + 1 at release
    /// time, before the freemium build is cut.
    ///
    /// Owner rule: payers keep everything that is live today. Every scene,
    /// mode and vane colour that exists today stays free for everyone, so
    /// nothing existing is taken away from a payer and no pack is ever
    /// gifted to them: every new pack costs money for everyone. The store
    /// still records the flag so a future change cannot forget them.
    public static let firstPaidBuild = 61

    /// `AppTransaction.originalAppVersion` is the CFBundleVersion of the first
    /// install on iOS. Unknown or unparsable means not grandfathered.
    public static func isGrandfathered(originalAppVersion: String?, firstPaidBuild: Int = PackAccess.firstPaidBuild) -> Bool {
        guard let raw = originalAppVersion,
              let build = Int(raw.trimmingCharacters(in: .whitespaces)) else { return false }
        return build < firstPaidBuild
    }

    /// A pack is usable when it was bought, it is the player's one free pick,
    /// or a Player Won subscription covers every pack.
    public static func isUnlocked(_ pack: PackID, owned: Set<PackID>, freeClaim: PackID?, bundleActive: Bool) -> Bool {
        bundleActive || owned.contains(pack) || freeClaim == pack
    }

    public static func unlocked(owned: Set<PackID>, freeClaim: PackID?, bundleActive: Bool) -> Set<PackID> {
        Set(PackID.allCases.filter { isUnlocked($0, owned: owned, freeClaim: freeClaim, bundleActive: bundleActive) })
    }

    /// The free pick can be claimed exactly once, for a pack that is not
    /// already owned (a bought pack would waste the pick).
    public static func canClaimFree(_ pack: PackID, existingClaim: PackID?, owned: Set<PackID>) -> Bool {
        existingClaim == nil && !owned.contains(pack)
    }

    /// Only the player who CREATES a game needs the pack. An invited player
    /// always joins and plays free; nothing may call this for a joiner.
    public static func canStartMatch(onRange range: PackID?, unlocked: Set<PackID>) -> Bool {
        guard let range else { return true }
        return unlocked.contains(range)
    }
}

// MARK: - One-time free pick

/// A place the free pick is remembered (keychain, iCloud key-value store).
public protocol FreeClaimStorage: Sendable {
    func read() -> String?
    func write(_ slug: String)
}

/// The one free pack: claimed once, kept in several places so it survives a
/// reinstall and follows the player across devices, and never changed after.
public struct FreeClaimLedger: Sendable {
    private let stores: [any FreeClaimStorage]

    /// `stores` in priority order; the first holding a valid claim wins.
    public init(stores: [any FreeClaimStorage]) { self.stores = stores }

    /// The current claim, copied into any store that lacks it.
    @discardableResult
    public func current() -> PackID? {
        guard let winner = stores.lazy.compactMap({ $0.read().flatMap(PackID.init(rawValue:)) }).first else { return nil }
        for store in stores where store.read() != winner.rawValue { store.write(winner.rawValue) }
        return winner
    }

    /// Returns false (and changes nothing) when a pick already exists.
    public func claim(_ pack: PackID) -> Bool {
        guard current() == nil else { return false }
        for store in stores { store.write(pack.rawValue) }
        return true
    }
}

// MARK: - Cached unlock set

/// The last verified answers, so the app starts correct offline and so
/// non-store code (vane colour, bow finish) can ask without StoreKit.
public struct PackUnlockCache {
    public static let key = "ridgeshot.packs.unlocked"
    public static let ownedKey = "ridgeshot.packs.owned"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func read(_ key: String) -> Set<PackID> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(PackID.init(rawValue:)))
    }
    private func write(_ value: Set<PackID>, _ key: String) { defaults.set(value.map(\.rawValue).sorted(), forKey: key) }

    /// Everything usable right now, including packs only a subscription covers.
    public var unlocked: Set<PackID> {
        get { read(Self.key) }
        nonmutating set { write(newValue, Self.key) }
    }

    /// Only what was bought or free-picked. A lapsed subscription must not
    /// leave packs unlocked, so the store restarts from this set.
    public var owned: Set<PackID> {
        get { read(Self.ownedKey) }
        nonmutating set { write(newValue, Self.ownedKey) }
    }
}
