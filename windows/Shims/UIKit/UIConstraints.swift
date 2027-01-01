import Foundation

public struct UILayoutPriority: RawRepresentable, Hashable, Sendable {
  public let rawValue: Float
  public init(rawValue: Float) { self.rawValue = rawValue }
  public init(_ rawValue: Float) { self.rawValue = rawValue }
  public static let required = Self(1000)
  public static let defaultHigh = Self(750)
  public static let defaultLow = Self(250)
  public static let fittingSizeLevel = Self(50)
  public static func + (a: Self, b: Float) -> Self { Self(a.rawValue + b) }
  public static func - (a: Self, b: Float) -> Self { Self(a.rawValue - b) }
}

@preconcurrency @MainActor public final class UILayoutGuide: NSObject, UILayoutItem {
  enum Kind { case own, safeArea, margins }
  let kind: Kind
  public internal(set) weak var owningView: UIView?
  public var identifier = ""
  /// The last solved place of a guide that was added to a view.
  var solved = CGRect.zero
  init(_ kind: Kind, _ owner: UIView?) { (self.kind, owningView) = (kind, owner) }
  public override convenience init() { self.init(.own, nil) }
  var insets: UIEdgeInsets { kind == .safeArea ? owningView?.safeAreaInsets ?? .zero : owningView?.layoutMargins ?? .zero }
  public var layoutFrame: CGRect { kind == .own ? solved : owningView?.bounds.inset(by: insets) ?? .zero }
}
@preconcurrency @MainActor public protocol UILayoutItem: AnyObject {}
extension UIView: UILayoutItem {}

@preconcurrency @MainActor public final class NSLayoutConstraint: NSObject {
  public enum Relation: Int, Sendable { case lessThanOrEqual = -1, equal, greaterThanOrEqual }
  public enum Attribute: Int, Sendable {
    case left = 1, right, top, bottom, leading, trailing, width, height, centerX, centerY, lastBaseline, firstBaseline
    case leftMargin, rightMargin, topMargin, bottomMargin, leadingMargin, trailingMargin, centerXWithinMargins, centerYWithinMargins
    case notAnAttribute = 0
  }
  public enum Axis: Int, Sendable { case horizontal, vertical }

  public private(set) weak var firstItem: UILayoutItem?
  public private(set) weak var secondItem: UILayoutItem?
  public let firstAttribute, secondAttribute: Attribute
  public let relation: Relation
  public let multiplier: CGFloat
  public var constant: CGFloat { didSet { if constant != oldValue { changed() } } }
  public var priority = UILayoutPriority.required { didSet { if priority != oldValue { changed() } } }
  public var identifier: String?
  weak var owner: UIView?

  public init(
    item a: Any, attribute: Attribute, relatedBy relation: Relation, toItem b: Any?, attribute other: Attribute, multiplier: CGFloat, constant: CGFloat
  ) {
    (firstItem, secondItem) = (a as? UILayoutItem, b as? UILayoutItem)
    (firstAttribute, secondAttribute, self.relation, self.multiplier, self.constant) = (attribute, other, relation, multiplier, constant)
  }
  private func changed() { owner?.layoutRoot?.setNeedsLayout() }
  private static func view(_ i: UILayoutItem?) -> UIView? { i as? UIView ?? (i as? UILayoutGuide)?.owningView }
  public var isActive: Bool {
    get { owner != nil }
    set {
      guard newValue != isActive else { return }
      if !newValue {
        changed()
        owner?.ownConstraints.removeAll { $0 === self }
        owner = nil
        return
      }
      guard let a = Self.view(firstItem) else { return }
      var home: UIView? = a
      if secondItem != nil, let b = Self.view(secondItem) {
        while let h = home, !b.isDescendant(of: h) { home = h.superview }
        precondition(home != nil, "A constraint joins views that have no common ancestor")
      }
      owner = home
      home!.ownConstraints.append(self)
      changed()
    }
  }
  public class func activate(_ list: [NSLayoutConstraint]) { for c in list { c.isActive = true } }
  public class func deactivate(_ list: [NSLayoutConstraint]) { for c in list { c.isActive = false } }
}

