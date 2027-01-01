import Foundation

@preconcurrency @MainActor public protocol UIScrollViewDelegate: AnyObject {
  func scrollViewDidScroll(_ scrollView: UIScrollView)
  func scrollViewWillBeginDragging(_ scrollView: UIScrollView)
  func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>)
  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool)
  func scrollViewWillBeginDecelerating(_ scrollView: UIScrollView)
  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView)
  func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView)
  func viewForZooming(in scrollView: UIScrollView) -> UIView?
  func scrollViewDidZoom(_ scrollView: UIScrollView)
  func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool
}
extension UIScrollViewDelegate {
  public func scrollViewDidScroll(_ scrollView: UIScrollView) {}
  public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {}
  public func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {}
  public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {}
  public func scrollViewWillBeginDecelerating(_ scrollView: UIScrollView) {}
  public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {}
  public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {}
  public func viewForZooming(in scrollView: UIScrollView) -> UIView? { nil }
  public func scrollViewDidZoom(_ scrollView: UIScrollView) {}
  public func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool { true }
}

@preconcurrency @MainActor open class UIScrollView: UIView {
  public enum IndicatorStyle: Int, Sendable { case `default`, black, white }
  public enum ContentInsetAdjustmentBehavior: Int, Sendable { case automatic, scrollableAxes, never, always }
  public enum KeyboardDismissMode: Int, Sendable { case none, onDrag, interactive }
  public struct DecelerationRate: RawRepresentable, Hashable, Sendable {
    public let rawValue: CGFloat
    public init(rawValue: CGFloat) { self.rawValue = rawValue }
    public static let normal = Self(rawValue: 0.998)
    public static let fast = Self(rawValue: 0.99)
  }

  open weak var delegate: UIScrollViewDelegate?
  open var contentSize = CGSize.zero { didSet { if contentSize != oldValue { extentChanged() } } }
  open var contentInset = UIEdgeInsets.zero { didSet { insetChanged(oldValue) } }
  open var contentInsetAdjustmentBehavior = ContentInsetAdjustmentBehavior.automatic { didSet { extentChanged() } }
  open var bounces = true
  open var alwaysBounceVertical = false
  open var alwaysBounceHorizontal = false
  open var isPagingEnabled = false
  open var isScrollEnabled = true { didSet { panGestureRecognizer.isEnabled = isScrollEnabled } }
  open var isDirectionalLockEnabled = false
  open var showsVerticalScrollIndicator = true
  open var showsHorizontalScrollIndicator = true
  open var indicatorStyle = IndicatorStyle.default
  open var verticalScrollIndicatorInsets = UIEdgeInsets.zero
  open var horizontalScrollIndicatorInsets = UIEdgeInsets.zero
  open var scrollIndicatorInsets: UIEdgeInsets {
    get { verticalScrollIndicatorInsets }
    set { (verticalScrollIndicatorInsets, horizontalScrollIndicatorInsets) = (newValue, newValue) }
  }
  open var automaticallyAdjustsScrollIndicatorInsets = true
  open var decelerationRate = DecelerationRate.normal
  open var delaysContentTouches = true
  open var canCancelContentTouches = true
  open var scrollsToTop = true
  open var keyboardDismissMode = KeyboardDismissMode.none
  open var minimumZoomScale: CGFloat = 1
  open var maximumZoomScale: CGFloat = 1
  open var bouncesZoom = true
  public let panGestureRecognizer = UIPanGestureRecognizer()
  public private(set) var isTracking = false
  public private(set) var isDragging = false
  public private(set) var isDecelerating = false

  private var motion: FrameTicker.Token?
  private var animating = false
  private var grab = CGPoint.zero
  private let bars = (x: CALayer(), y: CALayer())
  private var barsShown = false, lastScroll = 0.0, barTimer: FrameTicker.Token?

  public override init(frame: CGRect) { super.init(frame: frame); build() }
  public required init?(coder: NSCoder) { super.init(coder: coder); build() }
  private func build() {
    clipsToBounds = true
    for b in [bars.x, bars.y] {
      b.opacity = 0
      b.cornerRadius = 1.5
      b.zPosition = 1e6
    }
    panGestureRecognizer.addTarget(self, action: Selector(action: { me, _ in MainActor.assumeIsolated { (me as! UIScrollView).panned() } }))
    panGestureRecognizer.wants = { [weak self] d in self?.goes(d) ?? false }
    addGestureRecognizer(panGestureRecognizer)
  }

