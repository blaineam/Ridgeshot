import SwiftUI
import RidgeshotCore

/// Brass — Ridgeshot's primary accent, used for the active-shooter highlight,
/// the target icon, and other HUD callouts. Centralized here so the whole
/// HUD reads as a single material (polished receiver brass against charcoal).
/// Replaces the SwiftUI system `.orange` that the HUD inherited from Pinline.
private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)

struct HUDView: View {
    let match: Match
    @ObservedObject var engine: ShotEngine
    @Binding var sightZoomed: Bool
    @Environment(\.horizontalSizeClass) private var hSizeClass

    /// `.regular` width is iPad portrait; iPhone (even Pro Max) is `.compact`.
    /// Used to bump every HUD chip's footprint + type size so they don't read
    /// like postage stamps on the iPad canvas.
    private var isWide: Bool { hSizeClass == .regular }

    /// close button inset (12) + diameter (32) + gap (12).
    static let closeButtonClearance: CGFloat = 56

    var body: some View {
        VStack {
            HStack(spacing: isWide ? 22 : 14) {
                PlayerScoreChip(
                    player: match.player1,
                    score: match.score(for: .one),
                    isShooter: match.currentShooter == .one,
                    slotID: "p1"
                )
                Spacer()
                EndPill(endIndex: match.endIndex, format: match.format,
                        shotIndex: match.shotIndex)
                Spacer()
                // SOLO rounds have no opponent — render an invisible
                // placeholder chip so the end pill stays centred without
                // showing a ghost player.
                PlayerScoreChip(
                    player: match.player2,
                    score: match.score(for: .two),
                    isShooter: !match.isSolo && match.currentShooter == .two,
                    slotID: "p2"
                )
                .opacity(match.isSolo ? 0 : 1)
                .accessibilityHidden(match.isSolo)
            }
            // Leading inset clears GameView's 32pt close button (12pt
            // inset) plus a 12pt gap, so the X never overlaps the P1 chip.
            // Trailing stays at the original inset to keep clear of the
            // Duo status column.
            .padding(.leading, HUDView.closeButtonClearance)
            .padding(.trailing, isWide ? 28 : 16)
            .padding(.top, isWide ? 14 : 8)

            Spacer()

            HStack(alignment: .bottom, spacing: isWide ? 20 : 12) {
                StationInfoCard(station: engine.station)
                Spacer()
                WindReadout(wind: engine.station.wind)
            }
            .padding(.horizontal, isWide ? 28 : 16)
            .padding(.bottom, sightZoomed ? 4 : (isWide ? 140 : 100))
        }
    }
}

private struct PlayerScoreChip: View {
    let player: Player
    let score: Int
    let isShooter: Bool
    /// "p1" / "p2" — XCUITest identifier prefix (no visual effect).
    let slotID: String
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var isWide: Bool { hSizeClass == .regular }

    /// Per-player tracer / bullet-hole colour. We use this to tint
    /// the HUD chip's name + avatar so the user can read "this is my
    /// chip, this is theirs" at a glance — matching the colour cue
    /// already present on the target face for bullet holes and on
    /// the in-flight tracer streak. Falls back to white when the
    /// stored raw value doesn't decode.
    private var playerTint: Color {
        BulletTrailColor(rawValue: player.trailColorRaw)?.swiftUIColor ?? .white
    }

