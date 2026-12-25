//
//  PackSheet.swift
//  Ridgeshot
//
//  The one place Ridgeshot asks for money: what each optional pack adds, one
//  price, the one free pick, Player Won, restore, and the honest note that all
//  of it is optional. Nothing here blocks a game.
//

import MillerSuite
import SwiftUI
import StoreKit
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

struct PackSheet: View {
    @Binding var isPresented: Bool
    @EnvironmentObject private var ageGate: AgeGateService
    @ObservedObject private var store = PackStore.shared
    @State private var pendingClaim: PackID?

    var body: some View {
        page.onAppear { PlansOffer.center.plansOpened() }
    }

    private var page: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Packs")
                        .font(.largeTitle.bold())
                        .accessibilityIdentifier("PackTitle")
                    freePickBanner
                    section("Gear", PackID.gearPacks)
                    section("Ranges", ContentGate.allowedRangePacks(isAdultVerified: ageGate.isAdultVerified))
                    Text("Scores on pack ranges stay on this device and never enter the leaderboards.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    playerWon
                    lifetimeCard
                    redeemButton
                                        Text(String(localized: "Paid features are completely optional. This is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("PackSupportNote")
                    Button("Restore Purchase") { Task { await store.restore() } }
                        .frame(maxWidth: .infinity)
                        .disabled(store.isWorking)
                        .accessibilityIdentifier("PackRestoreButton")
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                            .accessibilityIdentifier("PackTermsLink")
                        Link("Privacy Policy", destination: URL(string: "https://wemiller.com/privacy/")!)
                            .accessibilityIdentifier("PackPrivacyLink")
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                    if let message = store.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isPresented = false }.accessibilityIdentifier("PackDoneButton")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .task { await store.refresh() }
        .alert(
            Text("Make \(pendingClaim?.plainTitle ?? "") your free pack?"),
            isPresented: Binding(get: { pendingClaim != nil }, set: { if !$0 { pendingClaim = nil } }),
            presenting: pendingClaim
        ) { pack in
            Button("Choose") { store.claimFree(pack) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This is a one-time choice and can't be changed later.")
        }
    }

    // MARK: Sections

    @ViewBuilder private var freePickBanner: some View {
        if store.canClaimFree && !store.bundleActive {
            Label("Pick any one pack to keep for free. You choose once, and it can't be changed.",
                  systemImage: "gift")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .accessibilityIdentifier("PackFreePickBanner")
        }
    }

    private func section(_ title: LocalizedStringKey, _ packs: [PackID]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(packs, id: \.self) { tile($0) }
            }
        }
    }

    /// A pack is a picture first: big art, the name, one button.
    private func tile(_ pack: PackID) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                PackArt(pack: pack)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                if store.isUnlocked(pack) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .green)
                        .padding(8)
                        .accessibilityIdentifier("PackUnlocked.\(pack.rawValue)")
                }
            }
            Text(pack.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            actions(for: pack)
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint(Text(pack.detail))
        .accessibilityIdentifier("PackRow.\(pack.rawValue)")
    }

    @ViewBuilder private func actions(for pack: PackID) -> some View {
        if store.isUnlocked(pack) {
            Group {
                if store.freeClaim == pack {
                    Label("Your free pack", systemImage: "gift.fill")
                } else {
                    Label("Unlocked", systemImage: "checkmark")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
            .frame(minHeight: 34)
        } else {
            VStack(spacing: 6) {
                Button {
                    Task { await store.buy(pack) }
                } label: {
                    Text(store.offers[pack]?.displayPrice ?? "—").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isWorking || store.offers[pack] == nil)
                .accessibilityIdentifier("PackBuy.\(pack.rawValue)")
                if store.canClaimFree && !store.bundleActive {
                    Button { pendingClaim = pack } label: {
                        Label("Free pick", systemImage: "gift").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("PackClaim.\(pack.rawValue)")
                }
            }
            .controlSize(.regular)
        }
    }

    // MARK: Player Won

    @ViewBuilder private var playerWon: some View {
        if store.bundleActive {
            Label("Player Won is active: every pack is unlocked", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(.green)
                .accessibilityIdentifier("PackPlayerWonActive")
        } else if !store.subscriptionOffers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Player Won").font(.title3.bold())
                Text("Unlocks every pack, including new ones, in Ridgeshot and the other Player Won games while you are subscribed. Packs you buy outright are always yours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(store.subscriptionOffers) { offer in
                    Button {
                        Task { await store.buySuite(offer) }
                    } label: {
                        HStack {
                            Text(offer.displayName)
                            Spacer()
                            Text(offer.displayPrice)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isWorking)
                    .accessibilityIdentifier("PackSuite.\(offer.id)")
                    // App Review 3.1.2(c): trial length, the price billed after it and renewal terms, from StoreKit.
                    if let note = Self.billingDisclosure(offer) {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("PackBillingNote.\(offer.id)")
                    }
                }
                Text(String(localized: "A subscription. Cancel any time in your Apple Account settings; a one-time unlock inside each app remains available."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Ultimate Lifetime: one payment, no subscription. Hidden until the store returns the product;
    /// the price is StoreKit's own `displayPrice`, never written here.
    @ViewBuilder private var lifetimeCard: some View {
        if let offer = store.lifetimeOffer {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ultimate Lifetime").font(.title3.bold())
                Text("One payment. Every app and game, for good.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(String(localized: String.LocalizationValue(SuiteCopy.lifetimeNote)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await store.buySuite(offer) }
                } label: {
                    Text("Buy for \(offer.displayPrice)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isWorking)
                .accessibilityIdentifier("PackSuite.\(offer.id)")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("PackLifetimeCard")
        }
    }

    /// Apple's own redeem sheet: how a gifted offer code is claimed. The purchase arrives through Transaction.updates.
    @ViewBuilder private var redeemButton: some View {
        if SuiteOfferCode.isSupported {
            Button { Task { await SuiteOfferCode.present() } } label: {
                Label("Redeem offer code", systemImage: "gift").font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("PackRedeemOfferCode")
        }
    }
    /// Trial length, the price billed after it, and the auto-renew and cancel wording.
    static func billingDisclosure(_ offer: PackOffer) -> String? {
        guard let billing = offer.billing else { return nil }
        let per = billing.period == .yearly ? String(localized: "per year") : String(localized: "per month")
        return billing.trialDays > 0
            ? String(localized: "\(billing.trialDays)-day free trial, then \(offer.displayPrice) \(per). Renews automatically until you cancel in your Apple Account settings.")
            : String(localized: "\(offer.displayPrice) \(per). Renews automatically until you cancel in your Apple Account settings.")
    }
}

// MARK: - Art


/// Real in-game scope pictures, captured from the range each pack adds, so the
/// tile shows what you will actually be shooting at. Gear packs wear their
/// colours over a real scene.
private struct PackArt: View {
    let pack: PackID

    var body: some View {
        ZStack(alignment: .bottom) {
            Image("PackArt-\(pack.rawValue)")
                .resizable()
                .scaledToFill()
            if let colors = swatchColors {
                HStack(spacing: 6) {
                    ForEach(colors.indices, id: \.self) { i in
                        Circle().fill(colors[i]).frame(width: 22, height: 22)
                            .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1.5))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }

    private var swatchColors: [Color]? {
        switch pack {
        case .stocks:
            return GearCatalog.StockFinish.allCases.compactMap(\.hex).map { Color(uiColor: UIColor(hex: $0)) }
        case .tracers:
            return [.orange, .teal, .pink, .yellow, .cyan]
        default:
            return nil
        }
    }
}
