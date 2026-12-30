//
//  PaywallContent.swift
//  Ridgeshot
//
//  What Ridgeshot's paywall shows. Buying stays in the app's own store.
//

import SwiftUI
import MillerSuite
import RidgeshotCore

extension SuiteShowcaseStyle {
    static let ridgeshot = SuiteShowcaseStyle(always: .dark, SuiteTheme(background: ["#120C2C", "#271552"], surface: "#2A1C5E", surfaceStroke: "#483C75", accent: ["#B8431F", "#8A2F9E"],
                                  textPrimary: "#ffffff", textSecondary: "#CFC3EC", titleDesign: .rounded))
}

extension SuiteShowcaseContent {
    /// - Parameters:
    ///   - thanks: takes the place of the "free for everyone" line, for example for someone who bought the app before it went free.
    ///   - ranges: the range packs this player may be shown.
    ///   - freePick: only for an app that gives one pack away, and only until it is used.
    @MainActor static func ridgeshot(thanks: String? = nil, freePick: FreePick? = nil, ranges: [PackID]) -> SuiteShowcaseContent {
        func picture(_ name: String, from: CGFloat = 520) -> AnyViewBox { AnyViewBox(PaywallPicture(narrow: "Paywall-\(name)", wide: "Paywall-\(name)-wide", from: from)) }
        func pack(_ id: String, _ title: String, _ picture: String) -> Pack { Pack(productID: id, title: title, art: AnyViewBox(SuiteFill(Image("Paywall-\(picture)")))) }
        return SuiteShowcaseContent(
            appName: "Ridgeshot",
            headline: String(localized: "Read the wind,\nhold your breath"),
            subheadline: String(localized: "New ranges out to 800 yards, and looks for your rifle."),
            hero: picture("hero"),
            sections: [
                .grid(title: String(localized: "Four new ranges"), detail: String(localized: "Each one asks for a different kind of shot."), packs: [
                    pack("com.blainemiller.ridgeshot.pack.steelrun", String(localized: "Steel Run"), "pack-steelrun"),
                    pack("com.blainemiller.ridgeshot.pack.nightfall", String(localized: "Nightfall"), "pack-nightfall"),
                    pack("com.blainemiller.ridgeshot.pack.crosswind", String(localized: "Crosswind Course"), "pack-crosswind"),
                    pack("com.blainemiller.ridgeshot.pack.ladder", String(localized: "Distance Ladder"), "pack-ladder")
                ].filter { p in ranges.contains { $0.productID == p.productID } }),
                .grid(title: String(localized: "Make it yours"), detail: String(localized: "Looks only, so every match stays fair."), packs: [
                    pack("com.blainemiller.ridgeshot.pack.tracers", String(localized: "Tracers"), "pack-tracers"),
                    pack("com.blainemiller.ridgeshot.pack.stocks", String(localized: "Stock Finishes"), "pack-stocks")
                ]),
            ],
            featured: ["com.blainemiller.ridgeshot.pack.steelrun", "com.blainemiller.ridgeshot.pack.nightfall", "com.blainemiller.ridgeshot.pack.tracers"],
            preselected: "com.blainemiller.ridgeshot.pack.steelrun",
            bundlesTitle: String(localized: "Or unlock every game I make"),
            bundles: [
                .init(tier: .playerWon, title: String(localized: "Player Won"), detail: String(localized: "Ridgeshot and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.playerWon, own: "com.blainemiller.ridgeshot", colors: [Color(red: 1.000, green: 0.357, blue: 0.553), Color(red: 0.478, green: 0.169, blue: 0.878)]))),
                .init(tier: .ultimate, title: String(localized: "Ultimate"), detail: String(localized: "Every app and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.ultimate, own: "com.blainemiller.ridgeshot", colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.627, green: 0.169, blue: 0.878)]))),
            ],
            freeNote: thanks ?? String(localized: "Free for everyone: every mode and target, and one pack you choose."),
            freePick: freePick,
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            privacyURL: URL(string: "https://wemiller.com/privacy/")!)
    }
}