// MARK: - Anchors

@preconcurrency @MainActor public class NSLayoutAnchor<Kind>: NSObject {
  let item: UILayoutItem, attribute: NSLayoutConstraint.Attribute
  init(_ i: UILayoutItem, _ a: NSLayoutConstraint.Attribute) { (item, attribute) = (i, a) }
  func make(_ r: NSLayoutConstraint.Relation, _ o: NSLayoutAnchor?, _ m: CGFloat, _ c: CGFloat) -> NSLayoutConstraint {
    NSLayoutConstraint(item: item, attribute: attribute, relatedBy: r, toItem: o?.item, attribute: o?.attribute ?? .notAnAttribute, multiplier: m, constant: c)
  }
  public func constraint(equalTo o: NSLayoutAnchor<Kind>) -> NSLayoutConstraint { make(.equal, o, 1, 0) }
  public func constraint(greaterThanOrEqualTo o: NSLayoutAnchor<Kind>) -> NSLayoutConstraint { make(.greaterThanOrEqual, o, 1, 0) }
  public func constraint(lessThanOrEqualTo o: NSLayoutAnchor<Kind>) -> NSLayoutConstraint { make(.lessThanOrEqual, o, 1, 0) }
  public func constraint(equalTo o: NSLayoutAnchor<Kind>, constant c: CGFloat) -> NSLayoutConstraint { make(.equal, o, 1, c) }
  public func constraint(greaterThanOrEqualTo o: NSLayoutAnchor<Kind>, constant c: CGFloat) -> NSLayoutConstraint { make(.greaterThanOrEqual, o, 1, c) }
  public func constraint(lessThanOrEqualTo o: NSLayoutAnchor<Kind>, constant c: CGFloat) -> NSLayoutConstraint { make(.lessThanOrEqual, o, 1, c) }
}
public enum _XAxis {}
public enum _YAxis {}
public enum _Dimension {}
public typealias NSLayoutXAxisAnchor = NSLayoutAnchor<_XAxis>
public typealias NSLayoutYAxisAnchor = NSLayoutAnchor<_YAxis>
@preconcurrency @MainActor public final class NSLayoutDimension: NSLayoutAnchor<_Dimension> {
  public func constraint(equalToConstant c: CGFloat) -> NSLayoutConstraint { make(.equal, nil, 1, c) }
  public func constraint(greaterThanOrEqualToConstant c: CGFloat) -> NSLayoutConstraint { make(.greaterThanOrEqual, nil, 1, c) }
  public func constraint(lessThanOrEqualToConstant c: CGFloat) -> NSLayoutConstraint { make(.lessThanOrEqual, nil, 1, c) }
  public func constraint(equalTo o: NSLayoutDimension, multiplier m: CGFloat, constant c: CGFloat = 0) -> NSLayoutConstraint { make(.equal, o, m, c) }
  public func constraint(greaterThanOrEqualTo o: NSLayoutDimension, multiplier m: CGFloat, constant c: CGFloat = 0) -> NSLayoutConstraint { make(.greaterThanOrEqual, o, m, c) }
  public func constraint(lessThanOrEqualTo o: NSLayoutDimension, multiplier m: CGFloat, constant c: CGFloat = 0) -> NSLayoutConstraint { make(.lessThanOrEqual, o, m, c) }
}
extension UILayoutItem {
  @preconcurrency @MainActor public var leftAnchor: NSLayoutXAxisAnchor { .init(self, .left) }
  @preconcurrency @MainActor public var rightAnchor: NSLayoutXAxisAnchor { .init(self, .right) }
  @preconcurrency @MainActor public var leadingAnchor: NSLayoutXAxisAnchor { .init(self, .leading) }
  @preconcurrency @MainActor public var trailingAnchor: NSLayoutXAxisAnchor { .init(self, .trailing) }
  @preconcurrency @MainActor public var centerXAnchor: NSLayoutXAxisAnchor { .init(self, .centerX) }
  @preconcurrency @MainActor public var topAnchor: NSLayoutYAxisAnchor { .init(self, .top) }
  @preconcurrency @MainActor public var bottomAnchor: NSLayoutYAxisAnchor { .init(self, .bottom) }
  @preconcurrency @MainActor public var centerYAnchor: NSLayoutYAxisAnchor { .init(self, .centerY) }
  @preconcurrency @MainActor public var firstBaselineAnchor: NSLayoutYAxisAnchor { .init(self, .firstBaseline) }
  @preconcurrency @MainActor public var lastBaselineAnchor: NSLayoutYAxisAnchor { .init(self, .lastBaseline) }
  @preconcurrency @MainActor public var widthAnchor: NSLayoutDimension { .init(self, .width) }
  @preconcurrency @MainActor public var heightAnchor: NSLayoutDimension { .init(self, .height) }
}

