import UIKit
import RidgeshotCore

/// Hand-tuned low-poly color palettes. Five colors per theme: sky top, sky bottom (horizon),
/// near grass, far foliage, mountain mid, mountain far. Plus a couple of accent shades.
///
/// Limited palette is what makes Alto / Monument Valley etc read as intentional rather than
/// procedural junk. Every material in the scene pulls from here.
struct Palette: Sendable {

    let skyTop: UIColor
    let skyHorizon: UIColor

    let grassNear: UIColor
    let grassFar: UIColor
    let foliage: UIColor
    let foliageDark: UIColor

    let mountainNear: UIColor
    let mountainMid: UIColor
    let mountainFar: UIColor

    let rock: UIColor
    let accent: UIColor

    /// Rifle stock + grip + scope-body colors — themed so the weapon ties
    /// into the surrounding palette instead of reading as a foreign object.
    let rifleStock: UIColor
    let rifleGrip: UIColor
    let rifleAccent: UIColor

    /// Fog / atmospheric haze color (= what distant objects fade toward).
    var atmosphere: UIColor { skyHorizon }

    /// Build a palette for a theme adjusted to a specific time of day.
    static func forStation(theme: SceneTheme, timeOfDay: TimeOfDay) -> Palette {
        let base = forTheme(theme)
        return base.applying(timeOfDay)
    }

    /// Shift palette toward warm/cool/dark for the given time of day.
    func applying(_ tod: TimeOfDay) -> Palette {
        switch tod {
        case .noon:
            return self
        case .sunrise:
            return tintedCopy(warm: 1.10, cool: 0.95, brightness: 1.0, skyTop: UIColor(r: 240, g: 168, b: 130), skyHorizon: UIColor(r: 252, g: 220, b: 180))
        case .sunset:
            return tintedCopy(warm: 1.20, cool: 0.85, brightness: 0.92, skyTop: UIColor(r: 218, g: 96, b: 96), skyHorizon: UIColor(r: 252, g: 184, b: 124))
        case .night:
            return tintedCopy(warm: 0.70, cool: 1.10, brightness: 0.35, skyTop: UIColor(r: 12, g: 16, b: 38), skyHorizon: UIColor(r: 40, g: 52, b: 86))
        }
    }