  // MARK: Extent

  open var adjustedContentInset: UIEdgeInsets {
    let s: UIEdgeInsets
    switch contentInsetAdjustmentBehavior {
    case .never: return contentInset
    case .always: s = safeAreaInsets
    default:
      let a = safeAreaInsets
      let tall = contentSize.height > bounds.height || alwaysBounceVertical, wide = contentSize.width > bounds.width || alwaysBounceHorizontal
      s = UIEdgeInsets(top: tall ? a.top : 0, left: wide ? a.left : 0, bottom: tall ? a.bottom : 0, right: wide ? a.right : 0)
    }
    return UIEdgeInsets(
      top: contentInset.top + s.top, left: contentInset.left + s.left, bottom: contentInset.bottom + s.bottom, right: contentInset.right + s.right)
  }
  private var limits: (low: CGPoint, high: CGPoint) {
    let i = adjustedContentInset, low = CGPoint(x: -i.left, y: -i.top)
    return (low, CGPoint(x: max(low.x, contentSize.width + i.right - bounds.width), y: max(low.y, contentSize.height + i.bottom - bounds.height)))
  }
  private func clamp(_ p: CGPoint) -> CGPoint {
    let (a, b) = limits
    return CGPoint(x: min(b.x, max(a.x, p.x)), y: min(b.y, max(a.y, p.y)))
  }
  private var movable: (x: Bool, y: Bool) {
    let (a, b) = limits
    return (b.x > a.x + 0.5 || bounces && alwaysBounceHorizontal, b.y > a.y + 0.5 || bounces && alwaysBounceVertical)
  }
  private func goes(_ d: CGPoint) -> Bool {
    let m = movable
    return m.x && m.y || (abs(d.x) > abs(d.y) ? m.x : m.y)
  }
  private func extentChanged() {
    if !isDragging, motion == nil {
      let c = clamp(contentOffset)
      // An offset that the program chose outside the limits is its own affair, except when the content shrank.
      if c != contentOffset, contentSize != .zero, contentOffset.x > c.x || contentOffset.y > c.y { contentOffset = c }
    }
  }
  private func insetChanged(_ old: UIEdgeInsets) {
    guard contentInset != old, !isDragging, motion == nil else { return }
    var o = contentOffset
    if o.y == -old.top { o.y = -contentInset.top }
    if o.x == -old.left { o.x = -contentInset.left }
    contentOffset = o
  }

  // MARK: Offset

  open var contentOffset: CGPoint {
    get { super.bounds.origin }
    set {
      if motion != nil, !stepping { halt() }
      shift(newValue)
    }
  }
  private var stepping = false
  private func shift(_ p: CGPoint) {
    guard p != super.bounds.origin else { return }
    super.bounds.origin = p
    moved()
  }
  private func moved() {
    setNeedsLayout()
    delegate?.scrollViewDidScroll(self)
    lastScroll = CACurrentMediaTime()
    if isDragging || isDecelerating { showBars() } else if barsShown { placeBars() }
  }
  open override var bounds: CGRect {
    get { super.bounds }
    set {
      let was = super.bounds.origin
      super.bounds = newValue
      if newValue.origin != was { moved() }
    }
  }
  open func setContentOffset(_ p: CGPoint, animated: Bool) {
    halt()
    guard animated, window != nil, p != contentOffset else { contentOffset = p; return }
    let from = contentOffset, t0 = CACurrentMediaTime(), curve = CAMediaTimingFunction(name: .easeInEaseOut)
    animating = true
    run { me, now in
      let t = min(1, (now - t0) / 0.3), k = CGFloat(curve._solve(t))
      me.shift(t >= 1 ? p : CGPoint(x: from.x + (p.x - from.x) * k, y: from.y + (p.y - from.y) * k))
      guard t >= 1 else { return true }
      me.animating = false
      me.motion = nil
      me.delegate?.scrollViewDidEndScrollingAnimation(me)
      return false
    }
  }
  open func scrollRectToVisible(_ r: CGRect, animated: Bool) {
    let i = adjustedContentInset, v = bounds.inset(by: i)
    var o = contentOffset
    let r = r.intersection(CGRect(origin: .zero, size: contentSize))
    guard !r.isNull else { return }
    if r.minX < v.minX || r.width > v.width { o.x += r.minX - v.minX } else if r.maxX > v.maxX { o.x += r.maxX - v.maxX }
    if r.minY < v.minY || r.height > v.height { o.y += r.minY - v.minY } else if r.maxY > v.maxY { o.y += r.maxY - v.maxY }
    o = clamp(o)
    if o != contentOffset { setContentOffset(o, animated: animated) }
  }
  private func run(_ step: @escaping (UIScrollView, Double) -> Bool) {
    motion = FrameTicker.add { [weak self] now in
      guard let self else { return }
      stepping = true
      let more = step(self, now)
      stepping = false
      if !more, !isDecelerating, !animating { motion = nil }
    }
  }
  private func halt() {
    motion = nil
    animating = false
    if isDecelerating {
      isDecelerating = false
      delegate?.scrollViewDidEndDecelerating(self)
    }
  }