// MARK: - Layout

extension UIView {
  public var constraints: [NSLayoutConstraint] { ownConstraints }
  public func addConstraint(_ c: NSLayoutConstraint) { c.isActive = true }
  public func addConstraints(_ c: [NSLayoutConstraint]) { NSLayoutConstraint.activate(c) }
  public func removeConstraint(_ c: NSLayoutConstraint) { c.isActive = false }
  public func removeConstraints(_ c: [NSLayoutConstraint]) { NSLayoutConstraint.deactivate(c) }
  public var layoutGuides: [UILayoutGuide] { guides }
  public func addLayoutGuide(_ g: UILayoutGuide) { g.owningView = self; guides.append(g) }
  public func removeLayoutGuide(_ g: UILayoutGuide) { guides.removeAll { $0 === g }; g.owningView = nil }
  public func setContentHuggingPriority(_ p: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
    if axis == .horizontal { hugging.x = p } else { hugging.y = p }
    layoutRoot?.setNeedsLayout()
  }
  public func contentHuggingPriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority { axis == .horizontal ? hugging.x : hugging.y }
  public func setContentCompressionResistancePriority(_ p: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
    if axis == .horizontal { resistance.x = p } else { resistance.y = p }
    layoutRoot?.setNeedsLayout()
  }
  public func contentCompressionResistancePriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority {
    axis == .horizontal ? resistance.x : resistance.y
  }

  /// The view whose layout settles this one's constraints: the nearest placed by its frame.
  var layoutRoot: UIView? {
    var v = self
    while !v.translatesAutoresizingMaskIntoConstraints || v.superview is UIStackView, let up = v.superview { v = up }
    return v
  }
  func dropConstraints(touching view: UIView) {
    var up: UIView? = self
    while let u = up {
      for c in u.ownConstraints {
        for i in [c.firstItem, c.secondItem] {
          if let v = i as? UIView ?? (i as? UILayoutGuide)?.owningView, v.isDescendant(of: view) { c.isActive = false }
        }
      }
      up = u.superview
    }
  }
  private var constrained: Bool { !ownConstraints.isEmpty || subviews.contains { $0.constrained } }

  func solveConstraints() {
    guard translatesAutoresizingMaskIntoConstraints || superview == nil, constrained else { return }
    var wraps = [ObjectIdentifier: CGFloat]()
    for round in 0..<2 {
      var s = LayoutSystem(self, size: bounds.size, wraps: wraps)
      s.solve()
      // The height of wrapped text follows from the width that the first round found.
      if round == 0, s.wrap(&wraps) { continue }
      s.apply()
      break
    }
  }
  public static let layoutFittingCompressedSize = CGSize.zero
  public static let layoutFittingExpandedSize = CGSize(width: 10000, height: 10000)
  open func systemLayoutSizeFitting(_ target: CGSize) -> CGSize {
    systemLayoutSizeFitting(target, withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .fittingSizeLevel)
  }
  open func systemLayoutSizeFitting(
    _ target: CGSize, withHorizontalFittingPriority h: UILayoutPriority, verticalFittingPriority v: UILayoutPriority
  ) -> CGSize {
    var wraps = [ObjectIdentifier: CGFloat]()
    for round in 0..<2 {
      var s = LayoutSystem(self, size: nil, wraps: wraps)
      s.fit(target, h, v)
      s.solve()
      if round == 0, s.wrap(&wraps) { continue }
      return s.rootSize
    }
    return .zero
  }
}

