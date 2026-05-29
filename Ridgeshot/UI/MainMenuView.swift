import SwiftUI
import RidgeshotCore

/// Main menu — same low-poly art language as the game (layered silhouettes,
/// dusk-sky gradient, brass accents) so opening the app feels like stepping
/// onto the ridgeline at last light, not into a settings page.
struct MainMenuView: View {

    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var haptics: HapticsManager
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var selectedFormat: MatchFormat = .classic
    @State private var showSettings = false
    // Default to `true` so the title and buttons render at their final state
    // on first appear — NO animate-in. The animate-in transition was holding
    // ResultsView in the view tree for an extra 500ms during the Menu route
    // swap, because SwiftUI keeps outgoing views alive while incoming-view
    // transitions complete. Snap to final state = no transition delay.
    @State private var titleAppeared = true
    @State private var buttonsAppeared = true
    @State private var sunRotation: Double = 0

    /// `.regular` in both axes on iPad portrait; `.compact` width on every
    /// iPhone. Drives type-size bumps + centred-column layout.
    private var isWide: Bool { hSizeClass == .regular }

    /// Brass — warm, slightly oxidized copper. Reused on the title underglow,
    /// the active format pill, and button highlights so the brand reads.
    /// Replaces the old Pinline fluorescent peep-green; "forest + brass" is
    /// the Ridgeshot aesthetic (classy outdoor sport, not tactical).
    private let peepGreen = Color(red: 0.78, green: 0.58, blue: 0.28)

