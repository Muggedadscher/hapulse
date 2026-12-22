import Testing
@testable import HAPulseKit

@Suite struct NavigationTests {
    @Test func defaultOrderHasFourTabsAndMore() {
        let n = Navigation.layout(navOrder: [], hiddenNav: [])
        #expect(n.visible == Navigation.ids)
        #expect(n.tabs == ["overview", "rooms", "nvr", "pool"])
        #expect(n.more.first == "devices" && n.more.last == "settings")
    }

    @Test func storedOrderFirstThenTheRest() {
        let n = Navigation.layout(navOrder: ["energy", "overview", "gone"], hiddenNav: ["pool"])
        #expect(n.visible.prefix(3) == ["energy", "overview", "rooms"])
        #expect(!n.visible.contains("pool") && !n.visible.contains("gone"))
        #expect(n.tabs == ["energy", "overview", "rooms", "nvr"])
    }

    @Test func fivePagesNeedNoMore() {
        let hidden = ["nvr", "pool", "devices", "automations", "music", "scenes", "assistant", "system"]
        let n = Navigation.layout(navOrder: [], hiddenNav: hidden)
        #expect(n.tabs == ["overview", "rooms", "energy", "security", "settings"])
        #expect(!n.showMore)
        let six = Navigation.layout(navOrder: [], hiddenNav: Array(hidden.dropLast()))
        #expect(six.tabs.count == 4 && six.more == ["system", "settings"])
    }
}
