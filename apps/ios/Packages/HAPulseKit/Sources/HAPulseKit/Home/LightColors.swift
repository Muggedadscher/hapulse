import Foundation

/// What a light can do with colour (web `LightCard`): its white range and whether it has a hue. Home Assistant turns
/// every native colour mode into `hs_color`, so hue and saturation describe them all.
public struct LightColors: Equatable, Sendable {
    /// The warm to cold white range in kelvin; nil without one.
    public var kelvin: ClosedRange<Double>?
    public var temperature: Double?
    public var color: Bool
    public var hue: Double?
    public var saturation: Double?

    private static let colorModes: Set<String> = ["hs", "rgb", "rgbw", "rgbww", "xy"]

    public init(_ e: HAEntity) {
        let a = e.attributes
        let modes = a["supported_color_modes"]?.array?.compactMap(\.string) ?? []
        let low = a["min_color_temp_kelvin"]?.number ?? 2200, high = a["max_color_temp_kelvin"]?.number ?? 6500
        kelvin = modes.contains("color_temp") && low < high ? low...high : nil
        temperature = a["color_temp_kelvin"]?.number
        color = modes.contains(where: Self.colorModes.contains)
        let hs = a["hs_color"]?.array?.compactMap(\.number) ?? []
        hue = hs.first
        saturation = hs.count > 1 ? hs[1] : nil
    }
}
