import Foundation

public enum MatchFormat: String, Codable, Sendable, CaseIterable {
    case quickfire   // 3 ends of 3 shots, target 18 points
    case classic     // 6 ends of 5 shots, target 30 points
    case tournament  // 10 ends of 3 shots, target 30 points

    public var endsCount: Int {
        switch self {
        case .quickfire: return 3
        case .classic: return 6
        case .tournament: return 10
        }
    }

    public var shotsPerEnd: Int {
        switch self {
        case .quickfire: return 3
        case .classic: return 5
        case .tournament: return 3
        }
    }

    public var winThreshold: Int {
        switch self {
        case .quickfire: return 18
        case .classic, .tournament: return 30
        }
    }

    public var displayName: String {
        switch self {
        case .quickfire: return String(localized: "Quickfire", bundle: .module)
        case .classic: return String(localized: "Classic", bundle: .module)
        case .tournament: return String(localized: "Tournament", bundle: .module)
        }
    }
}

public enum MatchOutcome: String, Codable, Sendable {
    case inProgress
    case player1Won
    case player2Won
    case tiedAwaitingShootOff
}

public struct Match: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let format: MatchFormat
    public var player1: Player
    public var player2: Player
    public var endIndex: Int        // 0-based, current end being shot
    public var shotIndex: Int      // 0-based, current shot within end
    public var currentShooter: PlayerSlot
    public var shotsByPlayer: [PlayerSlot: [Shot]]
    public var outcome: MatchOutcome
    public var rangeSeed: UInt64    // shared seed → both clients build identical scenes & wind
    /// Which kind of targets the deterministic generator should produce.
    /// Stored on the match itself (not as a local preference) so both clients
    /// in an online match agree on what they're shooting at.
    public var targetMode: TargetMode
    /// Slug of the curated range pack this match is shot on (`PackID` raw
    /// value), or nil for the free random range. Stored on the match so every
    /// client builds the identical stations, and so a joiner plays it without
    /// owning the pack: only the player who CREATES the match needs it.
    public var rangePack: String?
    /// iMessage participant UUID of whoever originated the match (the
    /// sender of the first bubble). Stamped by the iMessage extension
    /// when `.createMatch` fires, then carried in every subsequent
    /// bubble so both ends can resolve which slot the local viewer
    /// occupies — the originator is always player1, anyone else is
    /// player2. Nil for matches that didn't originate in iMessage
    /// (Game Center, pass-and-play, legacy bubbles from builds before
    /// this field existed).
    public var iMessageOriginatorId: String?

    public init(
        id: UUID = UUID(),
        format: MatchFormat,
        player1: Player,
        player2: Player,
        targetMode: TargetMode = .olympic,
        rangeSeed: UInt64 = .random(in: .min ... .max),
        iMessageOriginatorId: String? = nil,
        rangePack: String? = nil
    ) {
        self.id = id
        self.format = format
        self.player1 = player1
        self.player2 = player2
        self.endIndex = 0
        self.shotIndex = 0
        self.currentShooter = .one
        self.shotsByPlayer = [.one: [], .two: []]
        self.outcome = .inProgress
        self.rangeSeed = rangeSeed
        self.targetMode = targetMode
        self.iMessageOriginatorId = iMessageOriginatorId
        self.rangePack = rangePack
    }

    // Custom Codable to keep older JSON payloads (no targetMode) decodable —
    // missing field defaults to .olympic. Game Center may still have in-flight
    // matches from before this field existed; refusing to decode them would
    // hard-block the player from resuming. Also handles the legacy raw value
    // "standard" (an earlier mixed-targets mode that we dropped) — it gets
    // mapped to .olympic since that's the closer experience.
    private enum CodingKeys: String, CodingKey {
        case id, format, player1, player2, endIndex, shotIndex
        case currentShooter, shotsByPlayer, outcome, rangeSeed, targetMode
        case iMessageOriginatorId, rangePack
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.format = try c.decode(MatchFormat.self, forKey: .format)
        self.player1 = try c.decode(Player.self, forKey: .player1)
        self.player2 = try c.decode(Player.self, forKey: .player2)
        self.endIndex = try c.decode(Int.self, forKey: .endIndex)
        self.shotIndex = try c.decode(Int.self, forKey: .shotIndex)
        self.currentShooter = try c.decode(PlayerSlot.self, forKey: .currentShooter)
        self.shotsByPlayer = try c.decode([PlayerSlot: [Shot]].self, forKey: .shotsByPlayer)
        self.outcome = try c.decode(MatchOutcome.self, forKey: .outcome)
        self.rangeSeed = try c.decode(UInt64.self, forKey: .rangeSeed)
        // First try strict TargetMode decode; fall back to a raw-string read
        // so legacy "standard" payloads from earlier match versions still
        // decode (they get coerced to .olympic).
        if let mode = try? c.decodeIfPresent(TargetMode.self, forKey: .targetMode) {
            self.targetMode = mode
        } else if let raw = try? c.decodeIfPresent(String.self, forKey: .targetMode),
                  raw == "standard" {
            self.targetMode = .olympic
        } else {
            self.targetMode = .olympic
        }
        // Optional — only present on iMessage-originated matches from
        // builds that include the originator-stamp field. Missing on
        // every Game Center match and on iMessage bubbles from earlier
        // builds; those fall back to other slot-resolution paths.
        // Optional: absent on every match from a build before range packs.
        self.rangePack = try c.decodeIfPresent(String.self, forKey: .rangePack)
        let originator = try c.decodeIfPresent(String.self, forKey: .iMessageOriginatorId)
        self.iMessageOriginatorId = (originator?.count ?? 0) <= Self.maxIdLength ? originator : nil

        // Hostile-payload bounds. A Match arrives from the network (iMessage
        // bubble, ridgeshot:// link, Game Center matchData, cross-play relay),
        // so every field that later feeds an array index, an Int multiply or a
        // leaderboard submission is range-checked here. An out-of-range value
        // makes the whole payload undecodable instead of trapping later.
        let ctx = DecodingError.Context(codingPath: decoder.codingPath,
                                        debugDescription: "Match field out of range")
        let total = format.endsCount * format.shotsPerEnd
        guard (0...(format.endsCount + Self.maxExtraEnds)).contains(endIndex),
              (0..<format.shotsPerEnd).contains(shotIndex) else {
            throw DecodingError.dataCorrupted(ctx)
        }
        for list in shotsByPlayer.values {
            guard list.count <= total + Self.maxExtraShots else { throw DecodingError.dataCorrupted(ctx) }
            for shot in list where !shot.isWithinBounds { throw DecodingError.dataCorrupted(ctx) }
            // Age gate: the opponent's last shot is replayed by swapping the scene to
            // the SHOT's station, so a payload whose mode is not an animal mode (and
            // so passes ContentGate.isMatchPlayable) must not smuggle in an animal
            // target through a recorded shot.
            if !targetMode.containsAnimalTargets {
                for shot in list where shot.station.target.isAnimal { throw DecodingError.dataCorrupted(ctx) }
            }
        }
        guard shotsByPlayer.count <= PlayerSlot.allCases.count else { throw DecodingError.dataCorrupted(ctx) }
    }

    /// Longest accepted player / originator id.
    static let maxIdLength = 256
    /// Sudden-death ends allowed beyond the format's own ends.
    static let maxExtraEnds = 20
    /// Sudden-death shots allowed beyond the format's own shots, per player.
    static let maxExtraShots = 20

    public func player(at slot: PlayerSlot) -> Player {
        slot == .one ? player1 : player2
    }

    // MARK: - Turn ownership (online + iMessage matches)

    /// Which slot the local player owns in this match, based on their
    /// Game Center / iMessage player id. Returns `nil` if neither
    /// slot's id matches — happens for pass-and-play matches (where
    /// player2 is the `localChallenger` sentinel) and during the brief
    /// window before Game Center auth finishes.
    public func localPlayerSlot(matching localPlayerId: String) -> PlayerSlot? {
        if player1.id == localPlayerId { return .one }
        if player2.id == localPlayerId { return .two }
        return nil
    }

    /// True if it's the local player's turn to shoot. Used by the online
    /// (Game Center) and iMessage match paths to lock the RifleControlOverlay
    /// when the opponent is the active shooter.
    ///
    /// Pass-and-play matches always return true — both players "are" the
    /// device holder so the active shooter is always the local user.
    public func isLocalTurn(localPlayerId: String) -> Bool {
        guard let slot = localPlayerSlot(matching: localPlayerId) else {
            // No slot match → pass-and-play OR unauthenticated. Either
            // way, the device is in local control so let the user shoot.
            return true
        }
        return slot == currentShooter
    }

    public func score(for slot: PlayerSlot) -> Int {
        shotsByPlayer[slot]?.reduce(0) { $0 + $1.score } ?? 0
    }

    public func shotsTaken(by slot: PlayerSlot) -> Int {
        shotsByPlayer[slot]?.count ?? 0
    }

    public var totalShotsPerPlayer: Int {
        format.endsCount * format.shotsPerEnd
    }

    public var isComplete: Bool {
        outcome != .inProgress
    }

    /// True when this is a single-player (solo) round: player2 is the
    /// `Player.soloGhost` sentinel, the turn never alternates, and the
    /// match completes when the lone shooter has taken every shot.
    public var isSolo: Bool {
        player2.id == Player.soloGhost.id
    }

    /// Ranges from a pack change distances and wind, so their scores are not
    /// comparable with the free random range. They never feed the Game Center
    /// boards or the cumulative stats that roll up to them; each range keeps
    /// its own local personal best instead. (Owner rule: nothing paid may
    /// become an edge on a ranked board.)
    public var countsForGlobalBoards: Bool { rangePack == nil }
}

public enum PlayerSlot: String, Codable, Sendable, CaseIterable {
    case one, two

    public var opponent: PlayerSlot { self == .one ? .two : .one }
}