    var body: some View {
        VStack(spacing: isWide ? 6 : 4) {
            // **Always tinted with the player's chosen colour.** Earlier
            // builds switched avatar + name to brass when this chip
            // belonged to the active shooter, which was visually
            // confusing — players couldn't tell whose chip was whose
            // because the colour cue kept flipping mid-match. Active-
            // turn cue moved to the chip border + glow only.
            Image(systemName: player.avatarSymbol)
                .font(isWide ? .title : .title3)
                .foregroundStyle(playerTint)
            Text(player.displayName)
                .font((isWide ? Font.subheadline : Font.footnote).bold())
                .lineLimit(1)
                .foregroundStyle(playerTint)
                .accessibilityIdentifier("hud.\(slotID).name")
            Text("\(score)")
                .font(.system(size: isWide ? 38 : 28, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .accessibilityIdentifier("hud.\(slotID).score")
        }
        .padding(.vertical, isWide ? 14 : 10)
        .padding(.horizontal, isWide ? 12 : 8)
        .frame(width: isWide ? 150 : 108)
        // Opaque tinted fill instead of .ultraThinMaterial: the material's
        // offscreen Gaussian-blur pass adds compose cost during route
        // transitions (Game→Results was sometimes taking 5-10s as SwiftUI
        // tore down 4 ultraThinMaterial backgrounds on HUD chips while
        // the destination view was composing).
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        // Active-turn cue: thick brass border + glow on the shooter,
        // thin subtle border in the player's own tint otherwise.
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isShooter ? brass : playerTint.opacity(0.4),
                        lineWidth: isShooter ? 3.5 : 1.5)
        )
        .shadow(color: isShooter ? brass.opacity(0.55) : .black.opacity(0.3),
                radius: isShooter ? 10 : 6, y: 2)
    }
}

private struct EndPill: View {
    let endIndex: Int
    let format: MatchFormat
    let shotIndex: Int
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var isWide: Bool { hSizeClass == .regular }