  // MARK: Dragging

  /// Whether a finger may still be taken from a view inside once it has pressed there.
  open func touchesShouldCancel(in view: UIView) -> Bool { !(view is UIControl) }
  open func touchesShouldBegin(_ touches: Set<UITouch>, with event: UIEvent?, in view: UIView) -> Bool { true }
  open override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    guard g === panGestureRecognizer else { return super.gestureRecognizerShouldBegin(g) }
    for t in g.touches { if t.delivered, let v = t.view, v !== self { return canCancelContentTouches && touchesShouldCancel(in: v) } }
    return true
  }
  func fingerLanded() {
    isTracking = true
    // A press stops the page under the finger.
    if isDecelerating || animating { halt() }
  }
  func fingerLifted() {
    guard isTracking else { return }
    isTracking = false
    if !isDragging, motion == nil { settle(.zero) }
  }
  private static func rubber(_ over: CGFloat, _ size: CGFloat) -> CGFloat { size <= 0 ? 0 : (1 - 1 / (over * 0.55 / size + 1)) * size }
  private func stretch(_ p: CGPoint) -> CGPoint {
    let c = clamp(p), m = movable
    guard bounces else { return c }
    func one(_ v: CGFloat, _ c: CGFloat, _ size: CGFloat, _ ok: Bool) -> CGFloat {
      !ok ? c : v < c ? c - Self.rubber(c - v, size) : v > c ? c + Self.rubber(v - c, size) : v
    }
    return CGPoint(x: one(p.x, c.x, bounds.width, m.x), y: one(p.y, c.y, bounds.height, m.y))
  }
  private func panned() {
    let g = panGestureRecognizer
    switch g.state {
    case .began:
      halt()
      isDragging = true
      let t = g.translation(in: self)
      // The distance that it took to recognise the drag is not made up, which would make the page jump.
      g.setTranslation(.zero, in: self)
      grab = contentOffset
      _ = t
      delegate?.scrollViewWillBeginDragging(self)
    case .changed:
      let t = g.translation(in: self)
      contentOffset = stretch(CGPoint(x: grab.x - t.x, y: grab.y - t.y))
    case .ended, .cancelled:
      guard isDragging else { return }
      isDragging = false
      isTracking = false
      var v = g.state == .ended ? g.velocity(in: self) : .zero
      let m = movable
      v = CGPoint(x: m.x ? -v.x : 0, y: m.y ? -v.y : 0)
      release(v)
    default: break
    }
  }
  private func release(_ v: CGPoint) {
    let d = decelerationRate.rawValue, reach = d / (1 - d) / 1000
    let o = contentOffset
    var aim = CGPoint(x: o.x + v.x * reach, y: o.y + v.y * reach)
    if isPagingEnabled, bounds.width > 0, bounds.height > 0 {
      func page(_ o: CGFloat, _ v: CGFloat, _ size: CGFloat) -> CGFloat { (abs(v) > 200 ? (v > 0 ? (o / size).rounded(.down) + 1 : (o / size).rounded(.up) - 1) : (o / size).rounded()) * size }
      aim = CGPoint(x: movable.x ? page(o.x, v.x, bounds.width) : o.x, y: movable.y ? page(o.y, v.y, bounds.height) : o.y)
      aim = clamp(aim)
    }
    var target = aim
    withUnsafeMutablePointer(to: &target) {
      delegate?.scrollViewWillEndDragging(self, withVelocity: CGPoint(x: v.x / 1000, y: v.y / 1000), targetContentOffset: $0)
    }
    let chosen = isPagingEnabled || target != aim
    let goes = hypot(v.x, v.y) > 20 || clamp(o) != o || chosen && target != o
    delegate?.scrollViewDidEndDragging(self, willDecelerate: goes)
    guard goes else { return fadeBars() }
    isDecelerating = true
    delegate?.scrollViewWillBeginDecelerating(self)
    if chosen { glide(to: target, v) } else { settle(v) }
  }
  private func glide(to p: CGPoint, _ v: CGPoint) {
    let from = contentOffset, t0 = CACurrentMediaTime(), w: CGFloat = 12
    run { me, now in
      let t = CGFloat(now - t0), e = exp(-w * t)
      // A critically damped spring that starts at the speed of the finger.
      func at(_ a: CGFloat, _ b: CGFloat, _ v: CGFloat) -> CGFloat { b + ((a - b) + (v + w * (a - b)) * t) * e }
      let o = CGPoint(x: at(from.x, p.x, v.x), y: at(from.y, p.y, v.y)), done = hypot(o.x - p.x, o.y - p.y) < 0.3 && t > 0.1
      me.shift(done ? p : o)
      if done { me.finish() }
      return !done
    }
  }
  /// Coasts to a stop, and springs back from beyond an edge.
  private func settle(_ v0: CGPoint) {
    var v = v0, last = CACurrentMediaTime()
    guard v != .zero || clamp(contentOffset) != contentOffset else { return }
    isDecelerating = true
    let rate = log(decelerationRate.rawValue) * 1000, soft = bounces
    run { me, now in
      var dt = CGFloat(min(0.1, now - last)), o = me.contentOffset
      last = now
      while dt > 0 {
        let h = min(dt, 1 / 240), (a, b) = me.limits
        dt -= h
        func one(_ o: inout CGFloat, _ v: inout CGFloat, _ lo: CGFloat, _ hi: CGFloat) {
          let over = o < lo ? o - lo : o > hi ? o - hi : 0
          if over == 0 {
            v *= exp(rate * h)
            o += v * h
            if !soft, o < lo || o > hi { o = min(hi, max(lo, o)); v = 0 }
          } else {
            let w: CGFloat = 14
            v += (-w * w * over - 2 * w * v) * h
            let next = o + v * h
            // Coming back in stops at the edge.
            if over < 0 && next > lo || over > 0 && next < hi { o = over < 0 ? lo : hi; v = 0 } else { o = next }
          }
        }
        one(&o.x, &v.x, a.x, b.x)
        one(&o.y, &v.y, a.y, b.y)
      }
      let c = me.clamp(o), still = hypot(v.x, v.y) < 8 && hypot(o.x - c.x, o.y - c.y) < 0.5
      me.shift(still ? c : o)
      if still { me.finish() }
      return !still
    }
  }
  private func finish() {
    motion = nil
    isDecelerating = false
    fadeBars()
    delegate?.scrollViewDidEndDecelerating(self)
  }

  /// A turn of the wheel. False if this view has nowhere to go, so that one around it may try.
  func wheel(_ d: CGPoint) -> Bool {
    guard isScrollEnabled else { return false }
    let m = movable, from = wheelAim ?? contentOffset
    // A wheel has one direction, and a row that only goes sideways follows it too.
    let step = m.x && !m.y && abs(d.y) > abs(d.x) ? CGPoint(x: d.y, y: 0) : d
    let to = clamp(CGPoint(x: from.x - step.x, y: from.y - step.y))
    guard to != from || wheelAim != nil else { return false }
    wheelAim = to
    motion = nil
    animating = true
    run { me, now in
      guard let aim = me.wheelAim else { return false }
      let o = me.contentOffset, dx = aim.x - o.x, dy = aim.y - o.y
      if hypot(dx, dy) < 0.5 {
        me.wheelAim = nil
        me.animating = false
        me.motion = nil
        me.shift(aim)
        me.fadeBars()
        me.delegate?.scrollViewDidEndScrollingAnimation(me)
        return false
      }
      me.shift(CGPoint(x: o.x + dx * 0.35, y: o.y + dy * 0.35))
      me.showBars()
      return true
    }
    return true
  }
  private var wheelAim: CGPoint?

  // MARK: Zoom, by program only

  open var zoomScale: CGFloat = 1 {
    didSet {
      guard let v = delegate?.viewForZooming(in: self), zoomScale != oldValue else { return }
      v.transform = CGAffineTransform(scaleX: zoomScale, y: zoomScale)
      contentSize = v.frame.size
      delegate?.scrollViewDidZoom(self)
    }
  }
  open func setZoomScale(_ s: CGFloat, animated: Bool) { zoomScale = min(maximumZoomScale, max(minimumZoomScale, s)) }

  // MARK: Indicators

  open func flashScrollIndicators() {
    showBars()
    lastScroll = CACurrentMediaTime()
    fadeBars()
  }
  private func showBars() {
    for b in [bars.x, bars.y] {
      if b.superlayer !== layer { layer.addSublayer(b) }
      b.backgroundColor = CGColor(gray: indicatorStyle == .white || indicatorStyle == .default && UITraitCollection.current.userInterfaceStyle == .dark ? 1 : 0, alpha: 0.45)
    }
    barsShown = true
    barTimer = nil
    placeBars()
  }
  private func placeBars() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let (a, b) = limits, o = contentOffset, size = bounds.size
    func bar(_ total: CGFloat, _ view: CGFloat, _ o: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> (at: CGFloat, long: CGFloat) {
      let over = o < lo ? lo - o : o > hi ? o - hi : 0, room = view - 6
      let long = max(8, max(36, room * view / max(1, total)) - over), f = hi > lo ? min(1, max(0, (o - lo) / (hi - lo))) : 0
      return (3 + (room - long) * f, long)
    }
    let y = bar(contentSize.height, size.height, o.y, a.y, b.y), x = bar(contentSize.width, size.width, o.x, a.x, b.x)
    bars.y.opacity = showsVerticalScrollIndicator && b.y > a.y + 0.5 && barsShown ? 1 : 0
    bars.x.opacity = showsHorizontalScrollIndicator && b.x > a.x + 0.5 && barsShown ? 1 : 0
    bars.y.frame = CGRect(x: o.x + size.width - 6 - verticalScrollIndicatorInsets.right, y: o.y + y.at, width: 3, height: y.long)
    bars.x.frame = CGRect(x: o.x + x.at, y: o.y + size.height - 6 - horizontalScrollIndicatorInsets.bottom, width: x.long, height: 3)
    CATransaction.commit()
  }
  private func fadeBars() {
    guard barsShown else { return }
    barTimer = FrameTicker.add { [weak self] now in
      guard let self, now - lastScroll > 0.5 else { return }
      barTimer = nil
      barsShown = false
      for b in [bars.x, bars.y] where b.opacity > 0 { b.opacity = 0 }
    }
  }
}

