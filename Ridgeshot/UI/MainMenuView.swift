import MillerSuite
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
    @State private var packRequest: PacksRequest?
    @ObservedObject private var packs = PackStore.shared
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
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)

    var body: some View {
        ZStack {
            atmosphericBackground
                .ignoresSafeArea()

            // Small resizable windows (iPadOS) can be shorter than the menu's
            // fixed content — fall back to scrolling instead of clipping.
            GeometryReader { geo in
                if PlayLayout.isWide(geo.size) {
                    wideMenu
                } else {
                    ViewThatFits(in: .vertical) {
                        menuStack(spaced: true)
                        ScrollView(showsIndicators: false) { menuStack(spaced: false) }
                    }
                }
            }
        }
        .onAppear {
            pinlog("MainMenuView.onAppear")
            animateIn()
            if session.screenshotShowsPacks { packRequest = PacksRequest() }
            PlansOffer.center.calmMoment()
            pinlog("MainMenuView.onAppear DONE")
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .presentationDetents([.medium, .large])
        }
        .packSheet($packRequest, ageGate: session.ageGate)
        .onDisappear { PlansOffer.center.startedSomething() }
        .suiteOffer(PlansOffer.center) {
            PackSheet(isPresented: PlansOffer.center.presentation)
                .environmentObject(session.ageGate)
        }
    }

    /// Two-column layout for wide canvases (iPhone Duo opened panel, iPad
    /// landscape): brand + selectors on the left, primary actions on the
    /// right. Decided by `PlayLayout.isWide` from the size the view is given.
    private var wideMenu: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 8)
            HStack(alignment: .center, spacing: 32) {
                VStack(spacing: 22) {
                    titleBlock(twoColumn: true)
                    selectors
                }
                .frame(maxWidth: .infinity)
                actions
                    .frame(maxWidth: 380)
                    .frame(maxWidth: .infinity)
                    .opacity(buttonsAppeared ? 1 : 0)
            }
            .padding(.horizontal, 36)
            Spacer(minLength: 8)
            footer
        }
    }

    /// `spaced: true` centers with Spacers (normal full-size layout);
    /// `spaced: false` is the compact scrolling variant where Spacers would
    /// collapse anyway — fixed spacing keeps it tidy.
    private func menuStack(spaced: Bool) -> some View {
        VStack(spacing: spaced ? 0 : 16) {
            topBar
            if spaced { Spacer(minLength: 12) }
            titleBlock(twoColumn: false)
            if spaced { Spacer(minLength: 24) }
            controls
                .opacity(buttonsAppeared ? 1 : 0)
                .offset(y: buttonsAppeared ? 0 : 24)
            if spaced { Spacer(minLength: 16) }
            footer
        }
        .padding(.vertical, spaced ? 0 : 12)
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

                // Hero reticle — centred above the RIDGESHOT title so the
                // Christmas-tree subtension reads as the menu's focal point.
                MenuReticle()
                    .scaleEffect(2.4)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.18)
                    .opacity(0.95)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
            }
        }
    }

    // MARK: - Title + top bar

    private var topBar: some View {
        HStack {
            SuitePlansButton(owned: packs.ownsSomething, colors: [Color(red: 0.62, green: 0.36, blue: 0.34), Color(red: 0.32, green: 0.22, blue: 0.42)]) {
                haptics.uiSelect()
                packRequest = PacksRequest()
            }
            .padding(.leading, 12)
            .padding(.top, 6)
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
            .accessibilityIdentifier("menu.settings")
            .padding(.trailing, 12)
            .padding(.top, 6)
        }
    }

    private func titleBlock(twoColumn: Bool) -> some View {
        // Title: bigger on iPad, comfortably sized on iPhone so 9 letters
        // + kerning + horizontal padding never trip a line wrap. Belt-
        // and-suspenders: lineLimit(1) + minimumScaleFactor so any
        // smaller-than-default device (mini, Dynamic Type bumps) still
        // renders the title on a single line.
        let titleSize: CGFloat = (isWide && !twoColumn) ? 104 : 56
        let titleKerning: CGFloat = (isWide && !twoColumn) ? 12 : 6
        return VStack(spacing: 10) {
            ZStack {
                Text("RIDGESHOT")
                    .font(.system(size: titleSize, weight: .black, design: .rounded))
                    .kerning(titleKerning)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(brass)
                    .blur(radius: 18)
                    .opacity(0.7)

                Text("RIDGESHOT")
                    .font(.system(size: titleSize, weight: .black, design: .rounded))
                    .kerning(titleKerning)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(LinearGradient(
                        colors: [
                            Color(red: 0.94, green: 0.92, blue: 0.84),
                            Color(red: 0.78, green: 0.58, blue: 0.28),
                            Color(red: 0.62, green: 0.40, blue: 0.20)
                        ],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
                    .accessibilityIdentifier("menu.title")
            }
            .padding(.horizontal, 16)
            .scaleEffect(titleAppeared ? 1.0 : 0.85)
            .opacity(titleAppeared ? 1 : 0)

            HStack(spacing: 14) {
                Image(systemName: "scope")
                    .foregroundStyle(brass.opacity(0.85))
                Text("TAP · HOLD · BREAK")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.85))
                Image(systemName: "scope")
                    .foregroundStyle(brass.opacity(0.85))
            }
            .opacity(titleAppeared ? 1 : 0)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 14) {
            selectors
            actions
        }
        .padding(.horizontal, 28)
        // iPad cap — without this the menu buttons stretch ~1000pt wide.
        .iPadCenteredColumn()
    }

    /// Target + format pickers (left column on wide canvases).
    private var selectors: some View {
        VStack(spacing: 14) {
            // Target picker — pulled out of Settings so the user can
            // pick which target kind they want for each new match
            // without diving into a separate screen. Mode selection
            // persists via `session.preferredTargetMode` so the same
            // pick sticks across launches; the picker just makes it
            // visible-and-changeable at the moment of choosing how to
            // play.
            TargetModePicker(selection: $session.preferredTargetMode, accent: brass)
            RangePicker(selection: Binding(get: { session.effectiveRange }, set: { session.preferredRange = $0 }),
                        unlocked: packs.unlocked, accent: brass,
                        onLocked: { packRequest = PacksRequest(focus: $0) })
            FormatPicker(selection: $selectedFormat, accent: brass)
                .padding(.bottom, 4)
        }
    }

    /// Primary action buttons (right column on wide canvases).
    private var actions: some View {
        VStack(spacing: 14) {
            MenuButton(
                title: "Solo round",
                identifier: "menu.solo",
                systemImage: "person.fill",
                accent: brass
            ) {
                // Single-player round: same formats, same deterministic
                // station rotation, no opponent. Score chases the local
                // personal best shown on the results screen.
                haptics.uiSelect()
                session.startSoloMatch(format: selectedFormat)
            }
            MenuButton(
                title: "Pass-and-play",
                identifier: "menu.passAndPlay",
                systemImage: "person.2.fill",
                accent: brass
            ) {
                haptics.uiSelect()
                session.startLocalMatch(format: selectedFormat)
            }
            MenuButton(
                title: "Online match",
                identifier: "menu.online",
                systemImage: "antenna.radiowaves.left.and.right",
                accent: brass
            ) {
                // Go to the Game Center turn-based lobby. The matchmaker UI
                // there lets the user pick: quick match, invite a friend,
                // resume a pending match, or remove an old one.
                haptics.uiSelect()
                session.route = .lobby(selectedFormat)
            }
            MenuButton(
                title: "Play with friends",
                identifier: "menu.friends",
                systemImage: "link",
                accent: brass
            ) {
                // Invite by link: a friend on iOS or in any browser (Android
                // included) joins over the Tether relay. Needs a network.
                haptics.uiSelect()
                session.openFriends(format: selectedFormat)
            }
            MenuButton(
                title: "Leaderboard",
                identifier: "menu.leaderboard",
                systemImage: "trophy.fill",
                accent: brass
            ) {
                haptics.uiSelect()
                session.route = .leaderboard
            }
        }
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
                .accessibilityIdentifier("menu.footer")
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
/// Small Christmas-tree reticle echoing the in-game scope picture.
/// Drawn flat in a Canvas — etched bone crosshair + tree-pattern
/// elevation hashes + a brass illuminated center dot.
private struct MenuReticle: View {
    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let etch = Color(red: 0.94, green: 0.92, blue: 0.84).opacity(0.92)
            let brass = Color(red: 0.92, green: 0.70, blue: 0.32)

            // Horizontal hair with center gap
            let crossLen: CGFloat = size.width * 0.40
            let crossGap: CGFloat = size.width * 0.05
            let crossWidth: CGFloat = max(1.2, size.width * 0.028)
            var hLeft = Path()
            hLeft.move(to: CGPoint(x: center.x - crossLen, y: center.y))
            hLeft.addLine(to: CGPoint(x: center.x - crossGap, y: center.y))
            ctx.stroke(hLeft, with: .color(etch), lineWidth: crossWidth)
            var hRight = Path()
            hRight.move(to: CGPoint(x: center.x + crossGap, y: center.y))
            hRight.addLine(to: CGPoint(x: center.x + crossLen, y: center.y))
            ctx.stroke(hRight, with: .color(etch), lineWidth: crossWidth)

            // Vertical hair (short up, longer down to make room for the tree)
            var vUp = Path()
            vUp.move(to: CGPoint(x: center.x, y: center.y - crossLen * 0.55))
            vUp.addLine(to: CGPoint(x: center.x, y: center.y - crossGap))
            ctx.stroke(vUp, with: .color(etch), lineWidth: crossWidth)
            var vDown = Path()
            vDown.move(to: CGPoint(x: center.x, y: center.y + crossGap))
            vDown.addLine(to: CGPoint(x: center.x, y: center.y + crossLen))
            ctx.stroke(vDown, with: .color(etch), lineWidth: crossWidth)

            // Christmas-tree elevation hashes below center
            let hashSpacing = size.width * 0.075
            let hashWidth = max(1, size.width * 0.022)
            for i in 1...4 {
                let y = center.y + CGFloat(i) * hashSpacing
                let halfHash = size.width * 0.05 + CGFloat(i - 1) * (size.width * 0.022)
                var h = Path()
                h.move(to: CGPoint(x: center.x - halfHash, y: y))
                h.addLine(to: CGPoint(x: center.x + halfHash, y: y))
                ctx.stroke(h, with: .color(etch), lineWidth: hashWidth)

                // Windage ticks for rows 2+
                if i >= 2 {
                    for t in 1...i {
                        let dx = halfHash + CGFloat(t) * (size.width * 0.035)
                        var tickR = Path()
                        tickR.move(to: CGPoint(x: center.x + dx, y: y - size.width * 0.012))
                        tickR.addLine(to: CGPoint(x: center.x + dx, y: y + size.width * 0.012))
                        ctx.stroke(tickR, with: .color(etch), lineWidth: hashWidth * 0.7)
                        var tickL = Path()
                        tickL.move(to: CGPoint(x: center.x - dx, y: y - size.width * 0.012))
                        tickL.addLine(to: CGPoint(x: center.x - dx, y: y + size.width * 0.012))
                        ctx.stroke(tickL, with: .color(etch), lineWidth: hashWidth * 0.7)
                    }
                }
            }

            // Brass illuminated center dot with soft glow
            let dotR = size.width * 0.055
            ctx.fill(
                Path(ellipseIn: CGRect(
                    x: center.x - dotR, y: center.y - dotR,
                    width: dotR * 2, height: dotR * 2
                )),
                with: .color(brass)
            )
        }
        .frame(width: 60, height: 60)
        .shadow(color: Color(red: 0.95, green: 0.62, blue: 0.20).opacity(0.55), radius: 8)
    }
}

