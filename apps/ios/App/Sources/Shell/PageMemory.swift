import HAPulseKit
import HAPulseUI
import SwiftUI
import UIKit

/// How each page looked the last time, on this device only: its surfaces and grey shapes (`PageShapes`; no text, no
/// picture), and the title of a page whose name comes from the home. The next start draws the waiting page from it
/// (`PagePlaceholder`), so the cards stand where they will come and a room has its name at once. Kept for each width and
/// text size, and deleted with the sign-out. The web does the same (`pageMemory.ts`).
@MainActor
enum PageMemory {
    /// What is drawn of a page.
    struct Look {
        let size: CGSize
        let surface: Image
        let ink: Image
        let own: CGRect?
    }

    private struct Record: Codable {
        let width, height: Int
        let scale: Double
        let own: PageShapes.Frame?
        let surface, ink: Data
    }

    /// Pages in both directions of an iPad, rooms and text sizes; the oldest go first.
    private static let most = 60
    private static let titlesKey = "hp.pages.titles"
    /// The file of the last look that was read, for a page is drawn several times while it waits.
    private static var last: (file: URL, look: Look?)?

    /// The demo home keeps nothing, except in the UI test for it.
    private static func on(_ demo: Bool) -> Bool { !demo || LaunchOptions.keepsPages }

    private static var root: URL { URL.applicationSupportDirectory.appending(path: "hp.pages", directoryHint: .isDirectory) }

    /// The files that are there.
    private static var names: Set<String>?

    private static var written: [URL: ContinuousClock.Instant] = [:]

    /// The page was kept a short while ago: taking its picture costs the main thread a moment, so not at every visit.
    static func isFresh(_ page: String, width: CGFloat, size: DynamicTypeSize) -> Bool {
        written[file(page, width, size)].map { ContinuousClock.now - $0 < .seconds(600) } ?? false
    }

    private static func name(_ page: String) -> String { page.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "page" }

    private static func file(_ page: String, _ width: CGFloat, _ size: DynamicTypeSize) -> URL {
        root.appending(path: "\(name(page))-\(Int(width.rounded()))-\(size)")
    }

    // MARK: Titles

    /// How many rooms the phone's list had.
    static let roomCount = "rooms.count"

    /// A page's name as it was the last time.
    static func title(_ page: String, demo: Bool) -> String? {
        on(demo) ? (UserDefaults.standard.dictionary(forKey: titlesKey)?[page] as? String) : nil
    }

    static func keep(title: String, of page: String, demo: Bool) {
        guard on(demo) else { return }
        var kept = UserDefaults.standard.dictionary(forKey: titlesKey) ?? [:]
        guard kept[page] as? String != title else { return }
        kept[page] = title
        UserDefaults.standard.set(kept, forKey: titlesKey)
    }

    // MARK: Looks