// MARK: - Table

@preconcurrency @MainActor public protocol UITableViewDataSource: AnyObject {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell
  func numberOfSections(in tableView: UITableView) -> Int
}
extension UITableViewDataSource {
  public func numberOfSections(in tableView: UITableView) -> Int { 1 }
}
@preconcurrency @MainActor public protocol UITableViewDelegate: UIScrollViewDelegate {
  func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat
  func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath)
  func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath)
  func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool
  func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath?
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
  func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath)
}
extension UITableViewDelegate {
  public func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { tableView.rowHeight }
  public func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {}
  public func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {}
  public func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool { true }
  public func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? { indexPath }
  public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}
  public func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {}
}
extension IndexPath {
  public init(row: Int, section: Int) { self.init(indexes: [section, row]) }
  public init(item: Int, section: Int) { self.init(indexes: [section, item]) }
  public var section: Int { self[0] }
  public var row: Int { self[1] }
  public var item: Int { self[1] }
}

@preconcurrency @MainActor open class UITableViewCell: UIView {
  public enum CellStyle: Int, Sendable { case `default`, value1, value2, subtitle }
  public enum SelectionStyle: Int, Sendable { case none, blue, gray, `default` }
  public enum AccessoryType: Int, Sendable { case none, disclosureIndicator, detailDisclosureButton, checkmark, detailButton }
  public let reuseIdentifier: String?
  public let contentView = UIView()
  open var selectionStyle = SelectionStyle.default
  open var accessoryType = AccessoryType.none
  open var accessoryView: UIView?
  open var separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
  open var backgroundView: UIView? { didSet { oldValue?.removeFromSuperview(); if let v = backgroundView { insertSubview(v, at: 0) } } }
  open var selectedBackgroundView: UIView?
  private var label: UILabel?, picture: UIImageView?
  public init(style: CellStyle, reuseIdentifier: String?) {
    self.reuseIdentifier = reuseIdentifier
    super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
    addSubview(contentView)
    backgroundColor = .systemBackground
  }
  public required init?(coder: NSCoder) {
    reuseIdentifier = nil
    super.init(coder: coder)
    addSubview(contentView)
  }
  /// Inherited automatically by subclasses overriding both designated initializers, so registered cell classes
  /// can be constructed dynamically without marking `init(style:reuseIdentifier:)` as `required`.
  public required convenience init(_style style: CellStyle, _reuseIdentifier reuseIdentifier: String?) {
    self.init(style: style, reuseIdentifier: reuseIdentifier)
  }
  open var textLabel: UILabel? {
    if label == nil { label = UILabel(); contentView.addSubview(label!) }
    return label
  }
  open var imageView: UIImageView? {
    if picture == nil { picture = UIImageView(); contentView.addSubview(picture!) }
    return picture
  }
  private var lit = false, chosen = false
  open var isHighlighted: Bool { get { lit } set { setHighlighted(newValue, animated: false) } }
  open var isSelected: Bool { get { chosen } set { setSelected(newValue, animated: false) } }
  open func setHighlighted(_ on: Bool, animated: Bool) { lit = on; shade(animated) }
  open func setSelected(_ on: Bool, animated: Bool) { chosen = on; shade(animated) }
  private func shade(_ animated: Bool) {
    guard selectionStyle != .none else { return }
    let on = lit || chosen
    if on, selectedBackgroundView == nil {
      let v = UIView()
      v.backgroundColor = .systemGray4
      selectedBackgroundView = v
    }
    guard let v = selectedBackgroundView else { return }
    if on {
      v.frame = bounds
      v.alpha = 1
      insertSubview(v, belowSubview: contentView)
    } else if v.superview === self {
      UIView.animate(withDuration: animated ? 0.25 : 0, animations: { v.alpha = 0 }) { [weak self] _ in
        if let self, !lit, !chosen { v.removeFromSuperview() }
      }
    }
  }
  open func prepareForReuse() {}
  open override func layoutSubviews() {
    super.layoutSubviews()
    contentView.frame = bounds
    backgroundView?.frame = bounds
    selectedBackgroundView?.frame = bounds
    var x: CGFloat = 16
    if let p = picture, p.image != nil {
      let s = p.sizeThatFits(.zero)
      p.frame = CGRect(x: x, y: (bounds.height - s.height) / 2, width: s.width, height: s.height)
      x += s.width + 16
    }
    label?.frame = CGRect(x: x, y: 0, width: max(0, bounds.width - x - 16), height: bounds.height)
  }
}

