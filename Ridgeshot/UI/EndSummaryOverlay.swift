import SwiftUI
import RidgeshotCore

struct EndSummaryOverlay: View {
    let match: Match
    let onContinue: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("End \(match.endIndex) complete").font(.title3.bold())
                    .accessibilityIdentifier("endSummary.title")
                HStack(spacing: 32) {
                    PlayerTotal(label: match.player1.displayName, value: match.score(for: .one), identifier: "endSummary.p1")
                    // Solo rounds have no second shooter — single total.
                    if !match.isSolo {
                        PlayerTotal(label: match.player2.displayName, value: match.score(for: .two), identifier: "endSummary.p2")
                    }
                }
                Button("Next end") { onContinue() }
                    .accessibilityIdentifier("endSummary.next")
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            .padding(28)
            // Opaque tinted fill — was .regularMaterial; same offscreen
            // blur cost concern as the HUD pills.
            .background(Color(red: 0.10, green: 0.13, blue: 0.20))
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .padding(40)
        }
    }
}

private struct PlayerTotal: View {
    let label: String
    let value: Int
    /// XCUITest handle for the total (no visual effect).
    let identifier: String
    var body: some View {
        VStack {
            Text(label).font(.caption)
            Text("\(value)").font(.system(size: 38, weight: .black, design: .rounded))
                .monospacedDigit()
                .accessibilityIdentifier(identifier)
        }
    }
}
