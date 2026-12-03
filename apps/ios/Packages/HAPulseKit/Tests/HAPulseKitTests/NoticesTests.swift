import Testing
@testable import HAPulseKit

@Suite struct NoticesTests {
    @Test func atMostThreeAndNoDuplicate() {
        var list: [Notice] = []
        for i in 1...4 {
            list = Notices.push(list, Notice(id: i, key: "toast.serviceFailed", vars: ["service": "s\(i)"]))!
        }
        #expect(list.map(\.id) == [2, 3, 4])
        #expect(Notices.push(list, Notice(id: 9, key: "toast.serviceFailed", vars: ["service": "s3"])) == nil)
        #expect(Notices.push(list, Notice(id: 9, key: "toast.notConnected")) != nil)
    }

    @Test func failureNotice() {
        let refused = Notices.failure("lock", "unlock", HAError("invalid_code", "Wrong code"))
        #expect(refused.key == "toast.serviceFailed")
        #expect(refused.vars == ["domain": "lock", "service": "unlock", "message": "Wrong code"])
        #expect(Notices.failure("light", "toggle", HAError.notConnected).key == "toast.notConnected")
        struct Other: Error {}
        #expect(Notices.failure("light", "toggle", Other()).vars["message"] == "unknown error")
    }

    @Test func bannerOnlyAfterALoss() {
        var lost = false
        var seen: [Bool] = []
        let run: [HAConnectionStatus] = [.connecting, .connected(haVersion: "1"), .disconnected(reason: "x"), .connecting,
                                         .disconnected(reason: "x"), .connecting, .connected(haVersion: "1"), .idle, .connecting]
        for s in run {
            lost = ConnectionBanner.next(lost: lost, s)
            seen.append(lost)
        }
        #expect(seen == [false, false, true, true, true, true, false, false, false])
    }
}
