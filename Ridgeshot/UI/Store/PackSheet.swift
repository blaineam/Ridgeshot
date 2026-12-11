//
//  PackSheet.swift
//  Ridgeshot
//
//  The one place Ridgeshot asks for money: what each optional pack adds, one
//  price, the one free pick, Player Won, restore, and the honest note that all
//  of it is optional. Nothing here blocks a game.
//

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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Packs")
                        .font(.largeTitle.bold())
                        .accessibilityIdentifier("PackTitle")
                    Text("Every mode, scene and leaderboard is free. Packs add looks and curated ranges only. One purchase per pack, yours on every device signed in to your Apple Account. No timers, no ads.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    freePickBanner
                    section("Gear", PackID.gearPacks)
                    section("Ranges", ContentGate.allowedRangePacks(isAdultVerified: ageGate.isAdultVerified))
                    Text("Scores on pack ranges stay on this device and never enter the leaderboards.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    playerWon
                    Text(String(localized: "Paid features are completely optional. This is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("PackSupportNote")
                    Button("Restore Purchase") { Task { await store.restore() } }
                        .frame(maxWidth: .infinity)
                        .disabled(store.isWorking)
                        .accessibilityIdentifier("PackRestoreButton")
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
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.bold())
            ForEach(packs, id: \.self) { row($0) }
        }
    }

    private func row(_ pack: PackID) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: pack.symbol).font(.title2).frame(width: 34).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(pack.title).font(.headline)
                Text(pack.detail).font(.subheadline).foregroundStyle(.secondary)
                actions(for: pack)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("PackRow.\(pack.rawValue)")
    }

    @ViewBuilder private func actions(for pack: PackID) -> some View {
        if store.isUnlocked(pack) {
            Group {
                if store.freeClaim == pack {
                    Label("Your free pack", systemImage: "checkmark.circle.fill")
                } else {
                    Label("Unlocked", systemImage: "checkmark.circle.fill")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
            .accessibilityIdentifier("PackUnlocked.\(pack.rawValue)")
        } else {
            HStack(spacing: 10) {
                Button {
                    Task { await store.buy(pack) }
                } label: {
                    Text(buyTitle(pack))
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isWorking || store.offers[pack] == nil)
                .accessibilityIdentifier("PackBuy.\(pack.rawValue)")
                if store.canClaimFree && !store.bundleActive {
                    Button("Free pick") { pendingClaim = pack }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("PackClaim.\(pack.rawValue)")
                }
            }
            .padding(.top, 2)
        }
    }

    private func buyTitle(_ pack: PackID) -> String {
        if let price = store.offers[pack]?.displayPrice { return String(localized: "Unlock for \(price)") }
        return String(localized: "Unlock")
    }

    // MARK: Player Won

    @ViewBuilder private var playerWon: some View {
        if store.bundleActive {
            Label("Player Won is active: every pack is unlocked", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(.green)
                .accessibilityIdentifier("PackPlayerWonActive")
        } else if !store.suiteOffers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Player Won").font(.title3.bold())
                Text("Unlocks every pack, including new ones, in Ridgeshot and the other Player Won games while you are subscribed. Packs you buy outright are always yours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(store.suiteOffers) { offer in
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
                }
                Text(String(localized: "A subscription. Cancel any time in your Apple Account settings; a one-time unlock inside each app remains available."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
