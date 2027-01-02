import CoreGraphics
import Foundation
import UIKit

// Nonisolated helper matching Emerald's TransformCurtain / RibbonButtons patterns.
private final class NonIsolatedHelper {
  private final class Tile: UIButton {
    var action: Int?
  }
  private let feedback = UIImpactFeedbackGenerator(style: .light)
  private var tiles = [Tile]()

  func build(in host: UIView) -> Int {
    let tile = Tile(frame: CGRect(x: 4, y: 4, width: 40, height: 24))
    tile.action = 42
    tile.isHidden = false
    host.addSubview(tile)
    tiles.append(tile)
    feedback.impactOccurred(intensity: 0.5)
    UIView.animate(withDuration: 0.1) { tile.alpha = 0.8 } completion: { _ in }
    return tile.action ?? 0
  }
}

// Non-required override of init(style:reuseIdentifier:), matching IndexBook.DexLine and DexSearch.SearchMatchCell.
private final class CustomTableCell: UITableViewCell {
  var customInitRan = false
  let badge = UILabel()
  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    customInitRan = true
    contentView.addSubview(badge)
  }
  required init?(coder: NSCoder) { fatalError() }
}

@MainActor private final class TableSource: NSObject, UITableViewDataSource, UITableViewDelegate {
  var rows = ["Alpha", "Beta", "Gamma"]
  var selected: IndexPath?
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "custom", for: indexPath) as! CustomTableCell
    cell.badge.text = rows[indexPath.row]
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { selected = indexPath }
}

@MainActor private final class EventTarget: NSObject {
  var lastPoint: CGPoint?
  var eventNonNil = false
  func pick(_ sender: UIControl, event: UIEvent) {
    eventNonNil = true
    if let touch = event.allTouches?.first { lastPoint = touch.location(in: sender) }
  }
}

private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
  var buf = [UInt8](repeating: 0, count: image.width * image.height * 4)
  let c = CGContext(
    data: &buf, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  let i = (y * image.width + x) * 4
  return (buf[i], buf[i + 1], buf[i + 2], buf[i + 3])
}

