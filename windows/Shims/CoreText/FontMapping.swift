import CoreGraphics

/// Every decision about which Windows font stands in for an Apple one is in this table.
///
/// Outlines are scaled so that capitals have the Apple font's cap height, and line metrics are the Apple
/// font's too, so layout code written against Apple's numbers keeps working. Metrics are in ems.
struct FontMapping {
  struct Metrics { var ascent, descent, leading, cap, x: CGFloat }
  var metrics: Metrics
  var families: String
  var weight: Float = 400
  var width: Float = 100
  var italic = false
  /// Extra horizontal squeeze for condensed faces Windows does not have.
  var stretch: Float = 1
  var slant: Float = 0
  var optical = false

  /// For a system that has none of a mapping's families.
  static let lastResort = ["Segoe UI", "Arial"]

  // SF Pro: hhea 1950 / 494 / 0 over 2048.
  static let sf = Metrics(ascent: 0.952, descent: 0.241, leading: 0, cap: 0.705, x: 0.526)
  static let avenir = Metrics(ascent: 1, descent: 0.366, leading: 0, cap: 0.708, x: 0.468)
  static let helvetica = Metrics(ascent: 0.952, descent: 0.213, leading: 0.028, cap: 0.714, x: 0.517)
  static let menlo = Metrics(ascent: 0.928, descent: 0.236, leading: 0, cap: 0.729, x: 0.547)
  static let georgia = Metrics(ascent: 0.917, descent: 0.219, leading: 0, cap: 0.692, x: 0.481)
  // Approximate: Baskerville and Snell Roundhand appear only on the diploma.
  static let baskerville = Metrics(ascent: 0.897, descent: 0.246, leading: 0, cap: 0.66, x: 0.40)
  static let snell = Metrics(ascent: 0.95, descent: 0.32, leading: 0, cap: 0.70, x: 0.33)

  static func named(_ name: String) -> FontMapping? {
    let parts = name.split(separator: "-", maxSplits: 1)
    let family = parts[0].filter { $0 != " " }, style = parts.count > 1 ? String(parts[1]) : "Regular"
    let italic = style.contains("Italic") || style.contains("Oblique")
    let weight: Float =
      style.contains("UltraLight") ? 200 : style.contains("Light") ? 300 : style.contains("Medium") ? 500
      : style.contains("DemiBold") || style.contains("Semibold") ? 600 : style.contains("Heavy") ? 800
      : style.contains("Black") ? 900 : style.contains("Bold") ? 700 : 400
    switch family {
    case "AvenirNextCondensed":
      return FontMapping(metrics: avenir, families: "Segoe UI", weight: weight >= 800 ? 900 : weight, italic: italic, stretch: 0.8)
    case "AvenirNext", "Avenir":
      return FontMapping(metrics: avenir, families: "Segoe UI", weight: weight >= 800 ? 900 : weight, italic: italic)
    case "HelveticaNeue", "Helvetica", "Arial", "ArialMT":
      // Arial has no medium; the key legends need one, so they come from the variable interface font.
      if weight == 500 { return FontMapping(metrics: helvetica, families: "Segoe UI Variable|Arial", weight: 500, italic: italic, optical: true) }
      return FontMapping(metrics: helvetica, families: "Arial", weight: weight, italic: italic)
    case "Menlo", "Courier", "CourierNew", "SFMono":
      return FontMapping(metrics: menlo, families: "Cascadia Mono|Consolas", weight: weight, italic: italic)
    case "Georgia", "TimesNewRoman", "TimesNewRomanPS":
      return FontMapping(metrics: georgia, families: "Georgia", weight: weight, italic: italic)
    case "Baskerville":
      return FontMapping(metrics: baskerville, families: "Palatino Linotype|Georgia", weight: weight, italic: italic)
    case "SnellRoundhand":
      return FontMapping(metrics: snell, families: "Segoe Script|Gabriola", weight: weight)
    default:
      return family.hasPrefix(".SF") || family.hasPrefix("SFPro") || family.hasPrefix(".AppleSystem")
        ? system(weight: weight, italic: italic) : nil
    }
  }

  static func system(weight: Float, italic: Bool) -> FontMapping {
    // Segoe UI Variable stops at 700, so heavier weights use the static Segoe UI Black.
    weight > 700
      ? FontMapping(metrics: sf, families: "Segoe UI", weight: 900, italic: italic)
      : FontMapping(metrics: sf, families: "Segoe UI Variable|Segoe UI", weight: weight, italic: italic, optical: true)
  }
}
