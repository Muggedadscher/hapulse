import SwiftUI

/// The one tile height: two lines of the name and the state fit, so the rows of a grid never jump.
let tileMinHeight: CGFloat = 76

/// A device tile of the overview (web `.g-device`, phone): 76 high, radius 22, name and state, nothing else (the room
/// is the section's heading). Off it stays a clear, tappable tile (`card`, name in `label`; the web greys both, which
/// looked disabled), only its circle is grey; on it lies on `tileOn` with the lift shadow and a coloured circle.
/// Left the 36 circle (hit area 44) that switches; the rest opens the detail. Without `onToggle` (a vacuum, a device
/// Home Assistant does not reach) the whole tile opens the detail. Name 600 15/20, state 13/18 `label2`.
public struct HPDeviceTile: View {
    let icon: String
    let name: String
    let state: String
    let isOn: Bool
    let tone: HPTone
    let toggleLabel: String
    let openLabel: String
    let onToggle: (() -> Void)?
    let onOpen: () -> Void
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - toggleLabel: VoiceOver name of the switch circle (web `home.favorites.toggleAria`)
    ///   - openLabel: VoiceOver name of the open button (web `glas.devices.detailAria`)
    public init(icon: String, name: String, state: String, isOn: Bool, tone: HPTone = .yellow,
                toggleLabel: String, openLabel: String, onToggle: (() -> Void)?, onOpen: @escaping () -> Void) {
        self.icon = icon
        self.name = name
        self.state = state
        self.isOn = isOn
        self.tone = tone
        self.toggleLabel = toggleLabel
        self.openLabel = openLabel
        self.onToggle = onToggle
        self.onOpen = onOpen
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(spacing: 0) {
            if let onToggle {
                Button {
                    if !reduceMotion { pulse.toggle() }
                    onToggle()
                } label: {
                    circle
                }
                .buttonStyle(HPSteadyButtonStyle())
                .hpPointer(.circle)
                .accessibilityLabel(toggleLabel)
                .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
            } else {
                // the open button beside it says everything
                circle.onTapGesture(perform: onOpen).accessibilityHidden(true)
            }

            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    TileName(name)
                    Text(state).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(state)
                }
                .padding(.leading, 6)
                .padding(.trailing, 10)
                .padding(.vertical, 8) // larger text sizes: the tile grows instead of touching its edges
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPSteadyButtonStyle())
            .accessibilityLabel(openLabel)
        }
        .padding(.leading, 6)
        .frame(minHeight: tileMinHeight)
        .background(isOn ? AnyShapeStyle(.glas(.tileOn)) : AnyShapeStyle(.glas(.card)), in: shape)
        .hpShadow(isOn ? .tileLift : nil)
        .hpAnimation(.easeInOut(duration: 0.35), value: isOn)
        .hpPointer(.tile)
        .accessibilityElement(children: .contain)
    }
}

extension HPDeviceTile {
    private var circle: some View {
        ZStack {
            Circle().fill(isOn ? tone.fill : AnyShapeStyle(.glas(.fill)))
            HPIcon(icon, size: 20, strokeWidth: 1.75)
                .hpSymbolFade(icon)
                .foregroundStyle(isOn ? tone.glyph : AnyShapeStyle(.glas(.label2)))
        }
        .frame(width: 36, height: 36)
        .phaseAnimator([1.0, 1.12, 1.0], trigger: pulse) { view, scale in
            view.scaleEffect(scale)
        } animation: { _ in .timingCurve(0.3, 0, 0.2, 1, duration: 0.35) }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .hpAnimation(.easeInOut(duration: 0.3), value: isOn)
    }
}

/// How the icon chip of a room tile is coloured (web `--g-chip` / `--g-chip-glyph`).
public enum HPChipTone: Sendable, Hashable {
    /// `fill` / `label2`.
    case neutral
    /// The tone's full colour with its glyph (light on: yellow / glyphDark).
    case lit(HPTone)
    /// The tone's soft background with its ink (locked: green; open: red; info: warn).
    case soft(HPTone)
    /// `warnSoft` / `warnInk`.
    case warn
}

/// A tile of the room page (web `.room-page .card`): `card`, radius 22, icon chip 36 with a 20 glyph, name 600 15/20,
/// state 13/18 `label2`; as high as the device tile. Tapping it runs `action` (switch or open).
public struct HPRoomTile: View {
    let icon: String
    let name: String
    let state: String
    let chip: HPChipTone
    let dimmed: Bool
    let action: () -> Void
    @Environment(\.hpTileCorner) private var corner

    /// - Parameter dimmed: Home Assistant does not reach the device
    public init(icon: String, name: String, state: String, chip: HPChipTone = .neutral, dimmed: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.dimmed = dimmed
        self.name = name
        self.state = state
        self.chip = chip
        self.action = action
    }

    private var chipColors: (AnyShapeStyle, AnyShapeStyle) {
        switch chip {
        case .neutral: (AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)))
        case .lit(let t): (t.fill, t.glyph)
        case .soft(let t): (t.soft, t.ink)
        case .warn: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        }
    }

    public var body: some View {
        let (bg, fg) = chipColors
        Button(action: action) {
            // the insets of the device tile: circle 10 from the edge, text 10 beside it
            HStack(spacing: 10) {
                HPIcon(icon, size: 20, strokeWidth: 1.75)
                    .hpSymbolFade(icon)
                    .foregroundStyle(fg)
                    .frame(width: 36, height: 36)
                    .background(bg, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    TileName(name)
                    Text(state).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(state)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // symbol and name step back, the words that say why stay readable on the undimmed surface
            .opacity(dimmed ? 0.6 : 1)
            .padding(.leading, 10)
            .padding(.trailing, corner ? 26 : 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: tileMinHeight, alignment: .leading)
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(HPPressButtonStyle(pointer: .tile))
        .hpAnimation(.easeInOut(duration: 0.35), value: chip)
        .accessibilityElement(children: .combine)
    }
}

extension EnvironmentValues {
    /// A button sits on the tile's top right corner (edit mode): its text keeps clear of it.
    @Entry public var hpTileCorner = false
}

/// The grid of tiles: as many columns of at least 160 (iPad 210) as fit (2 on the phone, more on the iPad), gap 10; with the
/// accessibility text sizes one column, so names stay readable instead of being cut off.
public struct HPTileGrid<Content: View>: View {
    let content: Content
    let fixedColumns: Int?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// - Parameter columns: that many equal columns (a section on the iPad as wide as its tiles); nil: as many as fit
    public init(columns: Int? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.fixedColumns = columns
    }

    public var body: some View {
        // on the iPad at least 210 wide, so a name rarely needs to shrink
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : fixedColumns.map { Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, $0)) }
                ?? [GridItem(.adaptive(minimum: sizeClass == .regular ? 210 : 160), spacing: 10)]
        LazyVGrid(columns: columns, spacing: 10) { content }
    }
}