/// The equations of one tree, in the coordinates of its root.
@MainActor private struct LayoutSystem {
  typealias E = LinearSolver.Expression
  struct Box { var x, y, w, h: E }
  let root: UIView
  var solver = LinearSolver(), next = 0
  var boxes = [ObjectIdentifier: Box](), free = [(UIView, Box)](), freeGuides = [(UILayoutGuide, Box)]()
  let wraps: [ObjectIdentifier: CGFloat]

  init(_ root: UIView, size: CGSize?, wraps: [ObjectIdentifier: CGFloat]) {
    (self.root, self.wraps) = (root, wraps)
    var b = Box(x: E(), y: E(), w: E(), h: E())
    if let size {
      (b.w, b.h) = (E(Double(size.width)), E(Double(size.height)))
    } else {
      (b.w, b.h) = (variable(), variable())
      atLeastZero(b)
    }
    boxes[ObjectIdentifier(root)] = b
    if size == nil { content(root, b) }
    visit(root)
  }
  private mutating func variable() -> E { next += 1; return E(variable: next) }
  private mutating func atLeastZero(_ b: Box) {
    solver.add(b.w, .greaterOrEqual, weight: nil)
    solver.add(b.h, .greaterOrEqual, weight: nil)
  }
  /// Strengths are far enough apart that no number of weak constraints outweighs a strong one in practice.
  private static func weight(_ p: UILayoutPriority) -> Double? { p.rawValue >= 1000 ? nil : pow(1.03, Double(p.rawValue)) }

