import Foundation
import Testing
@testable import HAPulseKit

/// Scene tiles: icon by keywords, Glas tone by icon or position (core `sceneLook.ts`).
@Suite struct SceneLookTests {
    private struct Case: Decodable {
        let name: String
        let icon: String
        let tones: [String]
    }

    @Test func likeTheWeb() throws {
        let url = try #require(Bundle.module.url(forResource: "sceneLook", withExtension: "json", subdirectory: "Fixtures"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        #expect(cases.count > 300)
        for c in cases {
            #expect(SceneLook.icon(c.name) == c.icon, "\(c.name)")
            #expect((0..<5).map { SceneLook.tone(c.name, index: $0) } == c.tones, "\(c.name)")
        }
    }

    @Test func names() {
        let e = HAEntity(entityId: "scene.living_room_movie", state: "unknown", attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        #expect(SceneLook.name(e) == "living room movie")
        var f = e
        f.attributes["friendly_name"] = .string("Kino_Abend")
        #expect(SceneLook.name(f) == "Kino Abend")
    }
}
