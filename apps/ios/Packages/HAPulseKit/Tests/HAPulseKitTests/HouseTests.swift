import Foundation
import Testing
@testable import HAPulseKit
import HAPulsePush

/// The cards on the Lock Screen: what the service sends, what stands on them, how the curve runs.
@Suite struct HouseTests {
    private let de = Localizer(locale: .de)

    /// Exactly what `apps/push/src/livepost.ts` writes; iOS decodes it with the same default decoder.
    @Test func readsTheService() throws {
        let card = try JSONDecoder().decode(HouseActivity.self, from: Data(#"""
        {"id":"oven-1a2b-mh0","kind":"oven","entity":"sensor.backofen_betriebszustand","name":"Backofen","since":1798300800,"locale":"de-DE"}
        """#.utf8))
        #expect(card.kind == .oven && card.start == Date(timeIntervalSince1970: 1_798_300_800) && HouseWords.localizer(card).locale == .de)
        let state = try JSONDecoder().decode(HouseActivity.ContentState.self, from: Data(#"{"phase":"heating","temp":144,"curve":[20,80,144],"program":"hot_air"}"#.utf8))
        #expect(state == .init(phase: .heating, temp: 144, curve: [20, 80, 144], program: "hot_air"))
        let door = try JSONDecoder().decode(HouseActivity.ContentState.self, from: Data(#"{"phase":"open","canClose":true,"nobody":true}"#.utf8))
        #expect(door == HouseDemo.open)
        let shut = try JSONDecoder().decode(HouseActivity.ContentState.self, from: Data(#"{"phase":"closed"}"#.utf8))
        #expect(shut == .init(phase: .closed))
    }

    @Test func theWords() {
        #expect(HouseWords.title(.heating, de) == "Heizt vor" && HouseWords.title(.closed, de) == "Geschlossen")
        #expect(HouseWords.program(.init(phase: .ready, program: "top_bottom_heating"), de) == "Ober-/Unterhitze")
        #expect(HouseWords.program(.init(phase: .ready, program: "something_new"), de) == nil)
        #expect(HouseWords.temperature(.init(phase: .heating, temp: 144.4), de) == "144°" && HouseWords.temperature(.init(phase: .heating), de) == nil)
        for locale in AppLocale.allCases {
            let l = Localizer(locale: locale)
            for p in [HouseActivity.Phase.heating, .ready, .on, .open, .closing, .closed] { #expect(!HouseWords.title(p, l).hasPrefix("live."), "\(locale) \(p)") }
            #expect(l.t("live.oven.time", ["time": "6:26"]).contains("6:26"))
        }
    }

    @Test func aDoorThatDoesNotMove() {
        let asked = HouseWords.closing(HouseDemo.open)
        #expect(asked.phase == .closing && asked.canClose == false && asked.nobody == true)
        #expect(HouseWords.shown(asked, old: false) == asked)
        #expect(HouseWords.shown(asked, old: true) == HouseDemo.open)
        #expect(HouseWords.shown(.init(phase: .heating, temp: 90), old: true) == .init(phase: .heating, temp: 90))
    }

    @Test func theCurve() {
        #expect(HouseCurve.points([], filled: 1).isEmpty)
        #expect(HouseCurve.points([20], filled: 0.08).map(\.x) == [0.08])
        let p = HouseCurve.points([20, 100, 195], filled: 0.5)
        #expect(p.map(\.x) == [0, 0.25, 0.5] && p.last?.y == 1 && p[0].y > 0)
        // an oven that has only just begun does not look finished
        #expect(HouseCurve.points([20, 30], filled: 1).last!.y < 0.1)
        // it always moves on and never arrives before the oven is hot
        let widths = [0, 60, 386, 900, 1500].map { HouseCurve.filled(.heating, elapsed: $0) }
        #expect(widths == widths.sorted() && widths.last! < 0.9 && abs(widths[2] - 0.62) < 0.01)
        #expect(HouseCurve.filled(.ready, elapsed: 60) == 1)
    }

    @Test func theDemo() throws {
        let now = Date(timeIntervalSince1970: 1_798_300_800)
        let oven = HouseDemo.oven(now: now, de)
        #expect(oven.name == "Backofen" && now.timeIntervalSince(oven.start) == 386 && HouseDemo.isDemo(oven))
        #expect(HouseDemo.oven(step: 0).temp == 144 && HouseDemo.oven(step: 0).phase == .heating)
        #expect(HouseDemo.oven(step: HouseDemo.steps).phase == .ready && HouseDemo.oven(step: 99) == HouseDemo.oven(step: HouseDemo.steps))
        #expect(HouseDemo.oven(step: HouseDemo.steps - 1).phase == .heating)
    }

    /// iOS stacks the cards of an app: the open door with its button lies in front of the oven, the closed one behind it.
    @Test func theDoorInFront() {
        let oven: [HouseActivity.Phase] = [.heating, .ready, .on], open: [HouseActivity.Phase] = [.open, .closing]
        #expect(oven.allSatisfy { o in open.allSatisfy { $0.rank > o.rank } && HouseActivity.Phase.closed.rank < o.rank })
    }

    @Test func aTap() throws {
        let card = HouseActivity(id: "1", kind: .garage, entity: "cover.garage & hof", name: "Garage", since: 0, locale: "de")
        #expect(HouseActivity.entity(of: try #require(card.url)) == "cover.garage & hof")
        #expect(HouseActivity.entity(of: URL(string: "hapulse://auth-callback?code=1")!) == nil)
    }
}