    /// Whether anything is kept of the page with this text size, in whatever width.
    static func knows(_ page: String, size: DynamicTypeSize, demo: Bool) -> Bool {
        guard on(demo) else { return false }
        let all = names ?? Set((try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? [])
        names = all
        let (start, end) = (name(page) + "-", "-\(size)")
        return all.contains { $0.hasPrefix(start) && $0.hasSuffix(end) }
    }

    static func look(_ page: String, width: CGFloat, size: DynamicTypeSize, demo: Bool) -> Look? {
        guard on(demo), width > 0 else { return nil }
        let file = file(page, width, size)
        if let last, last.file == file { return last.look }
        let look = (try? Data(contentsOf: file)).flatMap(read)
        last = (file, look)
        return look
    }

    private static func read(_ data: Data) -> Look? {
        guard let record = try? PropertyListDecoder().decode(Record.self, from: data),
              let surface = mask(record.surface, record), let ink = mask(record.ink, record) else { return nil }
        return Look(size: CGSize(width: Double(record.width) / record.scale, height: Double(record.height) / record.scale),
                    surface: surface, ink: ink, own: record.own.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) })
    }

    /// White, as opaque as the values say.
    private static func mask(_ packed: Data, _ record: Record) -> Image? {
        let count = record.width * record.height
        guard count > 0, let values = try? (packed as NSData).decompressed(using: .lzfse) as Data, values.count == count else { return nil }
        var pixels = Data(count: count * 2)
        pixels.withUnsafeMutableBytes { (to: UnsafeMutableRawBufferPointer) in
            values.withUnsafeBytes { (from: UnsafeRawBufferPointer) in
                // the grey and the alpha are the same; both bytes at once, for the page waits for it
                let to = to.bindMemory(to: UInt16.self), from = from.bindMemory(to: UInt8.self)
                for i in 0..<count { to[i] = UInt16(from[i]) &* 257 }
            }
        }
        guard let source = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: record.width, height: record.height, bitsPerComponent: 8, bitsPerPixel: 16, bytesPerRow: record.width * 2,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return Image(decorative: image, scale: record.scale)
    }

    /// Finds the shapes in a picture of the page and writes them, away from the main thread.
    static func keep(_ picture: CGImage, scale: CGFloat, page: String, width: CGFloat, size: DynamicTypeSize, dark: Bool, own: Bool, demo: Bool) async {
        guard on(demo) else { return }
        let file = file(page, width, size), root = root, most = most, started = forgotten
        nonisolated(unsafe) let picture = picture // it does not change any more
        let data = await Task.detached(priority: .utility) { pack(picture, scale: scale, dark: dark, own: own) }.value
        // signed out meanwhile
        guard let data, started == forgotten else { return }
        let files = FileManager.default
        try? files.createDirectory(at: root, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        (last, names) = (nil, nil)
        written[file] = .now
        let age: Set<URLResourceKey> = [.contentModificationDateKey]
        let all = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(age))) ?? []
        guard all.count > most else { return }
        let dated = all.map { ($0, (try? $0.resourceValues(forKeys: age))?.contentModificationDate ?? .distantPast) }
        for (old, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(most) { try? files.removeItem(at: old) }
    }

    private nonisolated static func pack(_ picture: CGImage, scale: CGFloat, dark: Bool, own: Bool) -> Data? {
        let (width, height) = (picture.width, picture.height)
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let card = GlasColor.card.value(dark: dark)
        let shapes = PageShapes(pixels: pixels, width: width, height: height, scale: Double(scale), card: (UInt8(card.r), UInt8(card.g), UInt8(card.b)), own: own)
        // nothing stood there: no page one could recognise
        guard shapes.surface.contains(255) || shapes.own != nil,
              let surface = try? (Data(shapes.surface) as NSData).compressed(using: .lzfse) as Data,
              let ink = try? (Data(shapes.ink) as NSData).compressed(using: .lzfse) as Data else { return nil }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try? encoder.encode(Record(width: width, height: height, scale: Double(scale), own: shapes.own, surface: surface, ink: ink))
    }

    /// How often everything was deleted, so that a page drawn before is not written after it.
    private static var forgotten = 0

    static func forget() {
        forgotten += 1
        written = [:]
        (last, names) = (nil, nil)
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removeObject(forKey: titlesKey)
    }
}

/// Which page this is, for what is remembered of it.
struct RememberedPage: Equatable {
    let id: String
    /// Everything stands there as it should the next time: not while it loads, is edited or searched.
    let complete: Bool
    /// It has a large surface in a colour of its own (music).
    var own = false

    /// The page's own measures: from the top of what scrolls.
    static let space = "hp.page"
}

extension EnvironmentValues {
    @Entry var rememberedPage: RememberedPage?
}

extension View {
    /// The page below keeps how it looks for the next start (`PageScroll`), and waits in that shape (`PagePlaceholder`).
    func remembersPage(_ id: String, complete: Bool, own: Bool = false) -> some View {
        environment(\.rememberedPage, RememberedPage(id: id, complete: complete, own: own))
    }
}

/// Behind the page's content: takes the picture `PageMemory` keeps the shapes of.
struct PageKeeper: View {
    @Environment(\.rememberedPage) private var page
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    @Environment(AppController.self) private var app

    var body: some View {
        if let page, !app.isDemo || LaunchOptions.keepsPages {
            Probe(page: page, size: size, dark: scheme == .dark, demo: app.isDemo)
        }
    }

    private struct Probe: UIViewRepresentable {
        let page: RememberedPage
        let size: DynamicTypeSize
        let dark: Bool
        let demo: Bool

        func makeUIView(context: Context) -> KeeperView { KeeperView() }

        func updateUIView(_ view: KeeperView, context: Context) {
            view.follow(page, size: size, dark: dark, demo: demo)
        }
    }
}

private final class KeeperView: UIView {
    private var page: RememberedPage?
    private var size = DynamicTypeSize.large
    private var dark = false
    private var demo = false
    private var width: CGFloat = 0
    private var waiting: Task<Void, Never>?

