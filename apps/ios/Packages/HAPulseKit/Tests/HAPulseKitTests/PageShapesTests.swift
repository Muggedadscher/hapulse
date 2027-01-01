import Testing
@testable import HAPulseKit

/// A page's picture drawn by hand, two pixels a point: the ground is clear, cards are white.
private struct Picture {
    let width: Int, height: Int
    var pixels: [UInt8]

    init(_ width: Int, _ height: Int) {
        (self.width, self.height) = (width * 2, height * 2)
        pixels = [UInt8](repeating: 0, count: width * height * 16)
    }

    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: (UInt8, UInt8, UInt8)) {
        for py in (y * 2)..<((y + h) * 2) {
            for px in (x * 2)..<((x + w) * 2) {
                let i = (py * width + px) * 4
                (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (color.0, color.1, color.2, 255)
            }
        }
    }

    /// A line of letters: thin strokes with gaps between them.
    mutating func text(_ x: Int, _ y: Int, _ letters: Int) {
        for i in 0..<letters {
            fill(x + i * 7, y, 1, 12, (20, 20, 20))
            fill(x + i * 7, y + (i % 2) * 11, 4, 1, (20, 20, 20))
        }
    }

    func shapes(own: Bool = false) -> PageShapes { PageShapes(pixels: pixels, width: width, height: height, scale: 2, card: (255, 255, 255), own: own) }
}

private let white: (UInt8, UInt8, UInt8) = (255, 255, 255), orange: (UInt8, UInt8, UInt8) = (255, 150, 0)

@Suite struct PageShapesTests {
    private func grey(_ shapes: PageShapes, _ x: Int, _ y: Int) -> UInt8 { shapes.ink[y * 2 * shapes.width + x * 2] }
    private func card(_ shapes: PageShapes, _ x: Int, _ y: Int) -> UInt8 { shapes.surface[y * 2 * shapes.width + x * 2] }