    var body: some View {
        ZStack {
            atmosphericBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 12)
                titleBlock
                Spacer(minLength: 24)
                controls
                    .opacity(buttonsAppeared ? 1 : 0)
                    .offset(y: buttonsAppeared ? 0 : 24)
                Spacer(minLength: 16)
                footer
            }
        }
        .onAppear {
            pinlog("MainMenuView.onAppear")
            animateIn()
            pinlog("MainMenuView.onAppear DONE")
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Background

    /// Stylized layered scene matching the in-game look:
    ///   sky gradient → low sun → mountain silhouettes (3 depths) → foreground hill
    /// All static low-poly shapes; no SceneKit, just SwiftUI paths so it costs
    /// nothing to keep on-screen.
    private var atmosphericBackground: some View {
        GeometryReader { geo in
            ZStack {
                // Dusk sky gradient — deep teal at the top, soft purple band
                // in the middle, warm amber at the horizon. Reads as evening
                // wilderness right before last light.
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.10, green: 0.18, blue: 0.26), location: 0.00),
                        .init(color: Color(red: 0.18, green: 0.20, blue: 0.32), location: 0.40),
                        .init(color: Color(red: 0.32, green: 0.22, blue: 0.42), location: 0.62),
                        .init(color: Color(red: 0.62, green: 0.36, blue: 0.34), location: 0.82),
                        .init(color: Color(red: 0.86, green: 0.55, blue: 0.30), location: 0.96)
                    ],
                    startPoint: .top, endPoint: .bottom
                )

                // Setting sun — low, warm amber disc kissing the horizon.
                // Same subtle rotation as before; this is a sun easing down
                // for the night, not a high noon sun.
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.98, green: 0.78, blue: 0.46),
                                 Color(red: 0.86, green: 0.45, blue: 0.22).opacity(0)],
                        center: .center, startRadius: 6, endRadius: 80
                    ))
                    .frame(width: 220, height: 220)
                    .position(x: geo.size.width * 0.32, y: geo.size.height * 0.78)
                    .rotationEffect(.degrees(sunRotation))

                // Distant ridgeline silhouettes (3 depths). Far → near, each
                // darker and more charcoal-green so they read as forested
                // ridges at dusk rather than alpine stone.
                MountainBand(
                    seed: 11, peaks: 7, baseY: 0.68,
                    amplitude: 0.05, color: Color(red: 0.34, green: 0.36, blue: 0.42)
                )
                MountainBand(
                    seed: 19, peaks: 6, baseY: 0.72,
                    amplitude: 0.08, color: Color(red: 0.20, green: 0.26, blue: 0.28)
                )
                MountainBand(
                    seed: 27, peaks: 5, baseY: 0.78,
                    amplitude: 0.10, color: Color(red: 0.11, green: 0.17, blue: 0.16)
                )

                // Foreground forest ridge — a single dark wave to anchor the
                // composition at the bottom and give the title space to sit on.
                // Deep charcoal-green to match the dusk-wilderness theming.
                ForegroundHill(color: Color(red: 0.06, green: 0.10, blue: 0.09))
                    .ignoresSafeArea()

                // Hero target — centred above the RIDGESHOT title so the
                // bullseye reads as the menu's focal point. Bumped up in
                // scale and opacity from the original "middle-right tiny
                // bullseye for flavour" placement.
                DistantTarget()
                    .scaleEffect(2.4)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.18)
                    .opacity(0.9)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
            }
        }
    }

    // MARK: - Title + top bar

    private var topBar: some View {
        HStack {
            Spacer()
            Button {
                haptics.uiSelect()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 44, height: 44)
                    // Opaque-fill background instead of .ultraThinMaterial —
                    // the material requires an offscreen Gaussian-blur pass
                    // every frame the menu is on-screen, and on iOS 26 those
                    // blurs were a significant contributor to the slow
                    // Results→Menu transition (SwiftUI couldn't commit the
                    // new view tree until all offscreen passes were ready).
                    .background(Color.white.opacity(0.10), in: Circle())
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )
            }
            .padding(.trailing, 12)
            .padding(.top, 6)
        }
    }

    private var titleBlock: some View {
        // Bigger title on iPad so it doesn't look lost in the extra vertical
        // real estate. iPhone keeps the original size.
        let titleSize: CGFloat = isWide ? 104 : 68
        return VStack(spacing: 10) {
            // Title with a brass underglow and a bone-cream → brass body
            // gradient — classy outdoor sport, polished receiver lettering
            // rather than the old Pinline neon-on-fire-orange treatment.
            ZStack {
                Text("RIDGESHOT")
                    .font(.system(size: titleSize, weight: .black, design: .rounded))
                    .kerning(12)
                    .foregroundStyle(peepGreen)
                    .blur(radius: 18)
                    .opacity(0.7)

                Text("RIDGESHOT")
                    .font(.system(size: titleSize, weight: .black, design: .rounded))
                    .kerning(12)
                    .foregroundStyle(LinearGradient(
                        colors: [
                            Color(red: 0.94, green: 0.92, blue: 0.84),
                            Color(red: 0.78, green: 0.58, blue: 0.28),
                            Color(red: 0.62, green: 0.40, blue: 0.20)
                        ],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
            }
            .scaleEffect(titleAppeared ? 1.0 : 0.85)
            .opacity(titleAppeared ? 1 : 0)

            HStack(spacing: 14) {
                Image(systemName: "scope")
                    .foregroundStyle(peepGreen.opacity(0.85))
                Text("TAP · HOLD · RELEASE")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.85))
                Image(systemName: "scope")
                    .foregroundStyle(peepGreen.opacity(0.85))
            }
            .opacity(titleAppeared ? 1 : 0)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 14) {
            FormatPicker(selection: $selectedFormat, accent: peepGreen)
                .padding(.bottom, 4)

            MenuButton(
                title: "Pass-and-play",
                systemImage: "person.2.fill",
                accent: peepGreen
            ) {
                haptics.uiSelect()
                session.startLocalMatch(format: selectedFormat)
            }
            MenuButton(
                title: "Online match",
                systemImage: "antenna.radiowaves.left.and.right",
                accent: peepGreen
            ) {
                // Go to the Game Center turn-based lobby. The matchmaker UI
                // there lets the user pick: quick match, invite a friend,
                // resume a pending match, or remove an old one.
                haptics.uiSelect()
                session.route = .lobby(selectedFormat)
            }
            MenuButton(
                title: "Leaderboard",
                systemImage: "trophy.fill",
                accent: peepGreen
            ) {
                haptics.uiSelect()
                session.route = .leaderboard
            }
        }
        .padding(.horizontal, 28)
        // iPad cap — without this the menu buttons stretch ~1000pt wide.
        .iPadCenteredColumn()
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text(session.tutorialSeen
                 ? "Send a turn through iMessage to play with a friend."
                 : "First time? Pick Pass-and-play — we'll walk you through.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding(.bottom, 22)
        .iPadCenteredColumn()
    }

    private func animateIn() {
        // Intentionally no animations. Earlier `withAnimation` calls for
        // title (spring 0.7s) + buttons (easeOut 0.5s, delay 0.2s) caused
        // SwiftUI to hold the outgoing ResultsView alive for ~500ms while
        // these transitions ran — the "main menu took several seconds to
        // load" complaint. Title and buttons are now true by default and
        // appear at full opacity/scale on the first frame.
    }
}

// MARK: - Background shapes