// MARK: - Format picker + menu button

/// Target-kind picker on the main menu — surfaces the four target
/// modes (Olympic paper, 3D animals, steel plates, bottle blast) as
/// horizontally-scrolling chips. Moved here from `SettingsView` so the
/// user can pick the target for the next match at the moment of
/// choosing how to play, not by drilling into a separate screen.
/// Settings now only holds genuine "preferences" (trail color,
/// reticle style, units) — this is closer to "what game mode" and
/// belongs at the entry point.
private struct TargetModePicker: View {
    @Binding var selection: TargetMode
    let accent: Color
    @EnvironmentObject private var haptics: HapticsManager
    /// Age gate: non-adult-verified users never see the 3D Animals mode
    /// (Olympic / Steel Plates / Bottle Blast are not gated) — no locked
    /// or disabled entry, the mode simply doesn't exist here. Adults
    /// verify once via the Settings "Age Verification" row (iOS 26.2+),
    /// after which the mode appears in this picker.
    @EnvironmentObject private var ageGate: AgeGateService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TARGETS")
                .font(.caption2.bold())
                .tracking(2)
                .foregroundStyle(.white.opacity(0.55))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ContentGate.allowedTargetModes(isAdultVerified: ageGate.isAdultVerified),
                            id: \.self) { mode in
                        Button {
                            haptics.uiTick()
                            selection = mode
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: icon(for: mode))
                                    .font(.callout.bold())
                                Text(mode.displayName)
                                    .font(.subheadline.bold())
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .background(
                                selection == mode
                                    ? AnyShapeStyle(LinearGradient(
                                        colors: [accent, accent.opacity(0.7)],
                                        startPoint: .leading, endPoint: .trailing
                                      ))
                                    : AnyShapeStyle(Color.white.opacity(0.08))
                            )
                            .foregroundColor(selection == mode ? .black : .white)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(selection == mode ? accent : .clear, lineWidth: 1.5)
                            )
                        }
                        .accessibilityIdentifier("menu.targetMode.\(mode.rawValue)")
                        .accessibilityAddTraits(selection == mode ? .isSelected : [])
                    }
                    .padding(.horizontal, 4)

                    // NO locked/disabled 3D Animals chip here. Age-gated
                    // content is hidden entirely for non-verified users —
                    // the picker renders only `allowedTargetModes`. The
                    // adult discovery path is the Settings "Age
                    // Verification" row; once verified the mode simply
                    // appears in this picker.
                }
            }
            // **Explicit height + mask.** The horizontal ScrollView
            // collapsed to 0 height when `.mask` was applied without
            // a frame (the mask geometry and the scroll-content
            // geometry deadlocked the layout pass on iOS 26). Pin
            // the frame first, THEN apply the mask — the mask fades
            // the content itself to transparent so whatever the
            // menu's dusk-sky atmospheric background happens to be
            // at this Y shows through cleanly, no hardcoded edge
            // colour required.
            .frame(height: 52)
            .mask(
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.05),
                        .init(color: .black, location: 0.95),
                        .init(color: .clear, location: 1.0)
                    ]),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
    }

    private func icon(for mode: TargetMode) -> String {
        switch mode {
        case .olympic:     return "scope"
        case .animalsOnly: return "pawprint.fill"
        case .steelOnly:   return "circle.hexagongrid.fill"
        case .bottleBlast: return "wineglass.fill"
        }
    }
}

