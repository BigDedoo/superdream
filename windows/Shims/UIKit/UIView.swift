import Foundation

public protocol UICoordinateSpace: AnyObject {}
@preconcurrency @MainActor public protocol UIInteraction: AnyObject {
  var view: UIView? { get }
  func willMove(to view: UIView?)
  func didMove(to view: UIView?)
}

@preconcurrency @MainActor open class UIView: UIResponder, LazyLayerDrawing, UICoordinateSpace, Identifiable {
  public enum ContentMode: Int, Sendable {
    case scaleToFill, scaleAspectFit, scaleAspectFill, redraw, center, top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight
    var gravity: CALayerContentsGravity {
      switch self {
      case .scaleToFill, .redraw: .resize
      case .scaleAspectFit: .resizeAspect
      case .scaleAspectFill: .resizeAspectFill
      // Layers name their edges as if y grew upwards.
      case .center: .center
      case .top: .bottom
      case .bottom: .top
      case .left: .left
      case .right: .right
      case .topLeft: .bottomLeft
      case .topRight: .bottomRight
      case .bottomLeft: .topLeft
      case .bottomRight: .topRight
      }
    }
  }
  public struct AutoresizingMask: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let flexibleLeftMargin = Self(rawValue: 1)
    public static let flexibleWidth = Self(rawValue: 2)
    public static let flexibleRightMargin = Self(rawValue: 4)
    public static let flexibleTopMargin = Self(rawValue: 8)
    public static let flexibleHeight = Self(rawValue: 16)
    public static let flexibleBottomMargin = Self(rawValue: 32)
  }
  public enum TintAdjustmentMode: Int, Sendable { case automatic, normal, dimmed }

  open class var layerClass: AnyClass { CALayer.self }
  public let layer: CALayer
  public private(set) weak var superview: UIView?
  public private(set) var subviews = [UIView]()
  weak var controller: UIViewController?

  // Auto Layout, kept in Constraints.swift
  var ownConstraints = [NSLayoutConstraint]()
  var guides = [UILayoutGuide]()
  var hugging = (x: UILayoutPriority.defaultLow, y: UILayoutPriority.defaultLow)
  var resistance = (x: UILayoutPriority.defaultHigh, y: UILayoutPriority.defaultHigh)
  public var translatesAutoresizingMaskIntoConstraints = true { didSet { layoutRoot?.setNeedsLayout() } }
  private var safeGuide: UILayoutGuide?, marginGuide: UILayoutGuide?

  // MARK: Making one

  public init(frame: CGRect) {
    layer = (type(of: self).layerClass as! CALayer.Type).init()
    super.init()
    prepare(frame)
  }
  public required init?(coder: NSCoder) {
    layer = (type(of: self).layerClass as! CALayer.Type).init()
    super.init()
    prepare(.zero)
  }
  public convenience override init() { self.init(frame: .zero) }
  private func prepare(_ frame: CGRect) {
    layer.contentsScale = ScreenInfo.scale
    layer.delegate = self
    layer.isOpaque = true
    lastSize = .zero
    if frame != .zero {
      UIView.performWithoutAnimation { layer.frame = frame }
      lastSize = layer.bounds.size
    }
    layer.setNeedsDisplay()
  }

  // MARK: Geometry

  private var lastSize = CGSize.zero
  private func resized() {
    let old = lastSize, new = layer.bounds.size
    guard old != new else { return }
    lastSize = new
    if autoresizesSubviews { for v in subviews where v.autoresizingMask != [] && v.translatesAutoresizingMaskIntoConstraints { v.autoresize(old, new) } }
    if contentMode == .redraw { setNeedsDisplay() }
  }
  open var frame: CGRect {
    get { layer.frame }
    set { layer.frame = newValue; resized() }
  }
  open var bounds: CGRect {
    get { layer.bounds }
    set { layer.bounds = newValue; resized() }
  }
  open var center: CGPoint { get { layer.position } set { layer.position = newValue } }
  open var transform: CGAffineTransform { get { layer.affineTransform() } set { layer.setAffineTransform(newValue) } }
  open var transform3D: CATransform3D { get { layer.transform } set { layer.transform = newValue } }
  public var anchorPoint: CGPoint { get { layer.anchorPoint } set { layer.anchorPoint = newValue } }
  open var contentScaleFactor: CGFloat {
    get { layer.contentsScale }
    set {
      if !adopting { ownScale = newValue != ScreenInfo.scale }
      guard newValue != layer.contentsScale else { return }
      layer.contentsScale = newValue
      setNeedsDisplay()
    }
  }
  /// Set once the program chooses a scale other than the display's.
  private var ownScale = false
  private var adopting = false
  /// Moves a tree to a display with another scale.
  func adoptScale(_ s: CGFloat) {
    if !ownScale {
      adopting = true
      contentScaleFactor = s
      adopting = false
    }
    for v in subviews { v.adoptScale(s) }
  }
  public var autoresizesSubviews = true
  open var autoresizingMask = AutoresizingMask()
  private func autoresize(_ old: CGSize, _ new: CGSize) {
    /// Shares a change among the flexible parts, in proportion to their sizes.
    func solve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ fa: Bool, _ fb: Bool, _ fc: Bool) -> (CGFloat, CGFloat) {
      guard fa || fb || fc else { return (a, b) }
      let flexible = (fa ? a : 0) + (fb ? b : 0) + (fc ? c : 0), n = CGFloat((fa ? 1 : 0) + (fb ? 1 : 0) + (fc ? 1 : 0))
      func part(_ v: CGFloat, _ f: Bool) -> CGFloat { f ? v + (abs(flexible) > 1e-6 ? d * v / flexible : d / n) : v }
      return (part(a, fa), max(0, part(b, fb)))
    }
    let f = frame, m = autoresizingMask
    let (x, w) = solve(f.minX, f.width, old.width - f.maxX, new.width - old.width, m.contains(.flexibleLeftMargin), m.contains(.flexibleWidth), m.contains(.flexibleRightMargin))
    let (y, h) = solve(f.minY, f.height, old.height - f.maxY, new.height - old.height, m.contains(.flexibleTopMargin), m.contains(.flexibleHeight), m.contains(.flexibleBottomMargin))
    if m.contains(.flexibleWidth) || m.contains(.flexibleHeight) {
      frame = CGRect(x: x, y: y, width: w, height: h)
    } else {
      center = CGPoint(x: center.x + x - f.minX, y: center.y + y - f.minY)
    }
  }

  open func convert(_ p: CGPoint, to view: UIView?) -> CGPoint { layer.convert(p, to: target(view)) }
  open func convert(_ p: CGPoint, from view: UIView?) -> CGPoint { layer.convert(p, from: target(view)) }
  open func convert(_ r: CGRect, to view: UIView?) -> CGRect { layer.convert(r, to: target(view)) }
  open func convert(_ r: CGRect, from view: UIView?) -> CGRect { layer.convert(r, from: target(view)) }
  private func target(_ view: UIView?) -> CALayer? { (view ?? window)?.layer }

  open func sizeThatFits(_ size: CGSize) -> CGSize { bounds.size }
  open func sizeToFit() {
    let s = sizeThatFits(bounds.size)
    bounds = CGRect(origin: bounds.origin, size: s)
  }
  public static let noIntrinsicMetric: CGFloat = -1
  open var intrinsicContentSize: CGSize { CGSize(width: -1, height: -1) }
  open var alignmentRectInsets: UIEdgeInsets { .zero }

  // MARK: Look

  open var backgroundColor: UIColor? { didSet { layer.backgroundColor = backgroundColor?.cgColor } }
  open var alpha: CGFloat { get { CGFloat(layer.opacity) } set { layer.opacity = Float(min(1, max(0, newValue))) } }
  open var isHidden: Bool {
    get { layer.isHidden }
    set {
      guard newValue != layer.isHidden else { return }
      layer.isHidden = newValue
      (superview as? UIStackView)?.arrangementChanged()
    }
  }
  open var isOpaque: Bool { get { layer.isOpaque } set { layer.isOpaque = newValue } }
  open var clipsToBounds: Bool { get { layer.masksToBounds } set { layer.masksToBounds = newValue } }
  open var clearsContextBeforeDrawing = true
  open var contentMode = ContentMode.scaleToFill {
    didSet {
      layer.contentsGravity = contentMode.gravity
      if contentMode != oldValue { setNeedsDisplay() }
    }
  }
  open var mask: UIView? {
    didSet {
      layer.mask = mask?.layer
    }
  }
  private var ownTint: UIColor?
  open var tintColor: UIColor! {
    get { ownTint ?? superview?.tintColor ?? .systemBlue }
    set { ownTint = newValue; tintChanged() }
  }
  open var tintAdjustmentMode = TintAdjustmentMode.automatic
  private func tintChanged() {
    tintColorDidChange()
    for v in subviews where v.ownTint == nil { v.tintChanged() }
  }
  open func tintColorDidChange() {}
  public var tag = 0
  open func viewWithTag(_ tag: Int) -> UIView? {
    if self.tag == tag { return self }
    for v in subviews { if let f = v.viewWithTag(tag) { return f } }
    return nil
  }

  // MARK: Drawing

  open func draw(_ rect: CGRect) {}
  open func setNeedsDisplay() { layer.setNeedsDisplay() }
  open func setNeedsDisplay(_ rect: CGRect) { layer.setNeedsDisplay() }
  public func drawLayer(_ layer: CALayer, lazily context: LazyLayerContext) {
    guard layer === self.layer else { return }
    let stack = ContextStack.current
    stack.entries.append(.lazy(context))
    draw(bounds)
    _ = stack.entries.popLast()
  }
  @discardableResult
  open func drawHierarchy(in rect: CGRect, afterScreenUpdates afterUpdates: Bool) -> Bool {
    guard let c = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return false }
    c.saveGState()
    c.translateBy(x: rect.minX, y: rect.minY)
    c.scaleBy(x: rect.width / bounds.width, y: rect.height / bounds.height)
    c.translateBy(x: -bounds.minX, y: -bounds.minY)
    layer.render(in: c)
    c.restoreGState()
    return true
  }
  open func snapshotView(afterScreenUpdates afterUpdates: Bool) -> UIView? {
    let v = UIView(frame: CGRect(origin: .zero, size: bounds.size)), picture = layer._snapshot(afterUpdates: afterUpdates)
    picture.frame = v.bounds
    v.layer.addSublayer(picture)
    v.isUserInteractionEnabled = false
    return v
  }

  // MARK: Tree

  open var window: UIWindow? { superview?.window }
  open override var next: UIResponder? { controller ?? superview }
  public func isDescendant(of view: UIView) -> Bool {
    var v: UIView? = self
    while let u = v {
      if u === view { return true }
      v = u.superview
    }
    return false
  }
  open func addSubview(_ view: UIView) { adopt(view, at: nil) }
  open func insertSubview(_ view: UIView, at index: Int) { adopt(view, at: index) }
  open func insertSubview(_ view: UIView, belowSubview sibling: UIView) {
    guard view !== sibling else { return }
    let here = view.superview === self ? subviews.filter { $0 !== view } : subviews
    adopt(view, at: here.firstIndex { $0 === sibling })
  }
  open func insertSubview(_ view: UIView, aboveSubview sibling: UIView) {
    guard view !== sibling else { return }
    let here = view.superview === self ? subviews.filter { $0 !== view } : subviews
    adopt(view, at: here.firstIndex { $0 === sibling }.map { $0 + 1 })
  }
  open func exchangeSubview(at a: Int, withSubviewAt b: Int) {
    guard a != b else { return }
    let lo = subviews[min(a, b)], hi = subviews[max(a, b)]
    adopt(hi, at: min(a, b))
    adopt(lo, at: max(a, b))
  }
  open func bringSubviewToFront(_ view: UIView) { if view.superview === self, subviews.last !== view { adopt(view, at: nil) } }
  open func sendSubviewToBack(_ view: UIView) { if view.superview === self { adopt(view, at: 0) } }
  private func adopt(_ view: UIView, at index: Int?) {
    precondition(view !== self && !isDescendant(of: view), "A view cannot hold itself")
    if view.superview === self {
      subviews.removeAll { $0 === view }
      place(view, index)
      setNeedsLayout()
      return
    }
    let was = view.window, now = window
    view.willMove(toSuperview: self)
    if was !== now { view.announceWindow(now, will: true) }
    if let old = view.superview {
      old.willRemoveSubview(view)
      old.subviews.removeAll { $0 === view }
      old.dropConstraints(touching: view)
      old.setNeedsLayout()
    }
    place(view, index)
    view.superview = self
    if now != nil, was == nil { view.adoptScale(ScreenInfo.scale) }
    if was !== now { view.announceWindow(now, will: false) }
    view.didMoveToSuperview()
    if view.ownTint == nil { view.tintChanged() }
    didAddSubview(view)
    setNeedsLayout()
  }
  private func place(_ view: UIView, _ index: Int?) {
    if let index, index < subviews.count {
      let i = max(0, index)
      layer.insertSublayer(view.layer, below: subviews[i].layer)
      subviews.insert(view, at: i)
    } else {
      layer.addSublayer(view.layer)
      subviews.append(view)
    }
  }
  open func removeFromSuperview() {
    guard let old = superview else { return }
    let was = window
    willMove(toSuperview: nil)
    if was != nil { announceWindow(nil, will: true) }
    old.willRemoveSubview(self)
    old.subviews.removeAll { $0 === self }
    old.dropConstraints(touching: self)
    layer.removeFromSuperlayer()
    superview = nil
    if was != nil { announceWindow(nil, will: false) }
    didMoveToSuperview()
    old.setNeedsLayout()
  }
  private func announceWindow(_ w: UIWindow?, will: Bool) {
    if will {
      willMove(toWindow: w)
      if w == nil {
        if isFirstResponder { resignFirstResponder() }
        window?.forget(self)
      }
    } else {
      didMoveToWindow()
      checkSafeArea()
    }
    for v in subviews { v.announceWindow(w, will: will) }
  }
  open func willMove(toSuperview newSuperview: UIView?) {}
  open func didMoveToSuperview() {}
  open func willMove(toWindow newWindow: UIWindow?) {}
  open func didMoveToWindow() {}
  open func didAddSubview(_ subview: UIView) {}
  open func willRemoveSubview(_ subview: UIView) {}

  // MARK: Layout

  open func setNeedsLayout() { layer.setNeedsLayout() }
  open func layoutIfNeeded() { layer.layoutIfNeeded() }
  open func layoutSubviews() {}
  public func layoutSublayers(of layer: CALayer) {
    guard layer === self.layer else { return }
    resized()
    checkSafeArea()
    controller?.viewWillLayoutSubviews()
    solveConstraints()
    layoutSubviews()
    controller?.viewDidLayoutSubviews()
  }
  open func updateConstraints() {}
  open func setNeedsUpdateConstraints() { setNeedsLayout() }
  open func updateConstraintsIfNeeded() {}
  open class var requiresConstraintBasedLayout: Bool { false }
  open func invalidateIntrinsicContentSize() {
    layoutRoot?.setNeedsLayout()
    (superview as? UIStackView)?.arrangementChanged()
  }

  var extraSafeArea: UIEdgeInsets { controller?.additionalSafeAreaInsets ?? .zero }
  open var safeAreaInsets: UIEdgeInsets {
    guard let up = superview else { return .zero }
    let p = up.safeAreaInsets, b = up.bounds, f = frame, e = extraSafeArea
    return UIEdgeInsets(
      top: max(0, p.top - (f.minY - b.minY)) + e.top, left: max(0, p.left - (f.minX - b.minX)) + e.left,
      bottom: max(0, p.bottom - (b.maxY - f.maxY)) + e.bottom, right: max(0, p.right - (b.maxX - f.maxX)) + e.right)
  }
  private var knownSafeArea = UIEdgeInsets.zero
  func checkSafeArea() {
    let now = safeAreaInsets
    guard now != knownSafeArea else { return }
    knownSafeArea = now
    safeAreaInsetsDidChange()
    controller?.viewSafeAreaInsetsDidChange()
  }
  func safeAreaMayHaveChanged() {
    setNeedsLayout()
    for v in subviews { v.safeAreaMayHaveChanged() }
  }
  open func safeAreaInsetsDidChange() {}
  public var insetsLayoutMarginsFromSafeArea = true
  public var preservesSuperviewLayoutMargins = false
  private var margins = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
  open var layoutMargins: UIEdgeInsets {
    get {
      guard insetsLayoutMarginsFromSafeArea else { return margins }
      let s = safeAreaInsets
      return UIEdgeInsets(top: margins.top + s.top, left: margins.left + s.left, bottom: margins.bottom + s.bottom, right: margins.right + s.right)
    }
    set { margins = newValue; layoutMarginsDidChange(); setNeedsLayout() }
  }
  open var directionalLayoutMargins: NSDirectionalEdgeInsets {
    get { let m = layoutMargins; return NSDirectionalEdgeInsets(top: m.top, leading: m.left, bottom: m.bottom, trailing: m.right) }
    set { layoutMargins = newValue.plain }
  }
  open func layoutMarginsDidChange() {}
  public var safeAreaLayoutGuide: UILayoutGuide {
    if let g = safeGuide { return g }
    let g = UILayoutGuide(.safeArea, self)
    safeGuide = g
    return g
  }
  public var layoutMarginsGuide: UILayoutGuide {
    if let g = marginGuide { return g }
    let g = UILayoutGuide(.margins, self)
    marginGuide = g
    return g
  }
  public var readableContentGuide: UILayoutGuide { layoutMarginsGuide }

  // MARK: Touches

  open var isUserInteractionEnabled = true
  open var isMultipleTouchEnabled = false
  open var isExclusiveTouch = false
  open func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.contains(point) }
  open func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard isUserInteractionEnabled, !isHidden, alpha >= 0.01, self.point(inside: point, with: event) else { return nil }
    for v in subviews.reversed() { if let hit = v.hitTest(v.convert(point, from: self), with: event) { return hit } }
    return self
  }
  open private(set) var gestureRecognizers: [UIGestureRecognizer]?
  open func addGestureRecognizer(_ g: UIGestureRecognizer) {
    g.view?.removeGestureRecognizer(g)
    g.view = self
    gestureRecognizers = (gestureRecognizers ?? []) + [g]
  }
  open func removeGestureRecognizer(_ g: UIGestureRecognizer) {
    guard g.view === self else { return }
    if !g.touches.isEmpty { g.abandon() }
    g.view = nil
    gestureRecognizers?.removeAll { $0 === g }
  }
  open func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { true }
  public private(set) var interactions = [UIInteraction]()
  open func addInteraction(_ i: UIInteraction) {
    i.willMove(to: self)
    interactions.append(i)
    i.didMove(to: self)
  }
  open func removeInteraction(_ i: UIInteraction) {
    i.willMove(to: nil)
    interactions.removeAll { $0 === i }
    i.didMove(to: nil)
  }
  /// Parts of the screen that hardware covers or splits. A PC window has none.
  public func reservedRegions(kind: UIReservedRegion.Kind) -> [UIReservedRegion] { [] }

  open override var accessibilityFrame: CGRect {
    get { storedFrame ?? convert(bounds, to: nil) }
    set { storedFrame = newValue }
  }

  // MARK: Traits

  open var traitCollection: UITraitCollection { UITraitCollection.current }
  open var overrideUserInterfaceStyle = UIUserInterfaceStyle.unspecified
  open func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {}
  private var traitObservers = [(id: ObjectIdentifier, call: (UIView, UITraitCollection) -> Void)]()
  @discardableResult
  public func registerForTraitChanges<T: UIView>(
    _ traits: [any UITraitDefinition.Type], handler: @escaping (T, UITraitCollection) -> Void
  ) -> UITraitChangeRegistration {
    let token = UITraitChangeRegistration()
    traitObservers.append((ObjectIdentifier(token), { v, t in if let v = v as? T { handler(v, t) } }))
    return token
  }
  @discardableResult
  public func registerForTraitChanges(_ traits: [any UITraitDefinition.Type], action: Selector) -> UITraitChangeRegistration {
    registerForTraitChanges(traits) { (v: UIView, _) in action.action(v, v) }
  }
  public func unregisterForTraitChanges(_ r: UITraitChangeRegistration) { traitObservers.removeAll { $0.id == ObjectIdentifier(r) } }
  func traitsChanged(_ old: UITraitCollection) {
    layer.backgroundColor = backgroundColor?.cgColor
    traitCollectionDidChange(old)
    controller?.traitCollectionDidChange(old)
    for o in traitObservers { o.call(self, old) }
    for v in subviews { v.traitsChanged(old) }
  }

  // MARK: Actions for the layer

  public func action(for layer: CALayer, forKey event: String) -> CAAction? {
    guard let block = AnimationBlock.current, UIView.areAnimationsEnabled, window != nil || layer.superlayer != nil else { return NSNull() }
    return block.action(for: layer, event) ?? NSNull()
  }
}

public struct UIReservedRegion: Sendable {
  public enum Kind: Sendable { case division, camera }
  public let frame: CGRect
}
@preconcurrency @MainActor public final class UIHingeInteraction: UIInteraction {
  public private(set) weak var view: UIView?
  public struct Update: Sendable {}
  /// Never called, for no PC folds.
  public init(_ changed: @escaping (UIHingeInteraction, Update) -> Void) {}
  public func willMove(to view: UIView?) {}
  public func didMove(to view: UIView?) { self.view = view }
}

