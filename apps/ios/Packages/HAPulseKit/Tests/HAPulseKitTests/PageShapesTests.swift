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

    /// Low columns on a line, with another line behind them: no block over the whole width.
    @Test func lowColumnsStayApart() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        page.fill(40, 180, 200, 1, (200, 200, 200))
        page.fill(40, 200, 200, 1, (200, 200, 200))
        for (i, high) in [2, 4, 9, 20, 34, 40, 30, 12, 5, 3].enumerated() { page.fill(60 + i * 13, 200 - high, 10, high, orange) }
        let shapes = page.shapes()
        for i in 0..<9 {
            #expect(grey(shapes, 65 + i * 13, 199) == 255)
            #expect(grey(shapes, 71 + i * 13, 190) == 0)
        }
        #expect(grey(shapes, 65, 190) == 0)
        #expect(grey(shapes, 200, 180) == 128)
    }

    /// Columns in two colours, the gaps between which a broken line crosses.
    @Test func stackedColumnsStayApart() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        for i in 0..<10 {
            page.fill(60 + i * 13, 180, 10, 20, orange)
            page.fill(60 + i * 13, 150 + i % 3 * 5, 10, 28 - i % 3 * 5, (50, 200, 90))
        }
        for i in 0..<30 { page.fill(60 + i * 5, 170, 3, 1, (30, 30, 30)) }
        let shapes = page.shapes()
        for i in 0..<9 {
            #expect(grey(shapes, 65 + i * 13, 190) == 255)
            #expect(grey(shapes, 71 + i * 13, 190) == 0)
            #expect(grey(shapes, 71 + i * 13, 165) == 0)
        }
    }

    /// Not as low as the shadow of its knob, and with the knob where it is.
    @Test func aSwitchKeepsItsForm() {
        var page = Picture(390, 200)
        page.fill(16, 20, 358, 120, white)
        func pill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: (UInt8, UInt8, UInt8)) {
            let r = Double(h) / 2
            for py in 0..<h { for px in 0..<w {
                let dx = max(r - Double(px) - 0.5, Double(px) + 0.5 - Double(w) + r, 0), dy = Double(py) + 0.5 - r
                if dx * dx + dy * dy <= r * r { page.fill(x + px, y + py, 1, 1, color) }
            } }
        }
        pill(222, 65, 27, 27, (225, 225, 225))
        pill(200, 60, 51, 28, (50, 200, 90))
        pill(222, 62, 27, 24, white)
        let shapes = page.shapes()
        #expect(grey(shapes, 210, 74) == 255)
        #expect(grey(shapes, 235, 74) == 0)
        #expect(grey(shapes, 235, 90) == 0)
        #expect(grey(shapes, 250, 74) == 255)
        // round, no box
        #expect(grey(shapes, 201, 61) == 0)
    }

    /// The area under a curve, with lines behind it that reach further than it does.
    @Test func anAreaKeepsItsCurve() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        for y in [100, 140, 179] { page.fill(40, y, 300, 1, (210, 210, 210)) }
        for x in 0..<250 {
            let top = 160 - abs(x - 120) / 4
            page.fill(40 + x, top, 1, 180 - top, (215, 245, 225))
        }
        let shapes = page.shapes()
        #expect(grey(shapes, 160, 175) == 255)
        #expect(grey(shapes, 42, 165) == 255)
        #expect(grey(shapes, 160, 145) == 0)
        #expect(grey(shapes, 320, 170) == 0)
        #expect(grey(shapes, 320, 140) == 128)
    }

    /// Buttons one cannot press at the moment: on a card, and on the page's ground.
    @Test func aPaleButtonIsGreyAndAShadowIsNot() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 100, white)
        page.fill(200, 50, 120, 36, (250, 250, 250))
        page.text(220, 62, 8)
        func clear(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ alpha: UInt8) {
            for py in (y * 2)..<((y + h) * 2) { for px in (x * 2)..<((x + w) * 2) {
                let i = (py * page.width + px) * 4
                (page.pixels[i], page.pixels[i + 1], page.pixels[i + 2], page.pixels[i + 3]) = (alpha / 2, alpha / 2, alpha / 2, alpha)
            } }
        }
        clear(16, 140, 170, 40, 14)
        page.text(40, 154, 10)
        // below the card
        for i in 0..<20 { clear(16, 120 + i, 358, 1, UInt8(24 - i)) }
        let shapes = page.shapes()
        #expect((202..<318).allSatisfy { grey(shapes, $0, 68) == 255 })
        #expect((20..<182).allSatisfy { grey(shapes, $0, 160) == 255 })
        #expect(grey(shapes, 300, 130) == 0)
        #expect(grey(shapes, 300, 160) == 0)
    }

    /// Strokes as thick as columns are, and a letter that is a ring.
    @Test func aLargeWordIsNotReadable() {
        var page = Picture(390, 300)
        page.fill(16, 20, 358, 240, white)
        let black: (UInt8, UInt8, UInt8) = (20, 20, 20)
        page.fill(40, 60, 6, 30, black)
        page.fill(52, 60, 6, 30, black)
        page.fill(46, 72, 6, 5, black)
        page.fill(62, 60, 6, 30, black) // I
        page.fill(72, 60, 24, 30, black) // O
        page.fill(76, 64, 16, 22, white)
        page.fill(100, 60, 6, 30, black)
        #expect((45..<104).allSatisfy { grey(page.shapes(), $0, 82) == 255 })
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