@preconcurrency @MainActor open class UITableView: UIScrollView {
  public enum Style: Int, Sendable { case plain, grouped, insetGrouped }
  public enum ScrollPosition: Int, Sendable { case none, top, middle, bottom }
  public enum SeparatorStyle: Int, Sendable { case none, singleLine }
  public enum RowAnimation: Int, Sendable { case fade, right, left, top, bottom, none, middle, automatic = 100 }
  public static let automaticDimension: CGFloat = -1
  public let style: Style
  open weak var dataSource: UITableViewDataSource? { didSet { stale = true; setNeedsLayout() } }
  open var rowHeight: CGFloat = -1 { didSet { stale = true; setNeedsLayout() } }
  open var estimatedRowHeight: CGFloat = -1
  open var sectionHeaderTopPadding: CGFloat = 0
  open var separatorStyle = SeparatorStyle.singleLine { didSet { setNeedsLayout() } }
  open var separatorColor: UIColor? = .separator
  open var separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
  open var allowsSelection = true
  open var allowsMultipleSelection = false
  open var tableHeaderView: UIView? { didSet { swapEdge(oldValue, tableHeaderView) } }
  open var tableFooterView: UIView? { didSet { swapEdge(oldValue, tableFooterView) } }
  open var backgroundView: UIView? { didSet { oldValue?.removeFromSuperview(); if let v = backgroundView { insertSubview(v, at: 0) } } }

