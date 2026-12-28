import AppIntents

/// "Schließen" on the garage's card. iOS runs it in the app, which it starts in the background for this; the extension
/// only needs to know the type. Closing is the only thing that can be done from a card, there is no way to open.
struct CloseGarage: LiveActivityIntent {
    static let title: LocalizedStringResource = "Garage"
    /// Not in Shortcuts or Siri: it belongs to a card.
    static let isDiscoverable = false
    /// Somebody who only finds the iPhone does not move the door.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    /// The card's own id (`HouseActivity.id`).
    @Parameter(title: "Card") var card: String

    init() {}
    init(card: String) { self.card = card }

    func perform() async throws -> some IntentResult {
        await LiveButtons.close?(card)
        return .result()
    }
}

/// What the app does with a card's button; nil in the extension.
@MainActor
enum LiveButtons {
    static var close: (@MainActor (String) async -> Void)?
}