  private mutating func visit(_ v: UIView) {
    let up = boxes[ObjectIdentifier(v)]!
    for g in v.guides {
      let b = Box(x: variable(), y: variable(), w: variable(), h: variable())
      atLeastZero(b)
      boxes[ObjectIdentifier(g)] = b
      freeGuides.append((g, b))
    }
    for c in v.subviews {
      let b: Box
      if c.translatesAutoresizingMaskIntoConstraints || (v as? UIStackView)?.arrangedSubviews.contains(where: { $0 === c }) == true {
        let f = c.frame, o = v.bounds.origin
        b = Box(x: up.x + Double(f.minX - o.x), y: up.y + Double(f.minY - o.y), w: E(Double(f.width)), h: E(Double(f.height)))
      } else {
        b = Box(x: variable(), y: variable(), w: variable(), h: variable())
        atLeastZero(b)
        content(c, b)
        free.append((c, b))
      }
      boxes[ObjectIdentifier(c)] = b
      visit(c)
    }
  }
  private mutating func content(_ v: UIView, _ b: Box) {
    var s = v.intrinsicContentSize
    if let w = wraps[ObjectIdentifier(v)] { s.height = v.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height }
    if s.width >= 0 {
      solver.add(b.w + -Double(s.width), .lessOrEqual, weight: Self.weight(v.hugging.x))
      solver.add(b.w + -Double(s.width), .greaterOrEqual, weight: Self.weight(v.resistance.x))
    }
    if s.height >= 0 {
      solver.add(b.h + -Double(s.height), .lessOrEqual, weight: Self.weight(v.hugging.y))
      solver.add(b.h + -Double(s.height), .greaterOrEqual, weight: Self.weight(v.resistance.y))
    }
  }
  mutating func fit(_ t: CGSize, _ h: UILayoutPriority, _ v: UILayoutPriority) {
    let b = boxes[ObjectIdentifier(root)]!
    solver.add(b.w + -Double(t.width), .equal, weight: Self.weight(h))
    solver.add(b.h + -Double(t.height), .equal, weight: Self.weight(v))
  }
  private func box(_ i: UILayoutItem) -> Box? {
    if let b = boxes[ObjectIdentifier(i)] { return b }
    guard let g = i as? UILayoutGuide, g.kind != .own, let o = g.owningView, let b = boxes[ObjectIdentifier(o)] else { return nil }
    return shrink(b, g.insets)
  }
  private func shrink(_ b: Box, _ i: UIEdgeInsets) -> Box {
    Box(x: b.x + Double(i.left), y: b.y + Double(i.top), w: b.w + -Double(i.left + i.right), h: b.h + -Double(i.top + i.bottom))
  }
  private func value(_ i: UILayoutItem, _ a: NSLayoutConstraint.Attribute) -> E? {
    guard var b = box(i) else { return nil }
    if a.rawValue >= NSLayoutConstraint.Attribute.leftMargin.rawValue, let v = i as? UIView { b = shrink(b, v.layoutMargins) }
    switch a {
    case .left, .leading, .leftMargin, .leadingMargin: return b.x
    case .right, .trailing, .rightMargin, .trailingMargin: return b.x + b.w
    case .top, .topMargin: return b.y
    case .bottom, .bottomMargin: return b.y + b.h
    case .width: return b.w
    case .height: return b.h
    case .centerX, .centerXWithinMargins: return b.x + b.w * 0.5
    case .centerY, .centerYWithinMargins: return b.y + b.h * 0.5
    case .firstBaseline, .lastBaseline:
      guard let l = i as? UILabel else { return b.y + b.h }
      // The text is centred in its label.
      let h = Double(l.sizeThatFits(CGSize(width: wraps[ObjectIdentifier(l)] ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).height)
      let edge = a == .firstBaseline ? Double(l.font.ascender) - h / 2 : h / 2 + Double(l.font.descender)
      return b.y + b.h * 0.5 + edge
    case .notAnAttribute: return nil
    }
  }
  mutating func solve() {
    var all = [NSLayoutConstraint]()
    func gather(_ v: UIView) { all += v.ownConstraints; for s in v.subviews { gather(s) } }
    gather(root)
    for c in all {
      guard let a = c.firstItem, let x = value(a, c.firstAttribute) else { continue }
      var e = x + -Double(c.constant)
      if let b = c.secondItem { guard let y = value(b, c.secondAttribute) else { continue }; e = e - y * Double(c.multiplier) }
      let r: LinearSolver.Relation = c.relation == .equal ? .equal : c.relation == .lessThanOrEqual ? .lessOrEqual : .greaterOrEqual
      if !solver.add(e, r, weight: Self.weight(c.priority)) {
        NSLog("Unable to satisfy a required constraint: %@ %@", String(describing: type(of: a)), String(describing: c.firstAttribute))
      }
    }
  }
  func wrap(_ w: inout [ObjectIdentifier: CGFloat]) -> Bool {
    for (v, b) in free { if let l = v as? UILabel, l.numberOfLines != 1 { w[ObjectIdentifier(v)] = CGFloat(solver.value(b.w)) } }
    return !w.isEmpty
  }
  var rootSize: CGSize {
    let b = boxes[ObjectIdentifier(root)]!
    return CGSize(width: solver.value(b.w), height: solver.value(b.h))
  }
  func apply() {
    func px(_ v: Double) -> CGFloat { (CGFloat(v) * ScreenInfo.scale).rounded() / ScreenInfo.scale }
    func rect(_ b: Box) -> CGRect {
      let x = px(solver.value(b.x)), y = px(solver.value(b.y))
      return CGRect(x: x, y: y, width: px(solver.value(b.x + b.w)) - x, height: px(solver.value(b.y + b.h)) - y)
    }
    for (v, b) in free {
      guard let up = v.superview, let p = boxes[ObjectIdentifier(up)] else { continue }
      let r = rect(b), o = rect(p), size = r.size
      if v.bounds.size != size { v.bounds = CGRect(origin: v.bounds.origin, size: size) }
      let c = CGPoint(
        x: r.minX - o.minX + up.bounds.minX + size.width * v.layer.anchorPoint.x,
        y: r.minY - o.minY + up.bounds.minY + size.height * v.layer.anchorPoint.y)
      if v.center != c { v.center = c }
    }
    for (g, b) in freeGuides { g.solved = rect(b) }
  }
}

// MARK: - Stack view

@preconcurrency @MainActor open class UIStackView: UIView {
  public enum Distribution: Int, Sendable { case fill, fillEqually, fillProportionally, equalSpacing, equalCentering }
  public enum Alignment: Int, Sendable {
    case fill, leading, firstBaseline, center, trailing, lastBaseline
    public static let top = Alignment.leading, bottom = Alignment.trailing
  }
  public static let spacingUseDefault = CGFloat.greatestFiniteMagnitude
  public static let spacingUseSystem: CGFloat = 8
  public private(set) var arrangedSubviews = [UIView]()
  open var axis = NSLayoutConstraint.Axis.horizontal { didSet { arrangementChanged() } }
  open var distribution = Distribution.fill { didSet { arrangementChanged() } }
  open var alignment = Alignment.fill { didSet { arrangementChanged() } }
  open var spacing: CGFloat = 0 { didSet { arrangementChanged() } }
  open var isLayoutMarginsRelativeArrangement = false { didSet { arrangementChanged() } }
  private var gaps = [ObjectIdentifier: CGFloat]()

