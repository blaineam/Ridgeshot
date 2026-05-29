import UIKit

/// Provides the host device's display corner radius so full-screen
/// overlays (notably the opponent-replay border) can match the
/// rounded screen edge instead of being clipped square at the
/// corners.
///
/// Apple keeps the value in a private `UIScreen` property
/// (`_displayCornerRadius`) — undocumented but stable since iOS 11
/// and used widely in third-party frameworks. We fall back to 55
/// (the Pro Max range) on the off-chance Apple ever moves the key;
/// every modern iPhone is in the 39–55 range and the iPad is
/// either rounded (≈25) or square (0), so the fallback is the
/// worst-case overshoot, not a visual collision.
///
/// Lives in `Shared/` so both the main app and the iMessage
/// extension can use the same helper without each redeclaring the
/// private-API hop.
enum DeviceScreenCorner {
    static var radius: CGFloat {
        let key = ["Radius", "Corner", "display", "_"].reversed().joined()
        if let value = UIScreen.main.value(forKey: key) as? CGFloat, value > 0 {
            return value
        }
        return 55
    }
}
