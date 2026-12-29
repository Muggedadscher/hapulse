import SwiftUI
import HAPulseKit

/// The tone of a room card (web `.g-room[data-tone]`).
public enum HPRoomCardTone: Sendable, Hashable {
    /// a light is on: yellow circle, dark glyph
    case on
    /// open window or door: `warnSoft` circle with `warnInk`, a 1.5 ring in `warnSoft`
    case warn
    /// open gate, water, smoke: `redSoft` circle with `redInk`, a 1.5 ring in `redSoft`
    case alarm
}

/// A room card of the iPad's rooms page (web `.g-room` in Glas, phone): at least 96 high, radius 22, on `card` with its shadow;
/// on top the name 600 17/22, below a circle 26 (glyph 15) and two lines 13/18 `label2` (a status in line 2: `label`,
/// 600). A tap opens the room.
public struct HPRoomCard: View {
    let name: String
    let icon: String
    let line1: String
    let line2: String?
    let line2IsStatus: Bool
    let tone: HPRoomCardTone?
    let label: String
    let action: () -> Void

    public init(name: String, icon: String, line1: String, line2: String?, line2IsStatus: Bool, tone: HPRoomCardTone?,
                label: String, action: @escaping () -> Void) {
        self.name = name
        self.icon = icon
        self.line1 = line1
        self.line2 = line2
        self.line2IsStatus = line2IsStatus
        self.tone = tone
        self.label = label
        self.action = action
    }

    static func circleColors(_ tone: HPRoomCardTone?) -> (AnyShapeStyle, AnyShapeStyle) {
        switch tone {
        case .on: (AnyShapeStyle(.glas(.yellow)), AnyShapeStyle(.glas(.glyphDark)))
        case .warn: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        case .alarm: (AnyShapeStyle(.glas(.redSoft)), AnyShapeStyle(.glas(.redInk)))
        case nil: (AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)))
        }
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let circle = Self.circleColors(tone)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HPWordText(name, style: .headline, lineLimit: 2).foregroundStyle(.glas(.label))
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(circle.0)
                        HPIcon(icon, size: 15, strokeWidth: 2).hpSymbolFade(icon).foregroundStyle(circle.1)
                    }
                    .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(line1).hpText(.footnote).foregroundStyle(.glas(.label2)).monospacedDigit().lineLimit(1).hpCounting(line1)
                        if let line2 {
                            Text(line2)
                                .hpText(.footnote, weight: line2IsStatus ? .semibold : nil)
                                .foregroundStyle(line2IsStatus ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.glas(.label2)))
                                .monospacedDigit()
                                .lineLimit(1)
                                .hpCounting(line2)
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: 13, leading: 16, bottom: 12, trailing: 12))
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .background(.glas(.card), in: shape)
            .overlay {
                switch tone {
                case .warn: shape.strokeBorder(.glas(.warnSoft), lineWidth: 1.5)
                case .alarm: shape.strokeBorder(.glas(.redSoft), lineWidth: 1.5)
                default: EmptyView()
                }
            }
            .hpStateFade(tone)
            .hpShadow(.card)
            .contentShape(shape)
        }
        .buttonStyle(HPPressButtonStyle(pointer: .tile))
        .accessibilityLabel(label)
    }
}

/// The heading of a room's section on the overview (Apple Home): the room's symbol in a circle 26, its name 600 20/25
/// with a chevron, under it a status if there is one ("Window open", 13/18 600), right the climate 15/20 `label2`.
/// It opens the room.
public struct HPRoomHead: View {
    let name: String
    let icon: String
    let status: String?
    let climate: String?
    let tone: HPRoomCardTone?
    let label: String
    let action: () -> Void

    public init(name: String, icon: String, status: String?, climate: String?, tone: HPRoomCardTone?, label: String,
                action: @escaping () -> Void) {
        self.name = name
        self.icon = icon
        self.status = status
        self.climate = climate
        self.tone = tone
        self.label = label
        self.action = action
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpPlainHeads) private var plain

    public var body: some View {
        let colors = HPRoomCard.circleColors(tone)
        // with the accessibility text sizes the climate stands under the name, which keeps the width
        let stacked = typeSize.isAccessibilitySize
        Button(action: action) {
            HStack(spacing: 8) {
                if !plain {
                    HPIcon(icon, size: 15, strokeWidth: 2)
                        .hpSymbolFade(icon)
                        .foregroundStyle(colors.1)
                        .frame(width: 26, height: 26)
                        .background(colors.0, in: Circle())
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        HPWordText(name, style: plain ? .title2 : .title3, lineLimit: stacked ? 2 : 1).foregroundStyle(.glas(.label))
                        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label3))
                    }
                    if let status {
                        Text(status).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(1)
                            .hpCounting(status)
                            .transition(.opacity)
                    }
                    if stacked, let climate {
                        Text(climate).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(climate)
                    }
                }
                Spacer(minLength: 8)
                if !stacked, let climate {
                    Text(climate).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(climate)
                }
            }
            .hpStateFade(tone)
            .hpStateFade(status == nil)
            .padding(.leading, plain ? 4 : 0)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(pointer: .text))
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isHeader)
    }
}
