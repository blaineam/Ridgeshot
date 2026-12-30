//
//  PackSheet.swift
//  Ridgeshot
//
//  The one place Ridgeshot asks for money: six packs, the free pick, Player Won and Ultimate, on the shared showcase paywall
//  (the content is in PaywallContent.swift). Buying stays where it was: packs in `PackStore`, plans in the shared
//  `SuitePaywallModel`. Nothing here blocks a game.
//

import Combine
import MillerSuite
import SwiftUI
import RidgeshotCore

extension PackID {
    var title: LocalizedStringKey {
        switch self {
        case .stocks:    return "Stock Finishes"
        case .tracers:   return "Tracers"
        case .ladder:    return "Distance Ladder"
        case .crosswind: return "Crosswind Course"
        case .steelrun:  return "Steel Run"
        case .nightfall: return "Nightfall"
        }
    }

    /// Plain-String twin for alerts and accessibility.
    var plainTitle: String {
        switch self {
        case .stocks:    return String(localized: "Stock Finishes")
        case .tracers:   return String(localized: "Tracers")
        case .ladder:    return String(localized: "Distance Ladder")
        case .crosswind: return String(localized: "Crosswind Course")
        case .steelrun:  return String(localized: "Steel Run")
        case .nightfall: return String(localized: "Nightfall")
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .stocks:    return "Five rifle stock finishes: Walnut, Carbon, Gold, Teal and Copper. Looks only."
        case .tracers:   return "Five more tracer colours: Orange, Teal, Pink, Gold and Cyan. Looks only."
        case .ladder:    return "Eight calm shots from 100 to 800 yards, one rung at a time."
        case .crosswind: return "One distance, with wind that swings both ways and builds."
        case .steelrun:  return "Hanging steel plates, walking back from 200 to 700 yards."
        case .nightfall: return "A forest range after dark, light air, four distances."
        }
    }

    var symbol: String {
        switch self {
        case .stocks:    return "paintbrush.pointed"
        case .tracers:   return "scribble.variable"
        case .ladder:    return "chart.bar.fill"
        case .crosswind: return "wind"
        case .steelrun:  return "target"
        case .nightfall: return "moon.stars.fill"
        }
    }
}

/// One opening of the pack sheet. Carried as a sheet item, so the locked pack that was tapped reaches the sheet.
struct PacksRequest: Identifiable {
    var focus: PackID? = nil
    var id: String { focus?.rawValue ?? "all" }
}

extension View {
    func packSheet(_ request: Binding<PacksRequest?>, ageGate: AgeGateService) -> some View {
        sheet(item: request) { asked in
            PackSheet(isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }), focus: asked.focus)
                .environmentObject(ageGate)
        }
    }
}

struct PackSheet: View {
    @Binding var isPresented: Bool
    /// The locked pack that was tapped, so the screen opens on it.
    var focus: PackID? = nil
    @EnvironmentObject private var ageGate: AgeGateService
    @ObservedObject private var packs = PackStore.shared
    @State private var store = PackShowcaseStore.combined()

    var body: some View {
        SuiteShowcaseView(store: store, content: .ridgeshot(thanks: thanks, freePick: freePick, ranges: ranges), style: .ridgeshot, focus: focusID) { bought in
            // After a pack the screen stays, because the rest is still for sale. A plan opens every pack.
            if PackID(productID: bought) == nil { isPresented = false }
        }
        .task { PlansOffer.center.plansOpened() }
    }

    /// The ranges this player may be shown (the animal range needs a verified adult).
    private var ranges: [PackID] { ContentGate.allowedRangePacks(isAdultVerified: ageGate.isAdultVerified) }

    private var focusID: String? {
        #if DEBUG
        // App Review screenshots: `-PaywallFocus <product id>`.
        if let id = UserDefaults.standard.string(forKey: "PaywallFocus") { return id }
        #endif
        return focus?.productID
    }

    private var thanks: String? {
        packs.isLegacyBuyer ? String(localized: "Thank you for buying Ridgeshot when it was a paid app.") : nil
    }

    private var freePick: SuiteShowcaseContent.FreePick? {
        guard packs.canClaimFree, !packs.bundleActive else { return nil }
        let shown = ranges + PackID.gearPacks
        return .init(
            productIDs: Set(shown.filter { !packs.isUnlocked($0) }.map(\.productID)),
            note: String(localized: "One pack is free. Pick your favorite."),
            confirmation: String(localized: "You can keep one pack free, once. It can't be changed later."),
            button: { id in String(localized: "Keep \(PackID(productID: id)?.plainTitle ?? "") free") },
            claim: { [packs] id in if let pack = PackID(productID: id) { packs.claimFree(pack) } })
    }
}

/// `PackStore` as the showcase needs it.
@MainActor @Observable
final class PackShowcaseStore: SuiteShowcaseStore {
    private let packs: PackStore
    /// `PackStore` is an `ObservableObject`; this tells the showcase that something in it changed.
    private var revision = 0
    @ObservationIgnored private var watch: AnyCancellable?

    init(packs: PackStore? = nil) {
        let packs = packs ?? .shared
        self.packs = packs
        watch = packs.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.revision &+= 1 }
        }
    }

    static func combined() -> SuiteCombinedShowcaseStore {
        let model = SuitePaywallModel(bundleID: PackBundle.id, family: .game)
        model.onPurchased = { await PackStore.shared.refresh() }
        // Nothing is sold twice: Ultimate leaves no plan to sell, and Player Won is not offered to someone who has it.
        let plans = SuiteModelShowcaseStore(model: model) { _, tier in
            let won = PackStore.shared.playerWonPlan
            return won.ownsForGood || won.tier == .ultimate || (won.tier != nil && tier == .playerWon)
        }
        return SuiteCombinedShowcaseStore(own: PackShowcaseStore(), bundles: plans)
    }

    var offers: [SuiteShowcaseOffer] {
        _ = revision
        return PackID.allCases.compactMap { pack in
            let owned = packs.isUnlocked(pack)
            // No price yet and not theirs: the App Store hasn't answered, so it isn't offered.
            guard let price = price(for: pack) ?? (owned ? "" : nil) else { return nil }
            return SuiteShowcaseOffer(id: pack.productID, name: pack.plainTitle, displayPrice: price, price: 0, term: .once, owned: owned)
        }
    }

    private func price(for pack: PackID) -> String? {
        #if DEBUG
        // UI-test mode has no App Store: the free app sells each pack at the list price.
        if UITestMode.isActive { return "$1.99" }
        #endif
        return packs.offers[pack]?.displayPrice
    }

    var busy: Bool { _ = revision; return packs.isWorking }
    var message: String? { _ = revision; return packs.message }
    func load() async { await packs.refresh() }
    func buy(_ id: String) async -> SuiteShowcaseOutcome {
        guard let pack = PackID(productID: id) else { return .failed }
        let before = packs.message
        await packs.buy(pack)
        if packs.isUnlocked(pack) { return .bought }
        return packs.message == before ? .cancelled : .failed
    }
    func restore() async { await packs.restore() }
}