    private func tintedCopy(warm: CGFloat, cool: CGFloat, brightness: CGFloat,
                              skyTop newSkyTop: UIColor, skyHorizon newSkyHorizon: UIColor) -> Palette {
        func shift(_ c: UIColor) -> UIColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            // Apply warm/cool channel multipliers, then global brightness.
            let nr = max(0, min(1, r * warm * brightness))
            let ng = max(0, min(1, g * ((warm + cool) / 2) * brightness))
            let nb = max(0, min(1, b * cool * brightness))
            return UIColor(red: nr, green: ng, blue: nb, alpha: a)
        }
        return Palette(
            skyTop: newSkyTop,
            skyHorizon: newSkyHorizon,
            grassNear: shift(grassNear),
            grassFar: shift(grassFar),
            foliage: shift(foliage),
            foliageDark: shift(foliageDark),
            mountainNear: shift(mountainNear),
            mountainMid: shift(mountainMid),
            mountainFar: shift(mountainFar),
            rock: shift(rock),
            accent: accent,  // accent stays bright for UI legibility
            rifleStock: shift(rifleStock),
            rifleGrip: shift(rifleGrip),
            rifleAccent: shift(rifleAccent)
        )
    }

    static func forTheme(_ theme: SceneTheme) -> Palette {
        switch theme {
        case .alpineMeadow:
            return Palette(
                skyTop:       UIColor(r: 86,  g: 158, b: 220),
                skyHorizon:   UIColor(r: 198, g: 224, b: 240),
                grassNear:    UIColor(r: 122, g: 184, b: 96),
                grassFar:     UIColor(r: 88,  g: 148, b: 78),
                foliage:      UIColor(r: 56,  g: 124, b: 76),
                foliageDark:  UIColor(r: 36,  g: 88,  b: 58),
                mountainNear: UIColor(r: 110, g: 130, b: 156),
                mountainMid:  UIColor(r: 138, g: 156, b: 178),
                mountainFar:  UIColor(r: 178, g: 196, b: 212),
                rock:         UIColor(r: 132, g: 124, b: 112),
                // Brass accent — warm, slightly oxidized. Reads as polished
                // copper against the alpine sky.
                accent:       UIColor(r: 199, g: 148, b: 71),
                // Charcoal forest-green rifle stock (was steel blue) so the
                // rifle blends into the wilderness theming.
                rifleStock:     UIColor(r: 33,  g: 46,  b: 41),
                rifleGrip:      UIColor(r: 60,  g: 40,  b: 32),
                // Brass receiver / scope-body accent.
                rifleAccent:    UIColor(r: 184, g: 132, b: 64)
            )
        case .desertCanyon:
            return Palette(
                skyTop:       UIColor(r: 220, g: 130, b: 110),
                skyHorizon:   UIColor(r: 248, g: 196, b: 132),
                grassNear:    UIColor(r: 196, g: 148, b: 86),
                grassFar:     UIColor(r: 168, g: 116, b: 68),
                foliage:      UIColor(r: 134, g: 152, b: 78),
                foliageDark:  UIColor(r: 96,  g: 110, b: 56),
                mountainNear: UIColor(r: 156, g: 90,  b: 70),
                mountainMid:  UIColor(r: 192, g: 122, b: 90),
                mountainFar:  UIColor(r: 224, g: 168, b: 138),
                rock:         UIColor(r: 138, g: 80,  b: 60),
                // Brass accent — slightly darker brass to hold against the
                // already-warm desert sky.
                accent:       UIColor(r: 196, g: 140, b: 62),
                // Charcoal forest-green stock — pulls the rifle away from the
                // canyon orange into a cooler, more grounded base.
                rifleStock:     UIColor(r: 39,  g: 52,  b: 44),
                rifleGrip:      UIColor(r: 78,  g: 52,  b: 36),
                // Oxidized copper accent.
                rifleAccent:    UIColor(r: 178, g: 108, b: 56)
            )
        case .forestClearing:
            return Palette(
                skyTop:       UIColor(r: 122, g: 144, b: 156),
                skyHorizon:   UIColor(r: 200, g: 210, b: 196),
                grassNear:    UIColor(r: 68,  g: 124, b: 70),
                grassFar:     UIColor(r: 42,  g: 92,  b: 56),
                foliage:      UIColor(r: 36,  g: 80,  b: 50),
                foliageDark:  UIColor(r: 22,  g: 56,  b: 36),
                mountainNear: UIColor(r: 60,  g: 86,  b: 72),
                mountainMid:  UIColor(r: 96,  g: 118, b: 100),
                mountainFar:  UIColor(r: 142, g: 156, b: 138),
                rock:         UIColor(r: 88,  g: 82,  b: 72),
                // Brass — warm against the heavy forest greens.
                accent:       UIColor(r: 199, g: 148, b: 71),
                // Deep charcoal-green stock — the rifle disappears into the
                // forest until the brass receiver catches the light.
                rifleStock:     UIColor(r: 28,  g: 40,  b: 33),
                rifleGrip:      UIColor(r: 52,  g: 38,  b: 28),
                // Brass accent.
                rifleAccent:    UIColor(r: 184, g: 132, b: 64)
            )
        case .coastalBluff:
            // Coastal bluff: pale sandy ground, sun-bleached dune grass, chalky
            // cliffs (very desaturated mountains), saturated sea-sky blue. The
            // ocean itself is added as a blue plane behind the target in
            // MarksmanScene — that's the strongest "this is the coast" cue.
            return Palette(
                skyTop:       UIColor(r: 60,  g: 142, b: 220),
                skyHorizon:   UIColor(r: 196, g: 224, b: 232),
                grassNear:    UIColor(r: 224, g: 208, b: 168),   // pale sand
                grassFar:     UIColor(r: 196, g: 178, b: 140),   // weathered sand
                foliage:      UIColor(r: 168, g: 188, b: 116),   // dune grass green-yellow
                foliageDark:  UIColor(r: 124, g: 146, b: 88),
                mountainNear: UIColor(r: 210, g: 204, b: 188),   // chalky cliffs
                mountainMid:  UIColor(r: 222, g: 222, b: 218),
                mountainFar:  UIColor(r: 232, g: 236, b: 240),
                rock:         UIColor(r: 178, g: 168, b: 152),
                // Brass accent — warm pop against the cool sea-sky blues.
                accent:       UIColor(r: 199, g: 148, b: 71),
                // Charcoal forest-green stock holds even on the bright coast.
                rifleStock:     UIColor(r: 33,  g: 46,  b: 41),
                rifleGrip:      UIColor(r: 60,  g: 48,  b: 38),
                // Brass receiver.
                rifleAccent:    UIColor(r: 184, g: 132, b: 64)
            )
        }
    }
}

extension UIColor {
    convenience init(r: Int, g: Int, b: Int, a: CGFloat = 1) {
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    /// Parse a 6-character hex string ("C03030") to a UIColor.
    convenience init(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&rgb)
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255
        let b = CGFloat(rgb & 0x0000FF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}
