import Metal
import UIKit

final class Meter: UIView {
  var value: CGFloat = 0.6 { didSet { setNeedsDisplay() } }
  var draws = 0
  override init(frame: CGRect) { super.init(frame: frame); isOpaque = false }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    draws += 1
    let c = UIGraphicsGetCurrentContext()!
    UIColor(white: 1, alpha: 0.15).setFill()
    UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).fill()
    let fill = CGRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height)
    c.saveGState()
    UIBezierPath(roundedRect: fill, cornerRadius: bounds.height / 2).addClip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor.systemGreen.cgColor, UIColor.systemYellow.cgColor] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: bounds.width, y: 0), options: [])
    c.restoreGState()
    ("HP 42/70" as NSString).draw(at: CGPoint(x: 8, y: 1), withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: UIColor.white])
  }
}

@MainActor func card(_ f: CGRect) -> UIView {
  let v = UIView(frame: f)
  v.backgroundColor = UIColor(red: 0.05, green: 0.16, blue: 0.2, alpha: 0.92)
  v.layer.cornerRadius = 14
  v.layer.cornerCurve = .continuous
  v.layer.borderWidth = 1
  v.layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor
  (v.layer.shadowColor, v.layer.shadowOpacity, v.layer.shadowRadius, v.layer.shadowOffset) = (UIColor.black.cgColor, 0.5, 8, CGSize(width: 0, height: 4))
  return v
}

