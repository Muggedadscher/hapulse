/// How symbols follow the text size of iOS (decided 29.12.2026: symbols and their circles grow with large text, up to a
/// limit). `unit` is how much larger body text is than at the standard size; at the standard size and below it nothing
/// changes. The limits keep room for the words beside them.
public enum SymbolGrowth {
    /// A symbol on its own beside text: at most twice as large and never over 36; one drawn larger than that stays.
    public static func icon(_ size: Double, unit: Double) -> Double {
        max(size, min(size * unit, size * 2, 36))
    }

    /// The circle, tile or column a symbol stands in: at most 1.6 times as large and never over 64; one drawn larger stays.
    /// The symbol inside grows by the same factor.
    public static func frame(_ side: Double, unit: Double) -> Double {
        max(side, min(side * unit, side * 1.6, 64))
    }
}
