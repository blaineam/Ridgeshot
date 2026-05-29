import SwiftUI
import UIKit

/// Picks black or white as the most-readable text colour against a
/// given background tint. The shared replay banner / pass-screen /
/// any other player-tinted surface uses this so light backgrounds
/// (white, amber, light green) get dark text and dark backgrounds
/// (deep blue, red, purple) get light text — instead of the prior
/// hardcoded `.white` that disappeared on light tints.
///
/// Uses the perceptual luminance formula (Rec. 601 weights) which
/// matches how the human eye reads brightness across the visible
/// spectrum closely enough for a binary black/white choice. The
/// threshold of 0.62 (slightly above linear midpoint) is tuned to
/// favour white text — white on a medium-saturated colour reads
/// better than black on the same hue.
extension Color {
    /// Best readable text colour (black or white) against `self`.
    var bestReadableForeground: Color {
        Color(UIColor(self).bestReadableForeground)
    }
}

extension UIColor {
    var bestReadableForeground: UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        // Rec. 601 perceptual luminance.
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance > 0.62 ? .black : .white
    }
}
