import Foundation

public struct Player: Codable, Sendable, Equatable, Identifiable {
    public let id: String          // GameCenter playerID or local UUID string
    public var displayName: String
    public var avatarSymbol: String  // SF Symbol name used for avatar tile
    /// Hex string (without `#`) for the player's preferred bow colour — riser/limbs
    /// render in this colour when they're shooting. Default for P1 is red, P2 is blue.
    public var rifleColorHex: String

    public init(
        id: String,
        displayName: String,
        avatarSymbol: String = "person.crop.circle.fill",
        rifleColorHex: String = "C03030"
    ) {
        self.id = id
        self.displayName = displayName
        self.avatarSymbol = avatarSymbol
        self.rifleColorHex = rifleColorHex
    }

    public static let localGuest = Player(
        id: "local.guest",
        displayName: "You",
        avatarSymbol: "person.crop.circle.fill",
        rifleColorHex: "C03030"  // red
    )

    public static let localChallenger = Player(
        id: "local.challenger",
        displayName: "Challenger",
        avatarSymbol: "person.crop.circle.fill.badge.checkmark",
        rifleColorHex: "2E63C8"  // blue
    )
}
