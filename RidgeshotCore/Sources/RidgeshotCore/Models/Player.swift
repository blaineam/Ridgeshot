import Foundation

public struct Player: Codable, Sendable, Equatable, Identifiable {
    public let id: String          // GameCenter playerID or local UUID string
    public var displayName: String
    public var avatarSymbol: String  // SF Symbol name used for avatar tile
    /// Hex string (without `#`) for the player's preferred rifle colour — stock/forend
    /// render in this colour when they're shooting. Default for P1 is red, P2 is blue.
    public var rifleColorHex: String
    /// Raw value of the player's `BulletTrailColor`. Stamped from
    /// SharedDefaults at match-creation time for the local player; for
    /// the opponent (in pass-and-play, online, or iMessage) the host app
    /// forces this to a value that contrasts with the local player so
    /// you can immediately tell whose hole / tracer is whose on the
    /// target. Stored as a raw String so RidgeshotCore stays free of any
    /// UI-layer dependency on the `BulletTrailColor` enum.
    public var trailColorRaw: String

    public init(
        id: String,
        displayName: String,
        avatarSymbol: String = "person.crop.circle.fill",
        rifleColorHex: String = "C03030",
        trailColorRaw: String = "amber"
    ) {
        self.id = id
        self.displayName = displayName
        self.avatarSymbol = avatarSymbol
        self.rifleColorHex = rifleColorHex
        self.trailColorRaw = trailColorRaw
    }

    // Custom decoder so Match payloads from builds before `trailColorRaw`
    // existed still decode (Game Center / iMessage have in-flight matches
    // from earlier builds that don't carry this field — rejecting them
    // would hard-block players from resuming). Missing field falls back
    // to "amber" for P1 and "green" for P2 via the call site's distinct-
    // colour pass — at decode time we just default to "amber" and let
    // the host app re-stamp as needed.
    private enum CodingKeys: String, CodingKey {
        case id, displayName, avatarSymbol, rifleColorHex, trailColorRaw
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Untrusted payloads: bound every string so a hostile bubble can't push
        // megabytes through UI layout or MSMessage captions.
        let rawId = try c.decode(String.self, forKey: .id)
        guard rawId.count <= 256 else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Player id too long")
        }
        self.id = rawId
        self.displayName = String(try c.decode(String.self, forKey: .displayName).prefix(64))
        self.avatarSymbol = String(try c.decode(String.self, forKey: .avatarSymbol).prefix(64))
        self.rifleColorHex = String(try c.decode(String.self, forKey: .rifleColorHex).prefix(16))
        self.trailColorRaw = String(((try? c.decodeIfPresent(String.self, forKey: .trailColorRaw)) ?? "amber").prefix(32))
    }

    public static let localGuest = Player(
        id: "local.guest",
        displayName: String(localized: "You", bundle: .module),
        avatarSymbol: "person.crop.circle.fill",
        rifleColorHex: "C03030",  // red
        trailColorRaw: "amber"
    )

    public static let localChallenger = Player(
        id: "local.challenger",
        displayName: String(localized: "Challenger", bundle: .module),
        avatarSymbol: "person.crop.circle.fill.badge.checkmark",
        rifleColorHex: "2E63C8",  // blue
        trailColorRaw: "green"
    )

    /// Sentinel for the unused second slot of a SOLO match. Solo rounds
    /// reuse the full Match/MatchEngine machinery with one local shooter:
    /// `MatchEngine` never advances the turn to this slot and the UI
    /// renders single-player HUD/results when `match.isSolo`. Never sent
    /// over Game Center or iMessage — solo matches are device-local.
    public static let soloGhost = Player(
        id: "local.solo",
        displayName: String(localized: "Solo", bundle: .module),
        avatarSymbol: "person.fill",
        rifleColorHex: "2E63C8",
        trailColorRaw: "green"
    )
}