  public override init(frame: CGRect) { super.init(frame: frame) }
  public required init?(coder: NSCoder) { super.init(coder: coder) }
  public convenience init(arrangedSubviews views: [UIView]) {
    self.init(frame: .zero)
    for v in views { addArrangedSubview(v) }
  }
  open func addArrangedSubview(_ v: UIView) { insertArrangedSubview(v, at: arrangedSubviews.count) }
  open func insertArrangedSubview(_ v: UIView, at index: Int) {
    arrangedSubviews.removeAll { $0 === v }
    arrangedSubviews.insert(v, at: min(index, arrangedSubviews.count))
    if v.superview !== self { addSubview(v) }
    arrangementChanged()
  }
  open func removeArrangedSubview(_ v: UIView) {
    arrangedSubviews.removeAll { $0 === v }
    arrangementChanged()
  }
  open override func willRemoveSubview(_ v: UIView) { removeArrangedSubview(v) }
  open func setCustomSpacing(_ s: CGFloat, after v: UIView) {
    gaps[ObjectIdentifier(v)] = s == Self.spacingUseDefault ? nil : s
    arrangementChanged()
  }
  open func customSpacing(after v: UIView) -> CGFloat { gaps[ObjectIdentifier(v)] ?? Self.spacingUseDefault }
  func arrangementChanged() {
    setNeedsLayout()
    invalidateIntrinsicContentSize()
  }

  private var shown: [UIView] { arrangedSubviews.filter { !$0.isHidden } }
  private var inset: UIEdgeInsets { isLayoutMarginsRelativeArrangement ? layoutMargins : .zero }
  private func along(_ s: CGSize) -> CGFloat { axis == .horizontal ? s.width : s.height }
  private func across(_ s: CGSize) -> CGFloat { axis == .horizontal ? s.height : s.width }
  private func natural(_ v: UIView, across limit: CGFloat?) -> CGSize {
    if v.ownConstraints.isEmpty, v.subviews.allSatisfy({ $0.ownConstraints.isEmpty }) || v is UIStackView {
      var s = v.intrinsicContentSize
      if let l = v as? UILabel, l.numberOfLines != 1, axis == .vertical, let limit {
        s = l.sizeThatFits(CGSize(width: limit, height: .greatestFiniteMagnitude))
      }
      return CGSize(width: max(0, s.width), height: max(0, s.height))
    }
    return v.systemLayoutSizeFitting(.zero)
  }
  private func gap(_ v: UIView) -> CGFloat { gaps[ObjectIdentifier(v)] ?? spacing }

