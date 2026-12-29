@testable import HAPulseKit

/// The energy page's edit rules under the names `EnergyLayoutTests` was written with, from before the rules served
/// every page (`PageLayout`): the tests stayed as they were, so they show that nothing changed for the energy page.
enum EnergyLayout {
    static func editSections(_ d: EnergyDashboard, now: Bool, battery: Bool, order: [String]?) -> [String] {
        EnergyPage.sections(d, now: now, battery: battery, order: order, hidden: [], mobileHidden: [], compact: false)
    }

    static func moved(_ id: String, by dir: Int, shown: [String], stored: [String]?) -> [String]? {
        PageLayout.energy.moved(id, by: dir, shown: shown, stored: stored)
    }

    static func dragged(_ id: String, before: String?, shown: [String], stored: [String]?) -> [String]? {
        PageLayout.energy.dragged(id, before: before, shown: shown, stored: stored)
    }

    static func toggled(_ field: String, _ id: String, in c: JSONObject) -> JSONObject { PageLayout.energy.toggled(field, id, in: c) }
}
