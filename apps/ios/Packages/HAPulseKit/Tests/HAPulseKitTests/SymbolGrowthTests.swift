import Testing
@testable import HAPulseKit

/// Symbols with large text: nothing changes at the standard size, then they grow with the text up to a limit.
struct SymbolGrowthTests {
    @Test func theStandardSizeAndSmallerTextLeaveEverythingAsDrawn() {
        for unit in [0.82, 0.94, 1.0] {
            for size in [8.0, 13, 16, 18, 22, 32, 36, 40, 44, 56, 72, 104] {
                #expect(SymbolGrowth.icon(size, unit: unit) == size)
                #expect(SymbolGrowth.frame(size, unit: unit) == size)
            }
        }
    }

    @Test func aSymbolGrowsWithTheTextUpToItsLimit() {
        #expect(abs(SymbolGrowth.icon(18, unit: 1.35) - 24.3) < 0.001)
        #expect(SymbolGrowth.icon(16, unit: 3.1) == 32)
        #expect(SymbolGrowth.icon(22, unit: 3.1) == 36)
        // drawn larger than the limit: as it is
        #expect(SymbolGrowth.icon(44, unit: 3.1) == 44)
    }

    @Test func aCircleGrowsLessAndNeverOverItsLimit() {
        #expect(abs(SymbolGrowth.frame(36, unit: 1.35) - 48.6) < 0.001)
        #expect(abs(SymbolGrowth.frame(36, unit: 3.1) - 57.6) < 0.001)
        #expect(SymbolGrowth.frame(44, unit: 3.1) == 64)
        #expect(SymbolGrowth.frame(56, unit: 3.1) == 64)
        #expect(SymbolGrowth.frame(72, unit: 3.1) == 72)
    }

    @Test func theTouchAreaAroundACircleIsNeverSmallerThanTheCircle() {
        for unit in stride(from: 1.0, through: 3.2, by: 0.1) {
            for circle in [30.0, 32, 36, 40] {
                #expect(SymbolGrowth.frame(44, unit: unit) >= SymbolGrowth.frame(circle, unit: unit))
            }
        }
    }
}
