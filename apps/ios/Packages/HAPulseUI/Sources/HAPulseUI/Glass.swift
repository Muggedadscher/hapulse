import SwiftUI
import HAPulseKit

/// The one entry point to the system's Liquid Glass. Everything glass in the app goes through here, so a fallback
/// material (an older iOS, "reduce transparency") is a change in this file only.
public enum HPGlassKind: Sendable {
    /// Floating controls: tab bar, capsules, buttons on top of content.
    case regular
    /// Clear glass over pictures (camera stage).
    case clear
}

extension EnvironmentValues {
    /// The glass strength in effect (settings `glassStrength`, `reduceTransparency`, plus the device's own
    /// "reduce transparency" and "increase contrast"; `GlasStrength.effective`). The app sets it once at its root.
    @Entry public var glasStrength: GlasStrength = .clear
}

extension View {
    public func hpGlass<S: Shape>(_ kind: HPGlassKind = .regular, in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(HPGlassModifier(kind: kind, shape: shape, tint: tint, interactive: interactive))
    }

    /// The surface of a sheet or inspector: the system's glass, or with the strength "opaque" the solid sheet
    /// colour (web: `sheetSolid` without a filter, GLAS-DESIGN §3.4).
    public func hpSheetSurface() -> some View { modifier(HPSheetSurface()) }
}

/// The app's own glass surfaces follow the strength: clear = the system's glass, tinted = the same with the sheet
/// colour mixed in (the web's tint 0.75), opaque = a solid fill without glass.
private struct HPGlassModifier<S: Shape>: ViewModifier {
    let kind: HPGlassKind
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.glasStrength) private var strength
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if strength == .opaque {
            // over pictures the web uses a dark fill (`--g-glass-opaque-clear-fill`)
            content.background(kind == .clear ? AnyShapeStyle(Color.black.opacity(0.72)) : AnyShapeStyle(GlasStyle(.sheetSolid)), in: shape)
        } else {
            content.glassEffect(glass, in: shape)
        }
    }

    private var glass: Glass {
        var glass: Glass = kind == .clear ? .clear : .regular
        if let tint {
            glass = glass.tint(tint)
        } else if kind == .clear {
            // over a white wall or snow the bare clear glass swallows its white signs (web `--g-glass-clear-text-fill`)
            glass = glass.tint(.black.opacity(0.5))
        } else if strength == .tinted {
            glass = glass.tint(Color(GlasColor.sheetSolid.value(dark: scheme == .dark)).opacity(0.75))
        }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

private struct HPSheetSurface: ViewModifier {
    @Environment(\.glasStrength) private var strength

    func body(content: Content) -> some View {
        if strength == .opaque {
            content.presentationBackground(.glas(.sheetSolid))
        } else {
            content
        }
    }
}

/// A content card of the style Glas: opaque `card` surface (the web uses glass only for the functional layer), radius
/// 26, padding 16.
public struct HPCard<Content: View>: View {
    /// `group` in a window: in the dark a `card` has the window's own colour
    let surface: GlasColor
    let content: Content
    public init(surface: GlasColor = .card, @ViewBuilder content: () -> Content) {
        self.surface = surface
        self.content = content()
    }

    public var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hpCapped()
            .background(.glas(surface), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