  private var kinds = [String: UITableViewCell.Type](), spare = [String: [UITableViewCell]]()
  private var live = [IndexPath: UITableViewCell](), lines = [IndexPath: CALayer]()
  /// Where each row of each section begins, with the section's end last.
  private var tops = [[CGFloat]]()
  private var stale = true
  private var chosen = Set<IndexPath>()
  private var pressed: IndexPath?

  public init(frame: CGRect, style: Style) {
    self.style = style
    super.init(frame: frame)
    alwaysBounceVertical = true
    backgroundColor = .systemBackground
  }
  public required init?(coder: NSCoder) { style = .plain; super.init(coder: coder) }
  private func swapEdge(_ a: UIView?, _ b: UIView?) {
    a?.removeFromSuperview()
    if let b { addSubview(b) }
    stale = true
    setNeedsLayout()
  }
  private var table: UITableViewDelegate? { delegate as? UITableViewDelegate }

  open func register(_ cell: AnyClass?, forCellReuseIdentifier id: String) { kinds[id] = cell as? UITableViewCell.Type }
  open func dequeueReusableCell(withIdentifier id: String) -> UITableViewCell? {
    if let c = spare[id]?.popLast() { c.prepareForReuse(); return c }
    return kinds[id]?.init(_style: .default, _reuseIdentifier: id)
  }
  open func dequeueReusableCell(withIdentifier id: String, for path: IndexPath) -> UITableViewCell {
    guard let c = dequeueReusableCell(withIdentifier: id) else { preconditionFailure("No cell class is registered for \(id)") }
    c.frame = rectForRow(at: path)
    return c
  }
  open func reloadData() {
    for p in Array(live.keys) { retire(p) }
    chosen = []
    pressed = nil
    stale = true
    measure()
    setNeedsLayout()
  }
  open func reloadRows(at paths: [IndexPath], with a: RowAnimation) {
    for p in paths { retire(p) }
    stale = true
    setNeedsLayout()
  }
  private func retire(_ p: IndexPath) {
    guard let c = live.removeValue(forKey: p) else { return }
    c.removeFromSuperview()
    lines.removeValue(forKey: p)?.removeFromSuperlayer()
    if c.isHighlighted || c.isSelected { c.clear() }
    if let id = c.reuseIdentifier { spare[id, default: []].append(c) }
    table?.tableView(self, didEndDisplaying: c, forRowAt: p)
  }
  private func measure() {
    guard stale else { return }
    stale = false
    var y = tableHeaderView?.frame.height ?? 0
    tops = []
    if let d = dataSource {
      for s in 0..<d.numberOfSections(in: self) {
        var t = [y]
        for r in 0..<d.tableView(self, numberOfRowsInSection: s) {
          let h = table?.tableView(self, heightForRowAt: IndexPath(row: r, section: s)) ?? rowHeight
          y += h >= 0 ? h : estimatedRowHeight > 0 ? estimatedRowHeight : 44
          t.append(y)
        }
        tops.append(t)
      }
    }
    tableFooterView?.frame.origin = CGPoint(x: 0, y: y)
    y += tableFooterView?.frame.height ?? 0
    contentSize = CGSize(width: bounds.width, height: y)
  }
  open var numberOfSections: Int { measure(); return tops.count }
  open func numberOfRows(inSection s: Int) -> Int { measure(); return s < tops.count ? tops[s].count - 1 : 0 }
  open func rectForRow(at p: IndexPath) -> CGRect {
    measure()
    guard p.section < tops.count, p.row + 1 < tops[p.section].count, p.row >= 0 else { return .zero }
    let t = tops[p.section]
    return CGRect(x: 0, y: t[p.row], width: bounds.width, height: t[p.row + 1] - t[p.row])
  }
  open func indexPathsForRows(in r: CGRect) -> [IndexPath]? {
    measure()
    var out = [IndexPath]()
    for (s, t) in tops.enumerated() where t.count > 1 && t.last! > r.minY && t[0] < r.maxY {
      // The first row that ends below the top of the area.
      var lo = 0, hi = t.count - 1
      while lo < hi { let m = (lo + hi) / 2; if t[m + 1] > r.minY { hi = m } else { lo = m + 1 } }
      while lo < t.count - 1, t[lo] < r.maxY { out.append(IndexPath(row: lo, section: s)); lo += 1 }
    }
    return out
  }
  open func indexPathForRow(at p: CGPoint) -> IndexPath? {
    p.x < 0 || p.x > bounds.width ? nil : indexPathsForRows(in: CGRect(x: 0, y: p.y, width: 1, height: 0.001))?.first
  }
  open func indexPath(for cell: UITableViewCell) -> IndexPath? { live.first { $0.value === cell }?.key }
  open func cellForRow(at p: IndexPath) -> UITableViewCell? { live[p] }
  open var visibleCells: [UITableViewCell] { live.sorted { $0.key < $1.key }.map(\.value) }
  open var indexPathsForVisibleRows: [IndexPath]? { live.keys.sorted() }
  open var indexPathForSelectedRow: IndexPath? { chosen.min() }
  open var indexPathsForSelectedRows: [IndexPath]? { chosen.isEmpty ? nil : chosen.sorted() }