/// Range picker: the free random range plus the curated range packs. A
/// locked range stays visible with a lock and opens the pack sheet; it never
/// blocks anything else. Only the player who STARTS a match needs the pack.
private struct RangePicker: View {
    @Binding var selection: PackID?
    let unlocked: Set<PackID>
    let accent: Color
    let onLocked: (PackID?) -> Void
    @EnvironmentObject private var haptics: HapticsManager
    @EnvironmentObject private var ageGate: AgeGateService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("RANGE")
                    .font(.caption2.bold())
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Button("Packs") { haptics.uiTick(); onLocked(nil) }
                    .font(.caption.bold())
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("menu.packs")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(title: Text("Random"), symbol: "dice", isSelected: selection == nil, id: "menu.range.random") {
                        selection = nil
                    }
                    ForEach(ContentGate.allowedRangePacks(isAdultVerified: ageGate.isAdultVerified), id: \.self) { pack in
                        let isOpen = unlocked.contains(pack)
                        chip(title: Text(pack.title), symbol: isOpen ? pack.symbol : "lock.fill",
                             isSelected: selection == pack, id: "menu.range.\(pack.rawValue)") {
                            if isOpen { selection = pack } else { onLocked(pack) }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 52)
            Text("Applies to Solo round, Pass-and-play and Play with friends. Scores on pack ranges stay on this device.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func chip(title: Text, symbol: String, isSelected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            haptics.uiTick()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.callout.bold())
                title.font(.subheadline.bold())
            }
            .padding(.horizontal, 18)
            .frame(height: 40)
            .background(isSelected
                        ? AnyShapeStyle(LinearGradient(colors: [accent, accent.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                        : AnyShapeStyle(Color.white.opacity(0.08)))
            .foregroundColor(isSelected ? .black : .white)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isSelected ? accent : .clear, lineWidth: 1.5))
        }
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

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
                .accessibilityIdentifier("menu.format.\(format.rawValue)")
                .accessibilityAddTraits(selection == format ? .isSelected : [])
            }
        }
    }

    /// "6×5 to 30" — ends × shots per end, first to N points.
    private func blurb(ends: Int, shots: Int, target: Int) -> String {
        String(localized: "\(ends)×\(shots) to \(target)")
    }

    private func formatBlurb(_ f: MatchFormat) -> String {
        switch f {
        case .quickfire: return blurb(ends: 3, shots: 3, target: 18)
        case .classic: return blurb(ends: 6, shots: 5, target: 30)
        case .tournament: return blurb(ends: 10, shots: 3, target: 30)
        }
    }
}

private struct MenuButton: View {
    let title: LocalizedStringKey
    /// XCUITest handle (RidgeshotUITests). No visual effect.
    let identifier: String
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
        .accessibilityIdentifier(identifier)
    }
}