  open override var intrinsicContentSize: CGSize {
    let v = shown
    guard !v.isEmpty else { return CGSize(width: -1, height: -1) }
    let sizes = v.map { natural($0, across: nil) }, between = v.dropLast().reduce(0) { $0 + gap($1) }
    let total = distribution == .fillEqually ? (sizes.map(along).max() ?? 0) * CGFloat(v.count) : sizes.reduce(0) { $0 + along($1) }
    let long = total + between, wide = sizes.map(across).max() ?? 0, i = inset
    return axis == .horizontal
      ? CGSize(width: long + i.left + i.right, height: wide + i.top + i.bottom)
      : CGSize(width: wide + i.left + i.right, height: long + i.top + i.bottom)
  }
  open override func sizeThatFits(_ size: CGSize) -> CGSize {
    let s = intrinsicContentSize
    return CGSize(width: max(0, s.width), height: max(0, s.height))
  }
  open override func layoutSubviews() {
    super.layoutSubviews()
    let v = shown, area = bounds.inset(by: inset)
    guard !v.isEmpty else { return }
    let room = along(area.size), wide = across(area.size)
    let sizes = v.map { natural($0, across: wide) }
    var lengths = sizes.map(along), spaces = v.dropLast().map(gap)
    let between = spaces.reduce(0, +), total = lengths.reduce(0, +), n = CGFloat(v.count)
    switch distribution {
    case .fillEqually: lengths = lengths.map { _ in max(0, (room - between) / n) }
    case .fillProportionally:
      if total > 0 { lengths = lengths.map { max(0, $0 * (room - between) / total) } } else { lengths = lengths.map { _ in max(0, (room - between) / n) } }
    case .fill:
      let d = room - between - total
      // The one that clings least to its size gives way first, and a later one shrinks before an earlier.
      func rank(_ x: UIView) -> Float { let p = d > 0 ? x.hugging : x.resistance; return axis == .horizontal ? p.x.rawValue : p.y.rawValue }
      var left = d
      for i in v.indices.sorted(by: { (rank(v[$0]), d > 0 ? 0 : -$0) < (rank(v[$1]), d > 0 ? 0 : -$1) }) where left != 0 {
        let take = max(-lengths[i], left)
        lengths[i] += take
        left -= take
      }
    case .equalSpacing:
      if v.count > 1, room - total > between { spaces = spaces.map { _ in (room - total) / (n - 1) } }
    case .equalCentering:
      if v.count > 1 {
        let step = (room - lengths.first! / 2 - lengths.last! / 2) / (n - 1)
        spaces = (0..<v.count - 1).map { max(spacing, step - lengths[$0] / 2 - lengths[$0 + 1] / 2) }
      }
    }
    var at = axis == .horizontal ? area.minX : area.minY
    let start = axis == .horizontal ? area.minY : area.minX
    let line = v.map { ($0 as? UILabel)?.font.ascender ?? 0 }.max() ?? 0
    for (i, x) in v.enumerated() {
      let w = alignment == .fill ? wide : min(wide, across(sizes[i]))
      var o = start
      switch alignment {
      case .center: o += (wide - w) / 2
      case .trailing: o += wide - w
      case .firstBaseline: if let l = x as? UILabel { o += line - l.font.ascender }
      case .lastBaseline: o += wide - w
      default: break
      }
      let r = axis == .horizontal ? CGRect(x: at, y: o, width: lengths[i], height: w) : CGRect(x: o, y: at, width: w, height: lengths[i])
      x.bounds.size = r.size
      x.center = CGPoint(x: r.midX, y: r.midY)
      at += lengths[i] + (i < spaces.count ? spaces[i] : 0)
    }
  }
}