@MainActor func hud() {
  let s = Stage(CGSize(width: 640, height: 400)), root = s.view
  let sky = CAGradientLayer()
  sky.frame = root.bounds
  sky.colors = [UIColor(red: 0.2, green: 0.45, blue: 0.75, alpha: 1).cgColor, UIColor(red: 0.5, green: 0.75, blue: 0.6, alpha: 1).cgColor, UIColor(red: 0.2, green: 0.35, blue: 0.2, alpha: 1).cgColor]
  sky.locations = [0, 0.6, 1]
  root.layer.addSublayer(sky)

  let party = card(CGRect(x: 16, y: 16, width: 250, height: 110))
  root.addSubview(party)
  let name = UILabel(frame: CGRect(x: 14, y: 10, width: 160, height: 24))
  name.text = "TREECKO  Lv 12"
  name.font = UIFont(name: "AvenirNext-Bold", size: 17) ?? .boldSystemFont(ofSize: 17)
  name.textColor = .white
  party.addSubview(name)
  let meter = Meter(frame: CGRect(x: 14, y: 42, width: 220, height: 16))
  party.addSubview(meter)
  let info = UILabel(frame: CGRect(x: 14, y: 64, width: 220, height: 38))
  info.numberOfLines = 2
  info.font = .systemFont(ofSize: 13)
  info.textColor = UIColor(white: 1, alpha: 0.8)
  info.text = "A wood gecko that guards its tree and never panics, even against a much larger foe in battle."
  party.addSubview(info)

  var x: CGFloat = 290
  for (title, symbol) in [("Bag", "bag.fill"), ("Party", "pawprint.fill"), ("Map", "map.fill")] {
    let b = UIButton(type: .custom)
    b.frame = CGRect(x: x, y: 20, width: 104, height: 42)
    b.backgroundColor = UIColor(red: 0.1, green: 0.45, blue: 0.45, alpha: 1)
    b.layer.cornerRadius = 21
    b.setTitle(title, for: .normal)
    b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)), for: .normal)
    b.tintColor = .systemYellow
    b.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
    b.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 0)
    root.addSubview(b)
    x += 112
  }
  let filled = UIButton(configuration: {
    var c = UIButton.Configuration.filled()
    c.title = "Open bag"
    c.image = UIImage(systemName: "bag.fill")
    c.imagePadding = 8
    c.cornerStyle = .capsule
    c.baseBackgroundColor = UIColor(red: 0.035, green: 0.13, blue: 0.16, alpha: 0.88)
    return c
  }())
  filled.frame = CGRect(x: 290, y: 78, width: 150, height: 46)
  root.addSubview(filled)
  let off = UIButton(type: .system)
  off.setTitle("System", for: .normal)
  off.frame = CGRect(x: 450, y: 78, width: 80, height: 46)
  root.addSubview(off)
  let slide = UISlider(frame: CGRect(x: 540, y: 84, width: 90, height: 34))
  slide.value = 0.4
  slide.minimumTrackTintColor = .systemCyan
  root.addSubview(slide)

  // Rings, dashes, trims and a mask
  for i in 0..<4 {
    let l = CAShapeLayer()
    l.frame = CGRect(x: 20 + CGFloat(i) * 80, y: 150, width: 64, height: 64)
    l.path = i == 3 ? UIBezierPath(roundedRect: l.bounds.insetBy(dx: 5, dy: 5), cornerRadius: 12).cgPath : UIBezierPath(ovalIn: l.bounds.insetBy(dx: 5, dy: 5)).cgPath
    l.fillColor = i == 0 ? UIColor.systemRed.cgColor : nil
    l.strokeColor = UIColor.white.cgColor
    l.lineWidth = 5
    l.lineCap = .round
    if i == 1 { (l.strokeStart, l.strokeEnd) = (0.1, 0.7) }
    if i == 2 { l.lineDashPattern = [10, 10] }
    root.layer.addSublayer(l)
  }
  let round = CAGradientLayer(), cut = CAShapeLayer()
  round.frame = CGRect(x: 340, y: 150, width: 64, height: 64)
  round.type = .conic
  (round.startPoint, round.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0))
  round.colors = [UIColor.systemRed, .systemYellow, .systemGreen, .systemBlue, .systemRed].map(\.cgColor)
  cut.path = UIBezierPath(ovalIn: round.bounds).cgPath
  round.mask = cut
  root.layer.addSublayer(round)
  let tilt = card(CGRect(x: 430, y: 150, width: 90, height: 64))
  tilt.transform = CGAffineTransform(rotationAngle: 0.3).scaledBy(x: 0.9, y: 0.9)
  tilt.alpha = 0.6
  let inner = UILabel(frame: tilt.bounds)
  (inner.text, inner.textAlignment, inner.textColor) = ("tilted", .center, .white)
  tilt.addSubview(inner)
  root.addSubview(tilt)
  let deep = UIView(frame: CGRect(x: 540, y: 150, width: 80, height: 64))
  deep.backgroundColor = .systemOrange
  var m = CATransform3DIdentity
  m.m34 = -1 / 200
  deep.layer.transform = CATransform3DRotate(m, 0.9, 0, 1, 0)
  root.addSubview(deep)

  // Blur over stripes
  let stripes = UIImageView(image: UIGraphicsImageRenderer(size: CGSize(width: 300, height: 90)).image { c in
    for i in 0..<15 { (i % 2 == 0 ? UIColor.white : .systemPurple).setFill(); c.fill(CGRect(x: i * 20, y: 0, width: 20, height: 90)) }
  })
  stripes.frame.origin = CGPoint(x: 20, y: 240)
  root.addSubview(stripes)
  let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
  glass.frame = CGRect(x: 80, y: 255, width: 180, height: 60)
  glass.layer.cornerRadius = 16
  glass.clipsToBounds = true
  let on = UILabel(frame: CGRect(x: 0, y: 0, width: 180, height: 60))
  (on.text, on.textAlignment, on.textColor) = ("frosted", .center, .white)
  glass.contentView.addSubview(on)
  root.addSubview(glass)

  // Labels: shrinking, clipping, truncating, alignment, rich text
  let texts: [(String, (UILabel) -> Void)] = [
    ("This long line is made smaller to fit", { $0.adjustsFontSizeToFitWidth = true; $0.minimumScaleFactor = 0.4 }),
    ("This long line is cut at its end instead", { _ in }),
    ("The middle of this long line goes missing", { $0.lineBreakMode = .byTruncatingMiddle }),
    ("right", { $0.textAlignment = .right; $0.shadowColor = .black; $0.shadowOffset = CGSize(width: 1, height: 1) }),
  ]
  for (i, (t, f)) in texts.enumerated() {
    let l = UILabel(frame: CGRect(x: 340, y: 236 + CGFloat(i) * 26, width: 200, height: 22))
    (l.text, l.textColor, l.backgroundColor) = (t, .white, UIColor(white: 0, alpha: 0.3))
    f(l)
    root.addSubview(l)
  }
  let rich = NSMutableAttributedString(string: "Kern ", attributes: [.kern: 4, .foregroundColor: UIColor.systemYellow])
  rich.append(NSAttributedString(string: "struck ", attributes: [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .font: UIFont.italicSystemFont(ofSize: 18)]))
  rich.append(NSAttributedString(string: "under", attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: UIColor.systemCyan]))
  let r = UILabel(frame: CGRect(x: 340, y: 344, width: 280, height: 30))
  (r.textColor, r.attributedText) = (.white, rich)
  root.addSubview(r)
  // Exclude the three GPU-only effects (conic gradient, 3D perspective, backdrop blur) when checking exact CPU/GPU agreement.
  let gpuOnly = [CGRect(x: 340, y: 150, width: 64, height: 64), CGRect(x: 520, y: 140, width: 120, height: 100), CGRect(x: 80, y: 255, width: 180, height: 60)]
  let apart = s.picture("hud", excluding: gpuOnly)
  print("hud: GPU and CPU differ by \(apart) of 255 on average (excluding GPU-only effects)")
  check(apart < 1.0, "GPU and CPU pictures agree")
  let n = meter.draws
  s.frame(5)
  check(meter.draws == n, "nothing is drawn again without need")
}

