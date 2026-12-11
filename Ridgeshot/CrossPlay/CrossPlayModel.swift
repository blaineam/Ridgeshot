import Foundation
import Combine
import Network
import TetherKit
import RidgeshotCore

/// Drives an "Invite by link" match: owns the TetherKit `Lobby`, turns relay messages
/// into Ridgeshot `Match` updates, and verifies every opponent shot by re-simulating
/// its recorded input script with the same deterministic `ShotSim` the web client runs.
/// Game Center and iMessage matches are separate and untouched.
@MainActor
final class CrossPlayModel: ObservableObject {
    enum Phase: Equatable { case lobby, playing }

    let lobby: Lobby
    @Published private(set) var phase: Phase = .lobby
    @Published private(set) var isOnline = true
    /// A user-facing problem (opponent left, shot rejected, …). Cleared when a match (re)starts.
    @Published private(set) var notice: Notice?
    @Published private(set) var opponentPresent = true

    enum Notice: Equatable {
        case opponentLeft, shotRejected, wrongGame, needsAgeVerification, connectionLost
    }

    /// Host picks these on the main menu before opening the lobby.
    var format: MatchFormat
    var targetMode: TargetMode

    /// The local player's seat: the host is always slot one, a guest slot two.
    private(set) var mySlot: PlayerSlot = .one
    private(set) var match: Match?
    private var guestName: String?
    private var channel: GameChannel<ShooterMsg>?
    private var listener: Task<Void, Never>?
    private let monitor = NWPathMonitor()
    private var unsentShot: (script: [ShotSegment], shot: String)?
    private let localTemplate: Player
    private let isAdultVerified: () -> Bool

    /// Callbacks into `GameSession` (set by the session).
    var onMatchStarted: ((Match) -> Void)?
    var onMatchUpdated: ((Match) -> Void)?

    nonisolated static let defaultRelay = URL(string: "https://tether-relay.wemiller.workers.dev")!

    nonisolated static func relayURL(bundle: Bundle = .main) -> URL {
        (bundle.object(forInfoDictionaryKey: "TetherRelayURL") as? String).flatMap(URL.init(string:)) ?? defaultRelay
    }

