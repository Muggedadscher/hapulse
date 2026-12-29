import SwiftUI

/// How a status chip shows its state (web `.summary-chip`).
public enum HPChipState: Sendable, Hashable {
    /// Neutral: icon `label2`.
    case normal
    /// Something is on: icon (and only the icon) in the tone's ink, e.g. lights yellow.
    case active(HPTone)
    /// Needs attention: icon `warnInk`, text 600 (the colour stays on the icon, like the web's Glas chips).
    case alert
    /// Danger: icon `redInk`, text 600.
    case danger
}

/// A status chip (a room's measures): 44 high capsule on `card`, icon 18, text 15/20.
public struct HPStatusChip: View {
    let icon: String
    let text: String
    let state: HPChipState
    let action: (() -> Void)?
    let dimmed: Bool
    let accessory: AnyView?

    /// `accessory`: a button of its own at the chip's end, 44 high (edit mode's eye); `dimmed`: icon and text step back, it
    /// does not.
    public init(icon: String, text: String, state: HPChipState = .normal, dimmed: Bool = false, accessory: AnyView? = nil,
                action: (() -> Void)? = nil) {
        self.dimmed = dimmed
        self.accessory = accessory
        self.icon = icon
        self.text = text
        self.state = state
        self.action = action
    }

    private var iconStyle: AnyShapeStyle {
        switch state {
        case .normal: AnyShapeStyle(.glas(.label2))
        case .active(let tone): tone.ink
        case .alert: AnyShapeStyle(.glas(.warnInk))
        case .danger: AnyShapeStyle(.glas(.redInk))
        }
    }

    private var emphasised: Bool {
        switch state {
        case .alert, .danger: true
        default: false
        }
    }

    public var body: some View {
        let label = HStack(spacing: 8) {
            HPIcon(icon, size: 18, strokeWidth: 2).hpSymbolFade(icon).foregroundStyle(iconStyle)
            Text(text)
                .hpText(.subhead, weight: emphasised ? .semibold : nil)
                .foregroundStyle(.glas(.label))
                .lineLimit(1)
                .hpCounting(text)
        }
        .padding(.leading, 13)
        .padding(.trailing, accessory == nil ? 16 : 1)
        .hpStateFade(state)
        .opacity(dimmed ? 0.4 : 1)
        .frame(minHeight: 44)

        if let accessory {
            HStack(spacing: 0) {
                label.accessibilityElement(children: .combine)
                accessory
            }
            .background { Capsule().fill(.glas(.card)).opacity(dimmed ? 0.4 : 1) }
            .contentShape(Capsule())
        } else {
            let chip = label.background(.glas(.card), in: Capsule()).contentShape(Capsule())
            if let action {
                Button(action: action) { chip }.buttonStyle(HPPressButtonStyle())
            } else {
                chip.accessibilityElement(children: .combine)
            }
        }
    }
}

/// A chip of the overview's top row, as in Apple's Home app: a 40 circle with the symbol, beside it what it is and below
/// how it stands. Only a state colours the circle. 56 high, on `card`.
public struct HPSummaryChip: View {
    let icon: String
    let title: String
    let value: String
    let state: HPChipState
    let dimmed: Bool
    let accessory: AnyView?
    let action: (() -> Void)?

    /// `accessory`: a button of its own at the chip's end (edit mode's eye); `dimmed`: the chip steps back, it does not.
    public init(icon: String, title: String, value: String, state: HPChipState = .normal, dimmed: Bool = false, accessory: AnyView? = nil,
                action: (() -> Void)? = nil) {
        self.icon = icon
        self.title = title
        self.value = value
        self.state = state
        self.dimmed = dimmed
        self.accessory = accessory
        self.action = action
    }

    private var circle: (ground: AnyShapeStyle, glyph: AnyShapeStyle) {
        switch state {
        case .normal: (AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)))
        case .active(let tone): (tone.fill, tone.glyph)
        case .alert: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        case .danger: (HPTone.red.fill, HPTone.red.glyph)
        }
    }

    private var urgent: Bool {
        switch state {
        case .alert, .danger: true
        default: false
        }
    }

    public var body: some View {
        let look = circle
        let label = HStack(spacing: 10) {
            HPIcon(icon, size: 21, strokeWidth: 2)
                .hpSymbolFade(icon)
                .foregroundStyle(look.glyph)
                .frame(width: 40, height: 40)
                .background(look.ground, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label))
                Text(value).hpText(.footnote, weight: urgent ? .semibold : nil)
                    .foregroundStyle(.glas(urgent ? .label : .label2))
                    .hpCounting(value)
            }
            .lineLimit(1)
        }
        .padding(.leading, 8)
        .padding(.trailing, accessory == nil ? 18 : 2)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .hpStateFade(state)
        .opacity(dimmed ? 0.4 : 1)

        if let accessory {
            HStack(spacing: 0) {
                label.accessibilityElement(children: .combine)
                accessory
            }
            .background { Capsule().fill(.glas(.card)).opacity(dimmed ? 0.4 : 1) }
            .contentShape(Capsule())
        } else {
            let chip = label.background(.glas(.card), in: Capsule()).contentShape(Capsule()).accessibilityElement(children: .combine)
            if let action {
                Button(action: action) { chip }.buttonStyle(HPPressButtonStyle())
            } else {
                chip
            }
        }
    }
}

/// A choice pill (web `.climate-card__mode-pill`): at least 36 high, `fill`; chosen = `accentSoft` with a 1.5 accent
/// ring and `accentInk` text. Selected state is announced to VoiceOver.
public struct HPChoicePill: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    public init(_ title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .hpText(.subhead, weight: isSelected ? .semibold : nil)
                .foregroundStyle(isSelected ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(isSelected ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)), in: Capsule())
                .overlay {
                    if isSelected { Capsule().strokeBorder(.accentPart(.accent), lineWidth: 1.5) }
                }
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .hpAnimation(.easeOut(duration: 0.2), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How loud a status pill is (web `.motion-list__pill`).
public enum HPPillKind: Sendable, Hashable {
    /// `fill`, `label2` text, green dot.
    case quiet
    /// `warnSoft` / `warnInk`, 600.
    case active
    /// `redSoft` / `redInk`, 600.
    case danger
    /// Without a connection: `warnSoft` / `warnInk`, 600, no dot (the state is not known).
    case unavailable
}

/// A small status pill: 26 high, 13/18 text, a 7 dot.
public struct HPStatusPill: View {
    let text: String
    let kind: HPPillKind

    public init(_ text: String, kind: HPPillKind = .quiet) {
        self.text = text
        self.kind = kind
    }

    public var body: some View {
        let (bg, fg, dot): (AnyShapeStyle, AnyShapeStyle, AnyShapeStyle) = switch kind {
        case .quiet: (AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)), AnyShapeStyle(.glas(.green)))
        case .active, .unavailable: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)), AnyShapeStyle(.glas(.warnInk)))
        case .danger: (AnyShapeStyle(.glas(.redSoft)), AnyShapeStyle(.glas(.redInk)), AnyShapeStyle(.glas(.redInk)))
        }
        HStack(spacing: 5) {
            if kind != .unavailable { Circle().fill(dot).frame(width: 7, height: 7).accessibilityHidden(true) }
            Text(text).hpText(.footnote, weight: kind == .quiet ? nil : .semibold).lineLimit(1)
                .minimumScaleFactor(0.8) // the state whole in a narrow column, a little smaller
                .hpCounting(text)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(bg, in: Capsule())
        .hpStateFade(kind)
        .accessibilityElement(children: .combine)
    }
}
