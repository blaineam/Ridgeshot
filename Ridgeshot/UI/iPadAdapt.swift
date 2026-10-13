import SwiftUI

/// Width caps applied to vertical "column" layouts so they don't stretch
/// edge-to-edge on iPad. iPhone Pro Max is ~430pt wide, so any value above
/// that is a no-op on phones — only iPad gets the centred-column treatment.
enum iPadAdapt {
    /// Standard menu/lobby/results content column — buttons, pickers, single
    /// short scrollable lists.
    static let standardContentWidth: CGFloat = 480

    /// Wider column for richer pages like Results (two score columns side by
    /// side + the per-end strip).
    static let wideContentWidth: CGFloat = 560
}

/// Pure size-based layout decision for wide canvases (iPad landscape, the
/// iPhone Duo opened panel ~951x669). Decided from the size a view is given,
/// not from size classes, so split-view and folded states resolve correctly.
enum PlayLayout {
    static func isWide(_ size: CGSize) -> Bool {
        size.width >= size.height * 1.25 && size.height >= 400 && size.width >= 600
    }

    /// In-game close (X) button inset from the safe-area edge. Wide canvases
    /// are the rounded-corner devices (Duo panels, iPad), where the bare
    /// 12/4pt inset puts the X under the bezel curve — push it in by about
    /// the corner radius.
    static func closeLeading(_ size: CGSize) -> CGFloat { isWide(size) ? 28 : 12 }
    static func closeTop(_ size: CGSize) -> CGFloat { isWide(size) ? 24 : 4 }
    static let closeDiameter: CGFloat = 32
    static let closeGap: CGFloat = 12
    /// Leading inset the HUD top row needs so the P1 score chip clears the X.
    static func hudLeading(_ size: CGSize) -> CGFloat {
        closeLeading(size) + closeDiameter + closeGap
    }
}

extension View {
    /// Cap this view's max width so it reads as a centred column on iPad while
    /// leaving iPhone untouched.
    func iPadCenteredColumn(width: CGFloat = iPadAdapt.standardContentWidth) -> some View {
        self.frame(maxWidth: width)
            .frame(maxWidth: .infinity)        // center within the parent
    }
}
