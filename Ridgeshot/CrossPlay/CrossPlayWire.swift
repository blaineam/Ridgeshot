import Foundation
import TetherKit
import RidgeshotCore

/// Wire format of a Ridgeshot cross-play lobby. Matches `Tether/web/public/shooter/engine.js`
/// (every message is `{k:"shooter", t:<type>, …}`):
///   guest → host  `{t:"hello", name}`
///   host  → all   `{t:"start", game:"ridgeshot", match:<Match JSON text>}`
///   shooter → all `{t:"shot", script:[[n,ax,ay,action,aid],…], shot:<Shot JSON text>}`
///   host  → all   `{t:"rematch"}` (then a fresh `start`)
/// Matches and shots travel as JSON *text* so u64 seeds stay exact.
enum ShooterMsg: GameMessage, Equatable {
    case hello(name: String)
    case start(game: String, match: String)
    case shot(script: [ShotSegment], shot: String)
    case rematch
    case unknown(String)

    /// Largest Match / Shot JSON text accepted from a peer.
    static let maxJSONTextBytes = 256 * 1024

    private enum K: String, CodingKey { case k, t, name, game, match, script, shot }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        guard try c.decode(String.self, forKey: .k) == "shooter" else { self = .unknown("?"); return }
        switch try c.decode(String.self, forKey: .t) {
        case "hello": self = .hello(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "")
        case "start":
            let game = try c.decode(String.self, forKey: .game)
            let match = try c.decode(String.self, forKey: .match)
            guard game.utf8.count <= 64, match.utf8.count <= Self.maxJSONTextBytes else { self = .unknown("oversize"); return }
            self = .start(game: game, match: match)
        case "shot":
            let raw = try c.decodeIfPresent([[Double]].self, forKey: .script) ?? []
            let shot = try c.decode(String.self, forKey: .shot)
            // Peer-controlled: bound the script and shot text before any replay work.
            guard raw.count <= ShotSegment.maxSegments, shot.utf8.count <= Self.maxJSONTextBytes else {
                self = .unknown("oversize"); return
            }
            self = .shot(script: raw.compactMap(ShotSegment.init(wire:)), shot: shot)
        case "rematch": self = .rematch
        case let other: self = .unknown(other)
        }
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode("shooter", forKey: .k)
        switch self {
        case .hello(let name): try c.encode("hello", forKey: .t); try c.encode(name, forKey: .name)
        case .start(let game, let match):
            try c.encode("start", forKey: .t); try c.encode(game, forKey: .game); try c.encode(match, forKey: .match)
        case .shot(let script, let shot):
            try c.encode("shot", forKey: .t); try c.encode(script.map(\.wireArray), forKey: .script); try c.encode(shot, forKey: .shot)
        case .rematch: try c.encode("rematch", forKey: .t)
        case .unknown(let t): try c.encode(t, forKey: .t)
        }
    }
}