@MainActor func behaviour() {
  // 1. CGPath.normalized() merges overlapping ellipses cleanly and respects evenOdd holes.
  do {
    let grounds = CGMutablePath()
    grounds.addEllipse(in: CGRect(x: 10, y: 10, width: 60, height: 60))
    grounds.addEllipse(in: CGRect(x: 40, y: 10, width: 60, height: 60))
    let shore = grounds.normalized()
    check(!shore.isEmpty, "normalized path is non-empty")
    check(shore.contains(CGPoint(x: 25, y: 40)), "normalized path contains left lobe")
    check(shore.contains(CGPoint(x: 55, y: 40)), "normalized path contains overlap center")
    check(shore.contains(CGPoint(x: 85, y: 40)), "normalized path contains right lobe")
    check(!shore.contains(CGPoint(x: 5, y: 5)), "normalized path excludes exterior")

    // Stroking the normalized outline must leave the internal overlap arc unpainted.
    let fmt = UIGraphicsImageRendererFormat()
    fmt.scale = 1
    let stroked = UIGraphicsImageRenderer(size: CGSize(width: 110, height: 80), format: fmt).image { ctx in
      ctx.cgContext.setStrokeColor(UIColor.white.cgColor)
      ctx.cgContext.setLineWidth(2)
      ctx.cgContext.addPath(shore)
      ctx.cgContext.strokePath()
    }
    let seam = pixel(stroked.cgImage!, x: 40, y: 40)
    let outer = pixel(stroked.cgImage!, x: 10, y: 40)
    check(seam.a == 0, "normalized stroke has no interior seam at (40,40)")
    check(outer.a > 128, "normalized stroke paints outer shoreline at (10,40)")

    let ring = CGMutablePath()
    ring.addEllipse(in: CGRect(x: 0, y: 0, width: 80, height: 80))
    ring.addEllipse(in: CGRect(x: 20, y: 20, width: 40, height: 40))
    let donut = ring.normalized(using: .evenOdd)
    check(!donut.contains(CGPoint(x: 40, y: 40)), "evenOdd normalized path preserves center hole")
    check(donut.contains(CGPoint(x: 10, y: 40)), "evenOdd normalized path keeps outer ring")
  }

  // 2. UITableViewCell subclass with non-required init(style:reuseIdentifier:).
  do {
    let s = Stage(CGSize(width: 320, height: 240))
    let table = UITableView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), style: .plain)
    let src = TableSource()
    table.rowHeight = 44
    table.dataSource = src
    table.delegate = src
    table.register(CustomTableCell.self, forCellReuseIdentifier: "custom")
    s.view.addSubview(table)
    s.frame()
    let cell = table.cellForRow(at: IndexPath(row: 1, section: 0)) as? CustomTableCell
    check(cell != nil, "UITableView dequeued registered non-required cell subclass")
    check(cell?.customInitRan == true, "custom override init(style:reuseIdentifier:) ran")
    check(cell?.badge.text == "Beta", "cell configured by dataSource")
    s.tap(100, 66)
    check(src.selected == IndexPath(row: 1, section: 0), "tapping table row selects it")
  }

  // 3. AttributeContainer([.font: ...]) & UIButton.Configuration.attributedTitle (Market.swift:549).
  do {
    let font = UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold)
    var style = UIButton.Configuration.filled()
    style.cornerStyle = .capsule
    style.attributedTitle = AttributedString(
      "+10", attributes: AttributeContainer([.font: font, .foregroundColor: UIColor.systemYellow]))
    let b = UIButton(configuration: style)
    let attr = b.titleLabel?.attributedText
    check(attr?.string == "+10", "button configuration attributedTitle text preserved")
    let resolvedFont = attr?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
    let resolvedColor = attr?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
    check(resolvedFont?.pointSize == 16, "button configuration attributedTitle preserves font")
    check(resolvedColor == UIColor.systemYellow, "button configuration attributedTitle preserves foregroundColor")
  }

  // 4. UIEvent.current set while UIControl sends actions (FrontierPassHUD.swift:96).
  do {
    let s = Stage(CGSize(width: 240, height: 180))
    let control = UIControl(frame: CGRect(x: 20, y: 30, width: 120, height: 80))
    let target = EventTarget()
    control.addTarget(
      target,
      action: Selector(action: { t, sender in
        MainActor.assumeIsolated { (t as! EventTarget).pick(sender as! UIControl, event: UIEvent.current!) }
      }), for: .touchUpInside)
    s.view.addSubview(control)
    s.frame()
    s.tap(75, 65)
    check(target.eventNonNil, "UIEvent.current delivered during UIControl action")
    check(target.lastPoint.map { near($0.x, 55) && near($0.y, 35) } == true, "UIEvent.current touch location in control matches tap")
  }

  // 5. Shadows in flipped UIGraphicsImageRenderer context (setBaseCTM) and CALayer.render(in:).
  do {
    let fmt = UIGraphicsImageRendererFormat()
    fmt.scale = 2
    let direct = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80), format: fmt).image { ctx in
      let c = ctx.cgContext
      c.setShadow(offset: CGSize(width: 8, height: 10), blur: 2, color: UIColor.red.cgColor)
      c.setFillColor(UIColor.white.cgColor)
      c.fill(CGRect(x: 20, y: 20, width: 20, height: 20))
    }
    let belowRight = pixel(direct.cgImage!, x: 84, y: 88)  // point (42, 44) at 2x
    let aboveLeft = pixel(direct.cgImage!, x: 24, y: 20)   // point (12, 10) at 2x
    check(belowRight.r > 120 && belowRight.g < 40, "direct shadow lands below-right in flipped context")
    check(aboveLeft.a == 0, "direct shadow does not flip upward")

    // CALayer.render(in:) inside UIGraphicsImageRenderer (EncounterHUD.swift:181).
    let box = UIView(frame: CGRect(x: 20, y: 20, width: 20, height: 20))
    box.backgroundColor = .white
    box.layer.shadowColor = UIColor.red.cgColor
    box.layer.shadowOpacity = 1
    box.layer.shadowRadius = 1
    box.layer.shadowOffset = CGSize(width: 8, height: 10)
    let container = UIView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
    container.addSubview(box)
    let rendered = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80), format: fmt).image { ctx in
      container.layer.render(in: ctx.cgContext)
    }
    let layerBelowRight = pixel(rendered.cgImage!, x: 84, y: 88)
    let layerAboveLeft = pixel(rendered.cgImage!, x: 24, y: 20)
    check(layerBelowRight.r > 120 && layerBelowRight.g < 40, "CALayer.render(in:) shadow lands below-right in UIGraphicsImageRenderer")
    check(layerAboveLeft.a == 0, "CALayer.render(in:) shadow does not flip upward")
  }

  // 6. Nonisolated helper interacting with UIKit (@preconcurrency @MainActor).
  do {
    let s = Stage(CGSize(width: 200, height: 100))
    let helper = NonIsolatedHelper()
    check(helper.build(in: s.view) == 42, "nonisolated UIKit helper compiles and runs")
    s.run(0.2)
  }

  // 7. Auto Layout + UIStackView + UISwitch + UIAlertController.
  do {
    let s = Stage(CGSize(width: 300, height: 200))
    let a = UIView(), b = UIView()
    a.translatesAutoresizingMaskIntoConstraints = false
    b.translatesAutoresizingMaskIntoConstraints = false
    s.view.addSubview(a)
    s.view.addSubview(b)
    NSLayoutConstraint.activate([
      a.leadingAnchor.constraint(equalTo: s.view.leadingAnchor, constant: 10),
      a.topAnchor.constraint(equalTo: s.view.topAnchor, constant: 20),
      a.widthAnchor.constraint(equalToConstant: 80),
      a.heightAnchor.constraint(equalToConstant: 40),
      b.leadingAnchor.constraint(equalTo: a.trailingAnchor, constant: 12),
      b.centerYAnchor.constraint(equalTo: a.centerYAnchor),
      b.widthAnchor.constraint(equalTo: a.widthAnchor, multiplier: 0.5),
      b.heightAnchor.constraint(equalToConstant: 20),
    ])
    s.frame()
    check(near(a.frame, CGRect(x: 10, y: 20, width: 80, height: 40)), "Auto Layout positions first view")
    check(near(b.frame, CGRect(x: 102, y: 30, width: 40, height: 20)), "Auto Layout chains relative constraints")

    let sw = UISwitch(frame: CGRect(x: 10, y: 80, width: 51, height: 31))
    var toggled = false
    sw.addAction(UIAction { _ in toggled = true }, for: .valueChanged)
    s.view.addSubview(sw)
    s.frame()
    s.tap(30, 95)
    check(sw.isOn && toggled, "UISwitch toggles and fires valueChanged")

    let alert = UIAlertController(title: "Save", message: "Continue?", preferredStyle: .alert)
    var confirmed = false
    alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in confirmed = true })
    s.controller.present(alert, animated: false)
    s.frame()
    check(s.host.confirm(), "HostWindow.confirm chooses alert default action")
    s.run(0.3)
    check(confirmed, "alert handler ran after dismiss")
  }

  // 8. Scoped bitmap reads synchronize drawing without changing the public live-data contract.
  do {
    let c = CGContext(
      data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let whole = CGRect(x: 0, y: 0, width: 8, height: 8)
    c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    c.fill(whole)
    check(c._withBitmapReadAccess { $0.load(as: UInt8.self) } == 255, "scoped read sees pending red fill")
    c.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
    c.fill(whole)
    check(c._withBitmapReadAccess { $0.load(fromByteOffset: 1, as: UInt8.self) } == 255, "second scoped read sees green fill")
    let live = c.data!.assumingMemoryBound(to: UInt8.self)
    c.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    c.fill(whole)
    check(live[2] == 255, "public data pointer remains live after drawing")
    (live[0], live[1], live[2], live[3]) = (23, 27, 31, 255)
    check(c._withBitmapReadAccess { $0.load(as: UInt8.self) } == 23, "scoped access sees external pixel write")
    c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    c.fill(whole)
    check(live[0] == 255 && live[1] == 0 && live[2] == 0, "scoped read does not revoke previous pointer exposure")
  }

  // 9. A gradient under a clip that ends within a pixel covers as much of it as a plain fill does.
  do {
    /// Alpha at the left edge of the clip and at its corner.
    func edge(_ paint: (CGContext) -> Void) -> [Int] {
      let c = CGContext(
        data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 80,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )!
      c.clip(to: CGRect(x: 4.5, y: 4.5, width: 10, height: 10))
      paint(c)
      return c._withBitmapReadAccess { p in [10, 15].map { Int(p.load(fromByteOffset: $0 * 80 + 4 * 4 + 3, as: UInt8.self)) } }
    }
    let white = CGColor(gray: 1, alpha: 1), centre = CGPoint(x: 10, y: 10)
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [white, white] as CFArray, locations: [0, 1])!
    let on: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    let plain = edge { $0.setFillColor(white); $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20)) }
    let linear = edge { $0.drawLinearGradient(g, start: .zero, end: CGPoint(x: 20, y: 0), options: on) }
    let radial = edge { $0.drawRadialGradient(g, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: 5, options: on) }
    check(zip(plain, [128, 64]).allSatisfy { abs($0 - $1) <= 10 }, "half and a quarter of a pixel: \(plain)")
    check(zip(linear, plain).allSatisfy { abs($0 - $1) <= 4 }, "linear gradient at the edge of a clip: \(linear), not \(plain)")
    check(zip(radial, plain).allSatisfy { abs($0 - $1) <= 4 }, "radial gradient at the edge of a clip: \(radial), not \(plain)")
  }

  // 10. A label takes the same words again, with attributes that are other objects (DialogueHUD.swift:265).
  do {
    func line(_ colour: CGFloat, _ size: CGFloat = 15, name: Int = 0) -> NSAttributedString {
      let t = NSMutableAttributedString(string: "MOM: Hello", attributes: [
        .foregroundColor: UIColor(red: colour, green: 0, blue: 0, alpha: 1), .font: UIFont.systemFont(ofSize: size)])
      if name > 0 { t.addAttribute(.foregroundColor, value: UIColor(red: 0, green: 1, blue: 0, alpha: 1), range: NSRange(location: 0, length: name)) }
      return t
    }
    let label = UILabel()
    /// Whether the label took the text for a new one.
    func changed(_ t: NSAttributedString) -> Bool {
      let old = label.attributedText
      label.attributedText = t
      return label.attributedText !== old
    }
    label.attributedText = line(1)
    check(!changed(line(1)), "equal attributes in other objects")
    check(changed(line(0.5)), "another colour")
    check(changed(line(0.5, 16)), "another font")
    check(changed(line(0.5, 16, name: 4)) && !changed(line(0.5, 16, name: 4)) && changed(line(0.5, 16, name: 3)), "other runs")
    check(changed(NSAttributedString(string: "MOM: Hello")) && changed(NSAttributedString(string: "")), "without attributes, and empty")
  }
}
