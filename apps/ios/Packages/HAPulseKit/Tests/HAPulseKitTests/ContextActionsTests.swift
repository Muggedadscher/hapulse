#if canImport(AppKit)
import AppKit
#endif
import Foundation
import Testing
@testable import HAPulseKit

/// The menu on a long press, against the web's own code (`contextActions.ts`).
@Suite struct ContextActionsTests {
    struct Cases: Decodable {
        struct Action: Decodable {
            let entityId: String, state: String, favorite: Bool, canFavorite: Bool
            let roomId: String?, currentRoomId: String?
            let out: [String], services: [String?]
        }
        struct Right: Decodable { let managed: Bool, isAdmin: Bool, editingEnabled: Bool, out: Bool }
        let actions: [Action], rights: [Right]
    }

    @Test func actionsOrderAndServices() throws {
        let cases = try Golden.load("context", as: Cases.self).actions
        #expect(cases.count > 700)
        for c in cases {
            let got = ContextAction.list(entityId: c.entityId, state: c.state, favorite: c.favorite, canFavorite: c.canFavorite,
                                         roomId: c.roomId, currentRoomId: c.currentRoomId)
            #expect(got.map(\.rawValue) == c.out, "\(c)")
            #expect(got.map { a in a.service(c.entityId).map { "\($0.domain).\($0.service)" } } == c.services, "\(c)")
        }
    }

    @Test func rights() throws {
        for c in try Golden.load("context", as: Cases.self).rights {
            #expect(ContextAction.canFavorite(managed: c.managed, isAdmin: c.isAdmin, editingEnabled: c.editingEnabled) == c.out, "\(c)")
        }
    }

    @Test func everyActionHasItsWordAndSymbol() throws {
        let l = Localizer(locale: .de)
        for a in ContextAction.allCases {
            #expect(l.t(a.titleKey) != a.titleKey, "\(a)")
            #if canImport(AppKit)
            // a wrong name draws nothing and reports nothing
            #expect(NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil) != nil, "no SF Symbol \(a.symbol)")
            #endif
        }
    }
}