    @Test func aCardKeepsItsPlaceAndItsTextBecomesABar() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 100, white)
        page.text(40, 50, 12)
        let shapes = page.shapes()
        #expect(card(shapes, 17, 21) == 255)
        #expect(card(shapes, 10, 60) == 0)
        #expect(card(shapes, 200, 125) == 0)
        // between the letters, so nobody can read them
        #expect(grey(shapes, 45, 56) == 255)
        #expect((45..<115).allSatisfy { grey(shapes, $0, 56) == 255 })
        #expect(grey(shapes, 140, 56) == 0)
        #expect(grey(shapes, 60, 70) == 0)
        // the card's edge is no shape
        #expect(grey(shapes, 16, 60) == 0)
        #expect(shapes.own == nil)
    }

    @Test func aTitleOutsideOfACardIsGreyToo() {
        var page = Picture(390, 100)
        page.text(20, 30, 10)
        let shapes = page.shapes()
        #expect(grey(shapes, 50, 36) == 255)
        #expect(shapes.surface.allSatisfy { $0 == 0 })
    }

    @Test func aButtonLosesItsWords() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        page.fill(40, 60, 300, 44, orange)
        for i in 0..<8 { page.fill(150 + i * 7, 76, 2, 12, white) }
        let shapes = page.shapes()
        #expect((42..<338).allSatisfy { grey(shapes, $0, 82) == 255 })
    }

    /// An active scene: an orange line around the tile, closer to its name than two letters are to each other.
    @Test func aNameBesideALineIsNotReadable() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        page.fill(30, 40, 170, 2, orange)
        page.fill(30, 102, 170, 2, orange)
        page.fill(30, 40, 2, 64, orange)
        page.fill(198, 40, 2, 64, orange)
        page.text(36, 60, 22)
        page.text(36, 80, 8)
        let shapes = page.shapes()
        #expect(grey(shapes, 31, 50) == 255)
        #expect((42..<180).allSatisfy { grey(shapes, $0, 66) == 255 })
        #expect((42..<84).allSatisfy { grey(shapes, $0, 86) == 255 })
        // the tile itself stays free
        #expect(grey(shapes, 100, 50) == 0)
        #expect(grey(shapes, 150, 90) == 0)
    }

    /// The ring around an active scene's symbol, higher than a line, with two lines of text right beside it.
    @Test func aNameBesideARingIsNotReadable() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        for y in 0..<56 { for x in 0..<56 {
            let d = Double((x - 28) * (x - 28) + (y - 28) * (y - 28)).squareRoot()
            if d < 28, d > 25 || d < 22 { page.fill(30 + x, 40 + y, 1, 1, orange) }
        } }
        page.text(90, 50, 12)
        page.text(90, 72, 8)
        let shapes = page.shapes()
        #expect((95..<165).allSatisfy { grey(shapes, $0, 56) == 255 })
        #expect((95..<140).allSatisfy { grey(shapes, $0, 78) == 255 })
        #expect(grey(shapes, 120, 67) == 0)
        #expect(grey(shapes, 58, 68) == 255)
        // between the circle and its ring
        #expect(grey(shapes, 34, 68) == 0)
    }

    /// Bold letters that touch each other for a whole word.
    @Test func aWordInOnePieceIsNotReadable() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        page.text(40, 50, 14)
        page.fill(40, 61, 98, 1, (20, 20, 20))
        #expect((45..<130).allSatisfy { grey(page.shapes(), $0, 56) == 255 })
    }

    /// Large figures, each higher than a line of text.
    @Test func aLargeFigureIsNotReadable() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        for i in 0..<2 {
            page.fill(40 + i * 40, 60, 4, 50, (20, 20, 20))
            page.fill(40 + i * 40, 60, 30, 4, (20, 20, 20))
        }
        let shapes = page.shapes()
        #expect(grey(shapes, 55, 90) == 255)
        #expect(grey(shapes, 95, 90) == 255)
    }

    @Test func aRingStaysOpen() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        for y in 0..<50 { for x in 0..<50 {
            let d = Double((x - 25) * (x - 25) + (y - 25) * (y - 25)).squareRoot()
            if d < 25, d > 20 { page.fill(40 + x, 60 + y, 1, 1, orange) }
        } }
        let shapes = page.shapes()
        #expect(grey(shapes, 42, 85) == 255)
        #expect(grey(shapes, 65, 85) == 0)
    }

    @Test func columnsStayApart() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        for i in 0..<12 { page.fill(40 + i * 12, 100, 9, 100, orange) }
        page.fill(40, 200, 141, 3, orange)
        let shapes = page.shapes()
        #expect(grey(shapes, 44, 150) == 255)
        #expect(grey(shapes, 50, 150) == 0)
    }

    @Test func aHairlineIsPaler() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        page.fill(60, 80, 300, 1, (200, 200, 200))
        #expect(grey(page.shapes(), 200, 80) == 128)
    }

    @Test func whatPlaysIsLeftOut() {
        var page = Picture(390, 600)
        page.fill(16, 20, 358, 400, (90, 90, 110))
        page.fill(16, 440, 358, 100, white)
        let shapes = page.shapes(own: true)
        #expect(shapes.own == PageShapes.Frame(x: 16, y: 20, width: 358, height: 400))
        #expect(grey(shapes, 200, 200) == 0)
        #expect(card(shapes, 200, 500) == 255)
        // on other pages it is a picture
        #expect(grey(page.shapes(), 200, 200) == 255)
    }

    @Test func nothingIsThereInAnEmptyOrWrongPicture() {
        #expect(PageShapes(pixels: [], width: 10, height: 10, scale: 2, card: white).ink.allSatisfy { $0 == 0 })
        #expect(PageShapes(pixels: [], width: 0, height: 0, scale: 2, card: white).surface.isEmpty)
    }
}
