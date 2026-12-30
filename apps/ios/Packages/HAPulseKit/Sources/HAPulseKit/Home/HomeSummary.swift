import Foundation

/// The entities the overview's chips, notices, cards and device tiles are worked out from, without the hidden ones. What
/// else the page shows (a room's temperature, a scene, the battery) it asks for by id.
///
/// Whoever lets one of them count another kind (`ChipCounts`, `Hints`, `SecurityOverview`, `RecentActivity`, `Waste`,
/// the app's `ShellDevice.list`) adds it here; `HomeSummaryTests` compares their answers with those over all entities.
public struct HomeSummary: Sendable {
    /// In the order of their ids.
    public let sorted: [HAEntity]
    public let byId: [String: HAEntity]

    /// "input_select": the pool's mode, the pool chip shows only while it exists.
    static let domains: Set<String> = RecentActivity.domains.union(["person", "camera", "input_select"])

    static func holds(_ e: HAEntity?) -> Bool {
        guard let e else { return false }
        return domains.contains(e.domain) || Waste.mayBeBin(e)
    }

    /// `idsByDomain`: each list in order.
    init(idsByDomain: [String: [String]], hidden: Set<String>, entity: (String) -> HAEntity?) {
        var sorted: [HAEntity] = []
        // with the dot, as in the ids: "light.a" stands before "light_x.a"
        for domain in idsByDomain.keys.sorted(by: { $0 + "." < $1 + "." }) where domain == "sensor" || Self.domains.contains(domain) {
            for id in idsByDomain[domain] ?? [] where !hidden.contains(id) {
                if let e = entity(id), domain != "sensor" || Waste.mayBeBin(e) { sorted.append(e) }
            }
        }
        self.sorted = sorted
        byId = Dictionary(uniqueKeysWithValues: sorted.map { ($0.entityId, $0) })
    }
}