@MainActor func symbols() {
  let names = """
    arrow.uturn.backward arrow.uturn.backward.circle arrow.uturn.backward.circle.fill chevron.down chevron.right chevron.up chevron.left chevron.forward chevron.forward.2 chevron.up.2 chevron.down.2 chevron.left.circle.fill chevron.right.circle.fill chevron.down.circle.fill bolt.fill bag.fill leaf.fill backpack.fill arrow.up.arrow.down pawprint.fill checkmark checkmark.circle.fill checkmark.seal.fill arrow.down.to.line arrow.up.to.line arrow.right.to.line.compact shield.fill shield.lefthalf.filled lock.fill envelope.fill envelope.open.fill trash.fill tag.fill person.text.rectangle.fill map.fill key.fill heart.fill suit.heart.fill eye.fill circle.lefthalf.filled arrow.up.forward arrow.up arrow.down arrow.left arrow.right arrow.down.backward arrow.turn.up.right arrow.triangle.2.circlepath arrow.triangle.swap arrow.counterclockwise a.circle a.circle.fill b.circle.fill l.circle.fill r.circle.fill phone.fill moon.zzz.fill location.fill location.north.fill location.north.circle.fill list.bullet list.bullet.rectangle.fill house.fill gift.fill gamecontroller.fill figure.run figure.walk externaldrive.fill externaldrive.connected.to.line.below.fill exclamationmark.triangle.fill circle.circle.fill circle.fill circle.inset.filled circle.hexagongrid.fill chart.bar.fill cart.fill burst.fill book.fill book.closed book.closed.fill xmark xmark.circle.fill textformat.abc table.furniture sun.max.fill storefront.fill stop.fill star.fill square.fill square.grid.3x3.fill square.and.arrow.down.fill slider.horizontal.3 shippingbox.fill plus.magnifyingglass minus.magnifyingglass magnifyingglass plus.circle.fill minus.circle.fill play.rectangle.fill pills.fill person.fill person.crop.circle.fill paintpalette.fill music.note mountain.2.fill mappin.circle.fill line.3.horizontal lightbulb.fill info.circle hammer.fill forward.fill flame.fill flag.checkered eraser.fill dumbbell.fill drop.fill diamond.fill clock.arrow.circlepath chair.fill bookmark.fill bookmark.slash.fill bird.fill sparkles nosign
    """.split(whereSeparator: \.isWhitespace).map(String.init)
  let i = UIGraphicsImageRenderer(size: CGSize(width: 14 * 52, height: 9 * 52)).image { c in
    UIColor(white: 0.12, alpha: 1).setFill()
    c.fill(CGRect(x: 0, y: 0, width: 728, height: 468))
    for (n, name) in names.enumerated() {
      guard let s = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)) else { check(false, name); continue }
      s.withTintColor(.white).draw(at: CGPoint(x: CGFloat(n % 14) * 52 + 26 - s.size.width / 2, y: CGFloat(n / 14) * 52 + 26 - s.size.height / 2))
    }
  }
  save(i.cgImage!, "symbols")
}