  open override func layoutSubviews() {
    super.layoutSubviews()
    if contentSize.width != bounds.width { stale = true }
    measure()
    backgroundView?.frame = bounds
    let want = Set(indexPathsForRows(in: bounds) ?? [])
    for p in live.keys where !want.contains(p) { retire(p) }
    for p in want.sorted() {
      let r = rectForRow(at: p), c: UITableViewCell
      if let known = live[p] { c = known } else {
        var made: UITableViewCell!
        UIView.performWithoutAnimation { made = dataSource!.tableView(self, cellForRowAt: p) }
        c = made
        live[p] = c
        if chosen.contains(p) { c.setSelected(true, animated: false) }
        table?.tableView(self, willDisplay: c, forRowAt: p)
        insertSubview(c, at: backgroundView == nil ? 0 : 1)
      }
      if c.frame != r { UIView.performWithoutAnimation { c.frame = r } }
      if separatorStyle != .none {
        let l = lines[p] ?? CALayer()
        if lines[p] == nil {
          lines[p] = l
          l.zPosition = 1
          layer.addSublayer(l)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.backgroundColor = separatorColor?.cgColor
        l.frame = CGRect(x: separatorInset.left, y: r.maxY - 1 / ScreenInfo.scale, width: max(0, r.width - separatorInset.left - separatorInset.right), height: 1 / ScreenInfo.scale)
        CATransaction.commit()
      } else if let l = lines.removeValue(forKey: p) { l.removeFromSuperlayer() }
    }
  }
  open func scrollToRow(at p: IndexPath, at position: ScrollPosition, animated: Bool) {
    let r = rectForRow(at: p)
    guard r.height > 0 else { return }
    if position == .none { return scrollRectToVisible(r, animated: animated) }
    let i = adjustedContentInset, room = bounds.height - i.top - i.bottom
    let y = position == .top ? r.minY - i.top : position == .bottom ? r.maxY - room - i.top : r.midY - room / 2 - i.top
    let top = -i.top, end = max(top, contentSize.height + i.bottom - bounds.height)
    setContentOffset(CGPoint(x: contentOffset.x, y: min(end, max(top, y))), animated: animated)
  }
  open func selectRow(at p: IndexPath?, animated: Bool, scrollPosition: ScrollPosition) {
    if !allowsMultipleSelection { for o in chosen where o != p { deselectRow(at: o, animated: animated) } }
    guard let p else { return }
    chosen.insert(p)
    live[p]?.setSelected(true, animated: animated)
    if scrollPosition != .none { scrollToRow(at: p, at: scrollPosition, animated: animated) }
  }
  open func deselectRow(at p: IndexPath, animated: Bool) {
    guard chosen.remove(p) != nil else { return }
    live[p]?.setSelected(false, animated: animated)
  }

  open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard allowsSelection, let t = touches.first, let p = indexPathForRow(at: t.location(in: self)),
      table?.tableView(self, shouldHighlightRowAt: p) != false
    else { return super.touchesBegan(touches, with: event) }
    pressed = p
    live[p]?.setHighlighted(true, animated: false)
  }
  open override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
  open override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let p = pressed else { return super.touchesEnded(touches, with: event) }
    pressed = nil
    live[p]?.setHighlighted(false, animated: false)
    guard let t = touches.first, rectForRow(at: p).contains(t.location(in: self)), let q = table?.tableView(self, willSelectRowAt: p) ?? (table == nil ? p : nil) else { return }
    if allowsMultipleSelection, chosen.contains(q) {
      deselectRow(at: q, animated: false)
      table?.tableView(self, didDeselectRowAt: q)
      return
    }
    let old = chosen.filter { $0 != q }
    selectRow(at: q, animated: false, scrollPosition: .none)
    if !allowsMultipleSelection { for o in old { table?.tableView(self, didDeselectRowAt: o) } }
    table?.tableView(self, didSelectRowAt: q)
  }
  open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let p = pressed else { return super.touchesCancelled(touches, with: event) }
    pressed = nil
    live[p]?.setHighlighted(false, animated: false)
  }
}
extension UITableViewCell {
  fileprivate func clear() {
    setHighlighted(false, animated: false)
    setSelected(false, animated: false)
  }
}