    /// The page's own movement and the values that come a little later are over.
    private static let rest = Duration.seconds(3)
    /// A page that is scrolled or still waits for something is looked at again, so many times.
    private static let tries = 10
    private static let scale: CGFloat = 2

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        // as it was when the app was left: the next start shows that
        NotificationCenter.default.addObserver(self, selector: #selector(leaves), name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    func follow(_ page: RememberedPage, size: DynamicTypeSize, dark: Bool, demo: Bool) {
        let changed = page != self.page || size != self.size
        (self.page, self.size, self.dark, self.demo) = (page, size, dark, demo)
        if changed { start() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        start()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != width else { return }
        width = bounds.width
        start()
    }

    private func start() {
        waiting?.cancel()
        waiting = nil
        guard window != nil, let page, page.complete, bounds.width > 0, !PageMemory.isFresh(page.id, width: bounds.width, size: size) else { return }
        waiting = Task { [weak self] in
            for _ in 0..<Self.tries {
                try? await Task.sleep(for: Self.rest)
                guard !Task.isCancelled, let self else { return }
                if self.take() { return }
            }
        }
    }

    @objc private func leaves() { _ = take() }

    /// Whether the page could be kept.
    private func take() -> Bool {
        guard let page, page.complete, let window, UIApplication.shared.applicationState != .background, let (scroll, content) = place() else { return false }
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        guard !scroll.isDragging, !scroll.isDecelerating, abs(top) < 1, !HPGreyViews.stand(in: content) else { return false }
        // what one sees of the page, also behind the bar at the bottom
        let origin = convert(CGPoint.zero, to: content)
        let seen = scroll.bounds.height - scroll.adjustedContentInset.top
        let area = CGSize(width: bounds.width, height: min(bounds.height, seen > 0 ? seen : window.bounds.height).rounded(.up))
        guard area.width > 0, area.height > 0 else { return false }
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = false
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: area, format: format).image { _ in
            let bounds = content.bounds
            _ = content.drawHierarchy(in: CGRect(x: bounds.minX - origin.x, y: bounds.minY - origin.y, width: bounds.width, height: bounds.height),
                                      afterScreenUpdates: false)
        }
        guard let image = picture.cgImage else { return false }
        let (width, size, dark, demo) = (area.width, size, dark, demo)
        Task {
            await PageMemory.keep(image, scale: Self.scale, page: page.id, width: width, size: size, dark: dark, own: page.own, demo: demo)
            guard LaunchOptions.keepsPages else { return }
            // the picture itself, to look for a wrong shape without a simulator (`PageShapes` runs everywhere)
            let pictures = URL.cachesDirectory.appending(path: "hp.pages.pictures")
            try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            try? UIImage(cgImage: image).pngData()?.write(to: pictures.appending(path: "\(page.id.replacing("/", with: "_"))-\(Int(width)).png"))
            // the UI test waits for it
            isAccessibilityElement = true
            accessibilityIdentifier = "hp.page.kept"
        }
        return true
    }

    /// What scrolls, without the bars, the page's ground and the soft edge iOS draws under the bars.
    private func place() -> (UIScrollView, UIView)? {
        var content: UIView = self, alone = true
        while let above = content.superview {
            // should SwiftUI ever put its views straight into the scroll view, that one is drawn
            if let scroll = above as? UIScrollView { return (scroll, alone ? scroll : content) }
            content = above
            alone = alone && (above.layer.sublayers?.count ?? 0) <= 1
        }
        return nil
    }
}

/// A page in the shape it had the last time; `general` while nothing is known for this width and text size.
struct KeptPage<General: View, Own: View>: View {
    /// How far above its own place the shapes begin (the overview's weather stands closer to the greeting).
    var above: CGFloat = 0
    @ViewBuilder let general: General
    /// What stands on a surface in a colour of its own.
    @ViewBuilder let own: Own
    @Environment(\.rememberedPage) private var page
    @Environment(\.dynamicTypeSize) private var size
    @Environment(AppController.self) private var app
    @Environment(AppModel.self) private var model

    var body: some View {
        if let page, PageMemory.knows(page.id, size: size, demo: app.isDemo) {
            GeometryReader { geometry in
                let at = geometry.frame(in: .named(RememberedPage.space)).origin
                // the same edge on both sides
                if let look = PageMemory.look(page.id, width: geometry.size.width + 2 * at.x, size: size, demo: app.isDemo) {
                    shapes(look, at)
                } else {
                    general.fixedSize(horizontal: false, vertical: true)
                }
            }
            .containerRelativeFrame(.vertical) { height, _ in height * 0.6 } // never so high that it scrolls
        } else {
            general
        }
    }

    private func shapes(_ look: PageMemory.Look, _ at: CGPoint) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.glas(.card)).mask { look.surface }
            HPGrey(Rectangle()).mask { look.ink }
            if let frame = look.own {
                own.frame(width: frame.width, height: frame.height, alignment: .top).clipped().offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: look.size.width, height: look.size.height, alignment: .topLeading)
        // what stands above is there for real (the greeting)
        .mask(alignment: .bottom) { Rectangle().frame(height: max(0, look.size.height - max(0, at.y - above))) }
        .offset(x: -at.x, y: -at.y)
        .waits(model.localizer.t("common.loading"))
        .accessibilityIdentifier("hp.page.waits.kept")
    }
}
