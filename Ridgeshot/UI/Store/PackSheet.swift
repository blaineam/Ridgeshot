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

// MARK: - Art

/// Little painted previews so a pack reads at a glance. Drawn, not photographed.
private struct PackArt: View {
    let pack: PackID

    var body: some View {
        ZStack {
            background
            foreground
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }

    private func grad(_ a: Color, _ b: Color) -> AnyView {
        AnyView(LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom))
    }

    private var background: some View {
        switch pack {
        case .stocks:    return grad(Color(white: 0.16), Color(white: 0.1))
        case .tracers:   return grad(Color(red: 0.06, green: 0.07, blue: 0.14), Color(red: 0.03, green: 0.03, blue: 0.08))
        case .ladder:    return grad(Color(red: 0.2, green: 0.3, blue: 0.2), Color(red: 0.08, green: 0.14, blue: 0.1))
        case .crosswind: return grad(Color(red: 0.2, green: 0.4, blue: 0.5), Color(red: 0.1, green: 0.2, blue: 0.3))
        case .steelrun:  return grad(Color(red: 0.3, green: 0.3, blue: 0.34), Color(red: 0.12, green: 0.12, blue: 0.16))
        case .nightfall: return grad(Color(red: 0.04, green: 0.05, blue: 0.16), Color(red: 0.08, green: 0.16, blue: 0.14))
        }
    }

    @ViewBuilder private var foreground: some View {
        switch pack {
        case .stocks:
            swatches([Color(red: 0.45, green: 0.3, blue: 0.18), Color(white: 0.22),
                      Color(red: 0.95, green: 0.78, blue: 0.3), Color(red: 0.1, green: 0.65, blue: 0.65),
                      Color(red: 0.8, green: 0.45, blue: 0.25)])
        case .tracers:
            VStack(spacing: 9) {
                ForEach([Color.orange, .teal, .pink, .yellow, .cyan].indices, id: \.self) { i in
                    let c = [Color.orange, .teal, .pink, .yellow, .cyan][i]
                    Capsule()
                        .fill(LinearGradient(colors: [c.opacity(0), c], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 110 - CGFloat(i % 2) * 24, height: 5)
                        .offset(x: CGFloat(i % 2) * 12)
                }
            }
        case .ladder:
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.35 + Double(i) * 0.1))
                        .frame(width: 14, height: CGFloat(20 + i * 12))
                }
            }
        case .crosswind:
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: "wind")
                        .font(.system(size: 40 - CGFloat(i) * 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85 - Double(i) * 0.2))
                        .offset(x: CGFloat(i - 1) * 22, y: CGFloat(i - 1) * 24)
                }
            }
        case .steelrun:
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(Color(white: 0.8 - Double(i) * 0.12))
                        .frame(width: CGFloat(44 - i * 9), height: CGFloat(44 - i * 9))
                        .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 2))
                        .offset(y: CGFloat(i) * -8)
                }
            }
        case .nightfall:
            ZStack {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 54))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color(red: 1, green: 0.95, blue: 0.7), .white)
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { i in
                        Image(systemName: "tree.fill")
                            .font(.system(size: CGFloat(12 + (i * 5) % 8)))
                            .foregroundStyle(Color.black.opacity(0.55))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    private func swatches(_ colors: [Color]) -> some View {
        HStack(spacing: 6) {
            ForEach(colors.indices, id: \.self) { i in
                Circle().fill(colors[i]).frame(width: 26, height: 26)
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
            }
        }
    }
}
