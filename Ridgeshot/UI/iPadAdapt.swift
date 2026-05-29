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

extension View {
    /// Cap this view's max width so it reads as a centred column on iPad while
    /// leaving iPhone untouched.
    func iPadCenteredColumn(width: CGFloat = iPadAdapt.standardContentWidth) -> some View {
        self.frame(maxWidth: width)
            .frame(maxWidth: .infinity)        // center within the parent
    }
}