    var body: some View {
        VStack(spacing: isWide ? 4 : 3) {
            Text("END \(endIndex + 1)/\(format.endsCount)")
                .font((isWide ? Font.subheadline : Font.footnote).bold())
                .kerning(0.5)
                .accessibilityIdentifier("hud.end")
            Text("Shot \(shotIndex + 1)/\(format.shotsPerEnd)")
                .font((isWide ? Font.footnote : Font.caption).monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("hud.shot")
        }
        .padding(.horizontal, isWide ? 22 : 16)
        .padding(.vertical, isWide ? 14 : 10)
        // Opaque tinted fill instead of .ultraThinMaterial: the material's
        // offscreen Gaussian-blur pass adds compose cost during route
        // transitions (Game→Results was sometimes taking 5-10s as SwiftUI
        // tore down 4 ultraThinMaterial backgrounds on HUD chips while
        // the destination view was composing).
        .background(Color.black.opacity(0.55))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

private struct StationInfoCard: View {
    let station: ShotStation
    @EnvironmentObject private var units: UnitsPreference
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var isWide: Bool { hSizeClass == .regular }

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 8 : 6) {
            Label {
                Text(station.target.displayName).font((isWide ? Font.subheadline : Font.footnote).bold())
                    .accessibilityIdentifier("hud.station.target")
            } icon: {
                Image(systemName: iconName(for: station.target)).foregroundStyle(brass)
            }
            Text(units.formatDistance(meters: station.distanceMeters))
                .font(.system(size: isWide ? 30 : 22, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .accessibilityIdentifier("hud.station.distance")
            HStack(spacing: 6) {
                Image(systemName: timeIcon(for: station.timeOfDay))
                    .foregroundStyle(.secondary)
                Text(station.sceneTheme.displayName)
                if station.weather != .clear {
                    Image(systemName: weatherIcon(for: station.weather))
                        .foregroundStyle(.cyan)
                }
            }
            .font(isWide ? .caption : .caption2)
            .foregroundStyle(.secondary)
        }
        .padding(isWide ? 16 : 12)
        // Opaque tinted fill instead of .ultraThinMaterial: the material's
        // offscreen Gaussian-blur pass adds compose cost during route
        // transitions (Game→Results was sometimes taking 5-10s as SwiftUI
        // tore down 4 ultraThinMaterial backgrounds on HUD chips while
        // the destination view was composing).
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
    }

    private func timeIcon(for t: TimeOfDay) -> String {
        switch t {
        case .sunrise: return "sunrise.fill"
        case .noon: return "sun.max.fill"
        case .sunset: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }
    private func weatherIcon(for w: Weather) -> String {
        switch w {
        case .clear: return "sun.max"
        case .rain: return "cloud.rain.fill"
        case .snow: return "snowflake"
        }
    }
    private func iconName(for target: TargetKind) -> String {
        switch target {
        case .olympic: return "scope"
        case .foamWhitetail, .foamElk, .foamTurkey, .foamBoar: return "pawprint.fill"
        case .steelPlate: return "shield.fill"
        case .bottleSmall, .bottleMedium, .bottleLarge: return "wineglass.fill"
        }
    }
}

private struct WindReadout: View {
    let wind: Wind
    @EnvironmentObject private var units: UnitsPreference
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var isWide: Bool { hSizeClass == .regular }

    var body: some View {
        // BIG number = lateral component (what actually pushes the bullet
        // sideways). Small caption = total wind speed so the player knows
        // a "5 mph" wind that's mostly head-on shows up as e.g. "2 mph
        // lateral / 5 mph total". Earlier the BIG number was lateral only
        // and players assumed that was the total wind speed, which made
        // the bullet-drift behaviour read as inconsistent.
        let lateral = wind.lateralComponent           // + = pushes bullet RIGHT
        let headOn = wind.headOnComponent             // + = head wind (slows bullet, more drop)
        let total = wind.speedMetersPerSecond
        let isCalm = total < 0.4

        // Wind direction arrow — rotates to show wind's actual 2D velocity
        // direction (downwind: where the wind is BLOWING TO).
        //   arrow.up    = tail wind (blowing toward target)
        //   arrow.down  = head wind (blowing toward shooter)
        //   arrow.right = cross wind blowing right
        //   arrow.left  = cross wind blowing left
        //   diagonals   = mixed
        // angle = atan2(lateral, -headOn): 0 = up (tail), π = down (head).
        let windAngle = atan2(lateral, -headOn)

        // Lateral / head-on text label so the player knows the BREAKDOWN
        // beyond just direction. "HEAD" / "TAIL" / "CROSS" / etc.
        let directionLabel: String = {
            if isCalm { return String(localized: "CALM") }
            let h: String? = headOn > 0.4 ? String(localized: "HEAD") : (headOn < -0.4 ? String(localized: "TAIL") : nil)
            let l: String? = lateral > 0.4 ? String(localized: "RIGHT") : (lateral < -0.4 ? String(localized: "LEFT") : nil)
            switch (l, h) {
            case let (l?, h?): return "\(l) · \(h)"
            case let (l?, nil): return l
            case let (nil, h?): return h
            case (nil, nil): return "—"
            }
        }()

        return VStack(spacing: isWide ? 6 : 4) {
            // Big rotating arrow + total wind speed. Arrow stays visible
            // even for pure head/tail wind (rotates to point down/up).
            HStack(spacing: 6) {
                Image(systemName: "arrow.up")
                    .font((isWide ? Font.title : Font.title3).bold())
                    .foregroundStyle(isCalm ? Color.secondary : Color.cyan)
                    .rotationEffect(.radians(windAngle))
                    .opacity(isCalm ? 0.4 : 1)
                Text(units.formatWindSpeed(metersPerSecond: total))
                    .font(.system(size: isWide ? 30 : 22, weight: .heavy, design: .rounded).monospacedDigit())
                    .accessibilityIdentifier("hud.wind")
            }
            Text(directionLabel)
                .font((isWide ? Font.caption : Font.caption2).bold())
                .foregroundStyle(.secondary)
            Text(units.windSpeedUnitLabel)
                .font(isWide ? .caption : .caption2)
                .accessibilityIdentifier("hud.wind.unit")
                .foregroundStyle(.tertiary)
        }
        .padding(isWide ? 16 : 12)
        .frame(width: isWide ? 168 : 124)
        // Opaque tinted fill instead of .ultraThinMaterial: the material's
        // offscreen Gaussian-blur pass adds compose cost during route
        // transitions (Game→Results was sometimes taking 5-10s as SwiftUI
        // tore down 4 ultraThinMaterial backgrounds on HUD chips while
        // the destination view was composing).
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
    }
}