    init(displayName: String, localPlayer: Player, format: MatchFormat, targetMode: TargetMode,
         isAdultVerified: @escaping () -> Bool, baseURL: URL = CrossPlayModel.relayURL(), lobby: Lobby? = nil) {
        let name = Self.cleanName(displayName)
        self.lobby = lobby ?? Lobby(baseURL: baseURL, displayName: name, invitePath: "/shooter/")
        self.localTemplate = localPlayer
        self.format = format
        self.targetMode = targetMode
        self.isAdultVerified = isAdultVerified
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.isOnline = ok }
        }
        monitor.start(queue: DispatchQueue(label: "crossplay.path"))
    }

    deinit { monitor.cancel(); listener?.cancel() }

    /// Web guests truncate names to 16 characters; match that, and never go empty.
    static func cleanName(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? String(localized: "Player") : String(t.prefix(16))
    }

    /// The id of the local seat in the current match (what `Match.isLocalTurn` needs).
    var localPlayerId: String? { match.map { $0.player(at: mySlot).id } }

    // MARK: lifecycle

    func begin() {
        guard listener == nil else { return }
        let ch = lobby.channel(ShooterMsg.self)
        channel = ch
        listener = Task { @MainActor [weak self] in
            for await m in ch.incoming { self?.handle(from: m.from, m.message) }
        }
    }

    func leave() async {
        listener?.cancel(); listener = nil
        channel = nil
        await lobby.leave()
        phase = .lobby; match = nil; unsentShot = nil
    }

    // MARK: lobby events (wired from the view)

    func myIdChanged() {
        // A guest introduces itself as soon as it has a seat in the room.
        if lobby.myId != nil, !lobby.isHost { send(.hello(name: lobby.displayName)) }
    }

    func rosterChanged() {
        let present = lobby.peers.count >= 2
        if phase == .playing {
            if !present { notice = .opponentLeft }
            else if notice == .opponentLeft { notice = nil }
        }
        opponentPresent = present
        if present, !lobby.isHost, lobby.myId != nil { send(.hello(name: lobby.displayName)) }
    }

    func connectionChanged() {
        guard phase == .playing else { return }
        if lobby.state == .connected {
            if notice == .connectionLost { notice = nil }
            flushUnsent()
        } else if lobby.state != .idle {
            notice = notice ?? .connectionLost
        }
    }

    // MARK: host actions

    /// Host taps Start (or Play again): seed a fresh match and tell everyone.
    /// The range pack for each game this host creates (nil = free random range).
    var rangeProvider: () -> String? = { nil }

    func hostStart() {
        guard lobby.isHost, lobby.isConnected else { return }
        var p1 = Player(id: "tether.one", displayName: lobby.displayName,
                        rifleColorHex: localTemplate.rifleColorHex, trailColorRaw: localTemplate.trailColorRaw)
        var p2 = Player(id: "tether.two", displayName: guestName ?? lobby.guests.first?.name ?? String(localized: "Friend"))
        BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
        let m = Match(format: format, player1: p1, player2: p2, targetMode: targetMode, rangePack: rangeProvider())
        mySlot = .one
        beginMatch(m)
        sendMatch(m)
    }

    private func beginMatch(_ m: Match) {
        match = m
        phase = .playing
        notice = nil
        unsentShot = nil
        onMatchStarted?(m)
    }

    private func sendMatch(_ m: Match) {
        guard let text = Self.jsonText(m) else { return }
        send(.start(game: "ridgeshot", match: text))
    }

    // MARK: shots

    /// The local player's shot landed: ship it (with its recorded script) to the opponent.
    func sendShot(_ shot: Shot, script: [ShotSegment], resulting updated: Match) {
        match = updated
        guard let text = Self.jsonText(shot) else { return }
        unsentShot = (script, text)
        flushUnsent()
    }

    private func flushUnsent() {
        guard let u = unsentShot, lobby.isConnected else { return }
        unsentShot = nil
        send(.shot(script: u.script, shot: u.shot))
    }

    func hostRematch() {
        guard lobby.isHost else { return }
        send(.rematch)
        hostStart()
    }

    // MARK: incoming

    func handle(from: Int, _ msg: ShooterMsg) {
        switch msg {
        case .hello(let name):
            guard lobby.isHost else { return }
            guestName = Self.cleanName(name)
            // A (re)joining guest mid-match gets the authoritative state back.
            if phase == .playing, let m = match { sendMatch(m) }
        case .start(let game, let text):
            guard !lobby.isHost else { return }
            guard game == "ridgeshot" else { notice = .wrongGame; return }
            guard let m = Self.decode(Match.self, text) else { return }
            guard ContentGate.isMatchPlayable(m, isAdultVerified: isAdultVerified()) else {
                notice = .needsAgeVerification; return
            }
            mySlot = .two
            if phase == .playing, match?.id == m.id {
                match = m
                notice = nil
                onMatchUpdated?(m)
            } else {
                beginMatch(m)
            }
        case .shot(let script, let text):
            acceptRemote(script: script, shotText: text)
        case .rematch, .unknown:
            break
        }
    }

    private func acceptRemote(script: [ShotSegment], shotText: String) {
        guard var m = match, m.outcome == .inProgress, m.currentShooter == mySlot.opponent,
              let claimed = Self.decode(Shot.self, shotText),
              let station = MatchEngine.currentStation(for: m) else { return }
        // Re-simulate: the claimed shot must equal what the script produces, bit for bit.
        let seed = ShotNet.shotSeed(for: m)
        guard !script.isEmpty,
              let mine = ShotNet.replay(station: station, endIndex: m.endIndex, shotIndex: m.shotIndex,
                                        seed: seed, script: script),
              mine == claimed else { notice = .shotRejected; return }
        m = MatchEngine.recordShot(mine, in: m)
        match = m
        onMatchUpdated?(m)
    }

    // MARK: plumbing

    private func send(_ m: ShooterMsg) {
        guard let ch = channel else { return }
        Task { try? await ch.send(m) }
    }

    static func jsonText<T: Encodable>(_ v: T) -> String? {
        (try? JSONEncoder().encode(v)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ text: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(text.utf8))
    }
}