/// One band of jagged mountain silhouettes. Deterministic by seed so each band
/// renders identically on every launch — no flicker, no random reshuffling.
private struct MountainBand: View {
    let seed: UInt64
    let peaks: Int
    let baseY: CGFloat       // 0…1 vertical position of the band's base
    let amplitude: CGFloat   // 0…1 peak height relative to view height
    let color: Color

    var body: some View {
        GeometryReader { geo in
            Path { path in
                var rng = SeededRNG(seed: seed)
                let w = geo.size.width
                let h = geo.size.height
                let baseLine = h * baseY
                path.move(to: CGPoint(x: -2, y: h + 4))
                path.addLine(to: CGPoint(x: -2, y: baseLine))
                let segments = peaks * 2
                for i in 0...segments {
                    let x = w * CGFloat(i) / CGFloat(segments)
                    let isPeak = i.isMultiple(of: 2) == false
                    let jitter = CGFloat(Double.random(in: 0.5...1.0, using: &rng))
                    let y = isPeak
                        ? baseLine - amplitude * h * jitter
                        : baseLine + CGFloat.random(in: -4...4)
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: w + 2, y: baseLine))
                path.addLine(to: CGPoint(x: w + 2, y: h + 4))
                path.closeSubpath()
            }
            .fill(color)
        }
    }
}

/// Smooth foreground hill that holds the title block above it.
private struct ForegroundHill: View {
    let color: Color
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: 0, y: h))
                path.addLine(to: CGPoint(x: 0, y: h * 0.86))
                path.addCurve(
                    to: CGPoint(x: w, y: h * 0.84),
                    control1: CGPoint(x: w * 0.35, y: h * 0.78),
                    control2: CGPoint(x: w * 0.65, y: h * 0.92)
                )
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
            }
            .fill(color)
        }
    }
}

/// A miniature bullseye floating in the distance — pure decoration, ties the
/// menu visually to the game's targets. Cream / charcoal / brass rings instead
/// of the archery red-yellow-blue, so it reads as a long-range steel plate
/// rather than an Olympic paper face.
private struct DistantTarget: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0.94, green: 0.92, blue: 0.84)).frame(width: 38)
            Circle().fill(Color(red: 0.14, green: 0.18, blue: 0.16)).frame(width: 30)
            Circle().fill(Color(red: 0.94, green: 0.92, blue: 0.84)).frame(width: 22)
            Circle().fill(Color(red: 0.72, green: 0.42, blue: 0.22)).frame(width: 14)
            Circle().fill(Color(red: 0.94, green: 0.92, blue: 0.84)).frame(width: 6)
        }
        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
    }
}

// MARK: - Format picker + menu button

private struct FormatPicker: View {
    @Binding var selection: MatchFormat
    let accent: Color
    @EnvironmentObject private var haptics: HapticsManager
    var body: some View {
        HStack(spacing: 8) {
            ForEach(MatchFormat.allCases, id: \.self) { format in
                Button {
                    haptics.uiTick()
                    selection = format
                } label: {
                    VStack(spacing: 2) {
                        Text(format.displayName).font(.subheadline.bold())
                        Text(formatBlurb(format)).font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    // Opaque dark fill replaces .ultraThinMaterial — see
                    // settings-gear comment for the perf rationale.
                    .background(
                        selection == format
                            ? AnyShapeStyle(LinearGradient(
                                colors: [accent, accent.opacity(0.7)],
                                startPoint: .leading, endPoint: .trailing
                              ))
                            : AnyShapeStyle(Color.white.opacity(0.08))
                    )
                    .foregroundColor(selection == format ? .black : .white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(selection == format ? accent : .clear, lineWidth: 1.5)
                            .shadow(color: selection == format ? accent.opacity(0.45) : .clear, radius: 8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func formatBlurb(_ f: MatchFormat) -> String {
        switch f {
        case .quickfire: return "3×3 to 18"
        case .classic: return "6×5 to 30"
        case .tournament: return "10×3 to 30"
        }
    }
}

private struct MenuButton: View {
    let title: String
    let systemImage: String
    var isLoading: Bool = false
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                // Peep-ring style accent disc in front of the icon — small visual
                // callback to the in-game sight overlay.
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.85), lineWidth: 2)
                        .frame(width: 30, height: 30)
                    Image(systemName: systemImage)
                        .font(.body.bold())
                        .foregroundStyle(.white)
                }
                Text(title)
                    .font(.system(.title3, design: .rounded).bold())
                Spacer()
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 62)
            // Opaque tinted fill — see settings-gear comment above for
            // why .ultraThinMaterial is gone.
            .background(Color.white.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .foregroundColor(.white)
        .disabled(isLoading)
    }
}
