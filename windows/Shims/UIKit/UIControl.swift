import Foundation

@preconcurrency @MainActor open class UIAction: NSObject {
  public struct Identifier: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
  }
  public typealias Handler = (UIAction) -> Void
  public var title: String, image: UIImage?, subtitle: String?
  public let identifier: Identifier
  public internal(set) var sender: Any?
  let handler: Handler
  public init(
    title: String = "", subtitle: String? = nil, image: UIImage? = nil, identifier: Identifier? = nil, discoverabilityTitle: String? = nil,
    handler: @escaping Handler
  ) {
    (self.title, self.subtitle, self.image, self.handler) = (title, subtitle, image, handler)
    self.identifier = identifier ?? Identifier(UUID().uuidString)
  }
}

@preconcurrency @MainActor open class UIControl: UIView {
  public struct Event: OptionSet, Hashable, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let touchDown = Self(rawValue: 1)
    public static let touchDownRepeat = Self(rawValue: 1 << 1)
    public static let touchDragInside = Self(rawValue: 1 << 2)
    public static let touchDragOutside = Self(rawValue: 1 << 3)
    public static let touchDragEnter = Self(rawValue: 1 << 4)
    public static let touchDragExit = Self(rawValue: 1 << 5)
    public static let touchUpInside = Self(rawValue: 1 << 6)
    public static let touchUpOutside = Self(rawValue: 1 << 7)
    public static let touchCancel = Self(rawValue: 1 << 8)
    public static let valueChanged = Self(rawValue: 1 << 12)
    public static let primaryActionTriggered = Self(rawValue: 1 << 13)
    public static let menuActionTriggered = Self(rawValue: 1 << 14)
    public static let editingChanged = Self(rawValue: 1 << 17)
    public static let allTouchEvents = Self(rawValue: 0xFFF)
    public static let allEvents = Self(rawValue: 0xFFFF_FFFF)
  }
  public struct State: OptionSet, Hashable, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let normal = Self([])
    public static let highlighted = Self(rawValue: 1)
    public static let disabled = Self(rawValue: 2)
    public static let selected = Self(rawValue: 4)
    public static let focused = Self(rawValue: 8)
  }
  public enum ContentVerticalAlignment: Int, Sendable { case center, top, bottom, fill }
  public enum ContentHorizontalAlignment: Int, Sendable { case center, left, right, fill, leading, trailing }

  open var isEnabled = true { didSet { if isEnabled != oldValue { stateChanged() } } }
  open var isSelected = false { didSet { if isSelected != oldValue { stateChanged() } } }
  open var isHighlighted = false { didSet { if isHighlighted != oldValue { stateChanged() } } }
  open var contentVerticalAlignment = ContentVerticalAlignment.center { didSet { setNeedsLayout() } }
  open var contentHorizontalAlignment = ContentHorizontalAlignment.center { didSet { setNeedsLayout() } }
  open var state: State {
    State(rawValue: (isHighlighted ? 1 : 0) | (isEnabled ? 0 : 2) | (isSelected ? 4 : 0))
  }
  public internal(set) var isTracking = false
  public private(set) var isTouchInside = false
  func stateChanged() {}

  private enum Call {
    case target(WeakBox?, Selector)
    case action(UIAction)
  }
  private var calls = [(events: Event, call: Call)]()
  private weak var finger: UITouch?

  public override init(frame: CGRect) { super.init(frame: frame) }
  public required init?(coder: NSCoder) { super.init(coder: coder) }
  public convenience init(frame: CGRect, primaryAction: UIAction?) {
    self.init(frame: frame)
    if let primaryAction { addAction(primaryAction, for: .primaryActionTriggered) }
  }

  open func addTarget(_ target: Any?, action: Selector, for events: Event) {
    calls.append((events, .target(target.map { WeakBox($0 as AnyObject) }, action)))
  }
  /// Selectors cannot be told apart here, so a target's calls for these events all go.
  open func removeTarget(_ target: Any?, action: Selector?, for events: Event) {
    calls = calls.compactMap { c in
      guard case .target(let t, _) = c.call, target == nil || t?.value === target as AnyObject? else { return c }
      let left = c.events.subtracting(events)
      return left.isEmpty ? nil : (left, c.call)
    }
  }
  open func addAction(_ action: UIAction, for events: Event) {
    removeAction(action, for: events)
    calls.append((events, .action(action)))
  }
  open func removeAction(_ action: UIAction, for events: Event) { removeAction(identifiedBy: action.identifier, for: events) }
  open func removeAction(identifiedBy id: UIAction.Identifier, for events: Event) {
    calls = calls.compactMap { c in
      guard case .action(let a) = c.call, a.identifier == id else { return c }
      let left = c.events.subtracting(events)
      return left.isEmpty ? nil : (left, c.call)
    }
  }
  public var allTargets: Set<AnyHashable> {
    Set(calls.compactMap { if case .target(let t, _) = $0.call { return (t?.value as? NSObject).map(AnyHashable.init) } else { return nil } })
  }
  public var allControlEvents: Event { calls.reduce([]) { $0.union($1.events) } }
  open func sendActions(for events: Event) {
    // Kept alive, for an action may remove the control.
    let me = self
    for c in calls where !c.events.isDisjoint(with: events) {
      switch c.call {
      case .action(let a): me.sendAction(a)
      case .target(let t?, let s): if let o = t.value { s.action(o, me) }
      case .target(nil, let s): if let r = me.next { s.action(r, me) }
      }
    }
  }
  open func sendAction(_ action: UIAction) {
    action.sender = self
    action.handler(action)
  }

  // MARK: Tracking

  open func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { true }
  open func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { true }
  open func endTracking(_ touch: UITouch?, with event: UIEvent?) {}
  open func cancelTracking(with event: UIEvent?) {}

  /// A tap that belongs to a view behind is not for a button in front of it.
  func allows(_ g: UIGestureRecognizer) -> Bool {
    guard isEnabled, g.view !== self, let t = g as? UITapGestureRecognizer, t.numberOfTapsRequired == 1, t.numberOfTouchesRequired == 1
    else { return true }
    return false
  }

  private func withEvent(_ event: UIEvent?, _ body: () -> Void) {
    guard let event else { return body() }
    let previous = UIEvent.current
    UIEvent.current = event
    defer { UIEvent.current = previous }
    body()
  }

  open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard isEnabled, !isTracking, let t = touches.first else { return }
    (finger, isTracking, isTouchInside) = (t, true, true)
    guard beginTracking(t, with: event) else {
      (finger, isTracking, isTouchInside) = (nil, false, false)
      return
    }
    isHighlighted = true
    withEvent(event) { sendActions(for: t.tapCount > 1 ? [.touchDown, .touchDownRepeat] : .touchDown) }
  }
  open override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard isTracking, let t = finger, touches.contains(t) else { return }
    guard continueTracking(t, with: event) else {
      (finger, isTracking, isTouchInside) = (nil, false, false)
      isHighlighted = false
      endTracking(t, with: event)
      return
    }
    let inside = near(t), was = isTouchInside
    isTouchInside = inside
    withEvent(event) {
      if inside != was {
        isHighlighted = inside
        sendActions(for: inside ? .touchDragEnter : .touchDragExit)
      }
      sendActions(for: inside ? .touchDragInside : .touchDragOutside)
    }
  }
  open override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard isTracking, let t = finger, touches.contains(t) else { return }
    let inside = near(t)
    (finger, isTracking, isTouchInside) = (nil, false, false)
    isHighlighted = false
    endTracking(t, with: event)
    withEvent(event) {
      sendActions(for: inside ? .touchUpInside : .touchUpOutside)
      if inside, self is UIButton { sendActions(for: .primaryActionTriggered) }
    }
  }
  open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard isTracking, let t = finger, touches.contains(t) else { return }
    (finger, isTracking, isTouchInside) = (nil, false, false)
    isHighlighted = false
    cancelTracking(with: event)
    withEvent(event) { sendActions(for: .touchCancel) }
  }
  /// A finger that has landed may stray by this much before it counts as outside.
  private func near(_ t: UITouch) -> Bool {
    let p = t.location(in: self)
    return point(inside: p, with: nil) || bounds.insetBy(dx: -70, dy: -70).contains(p)
  }
}

// MARK: - Button

@preconcurrency @MainActor open class UIButton: UIControl {
  public enum ButtonType: Int, Sendable { case custom, system, detailDisclosure, infoLight, infoDark, contactAdd, close = 7 }
  public typealias ConfigurationUpdateHandler = (UIButton) -> Void

  public struct Configuration {
    public enum CornerStyle: Int, Sendable { case fixed = -1, dynamic, small, medium, large, capsule }
    public enum Size: Int, Sendable { case medium, small, mini, large }
    public enum TitleAlignment: Int, Sendable { case automatic, leading, center, trailing }
    enum Style { case plain, gray, tinted, filled }
    let style: Style
    public var title: String?
    public var attributedTitle: AttributedString?
    public var subtitle: String?
    public var image: UIImage?
    public var imagePadding: CGFloat = 0
    public var titlePadding: CGFloat = 1
    public var imagePlacement = NSDirectionalRectEdge.leading
    public var titleAlignment = TitleAlignment.automatic
    public var preferredSymbolConfigurationForImage: UIImage.SymbolConfiguration?
    public var baseForegroundColor: UIColor?
    public var baseBackgroundColor: UIColor?
    public var cornerStyle = CornerStyle.dynamic
    public var buttonSize = Size.medium
    public var contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
    public var background = UIBackgroundConfiguration()
    public var showsActivityIndicator = false
    public var titleTextAttributesTransformer: ((AttributeContainer) -> AttributeContainer)?
    public static func plain() -> Self { Self(style: .plain) }
    public static func gray() -> Self { Self(style: .gray) }
    public static func tinted() -> Self { Self(style: .tinted) }
    public static func filled() -> Self { Self(style: .filled) }
    public static func borderless() -> Self { Self(style: .plain) }
    public static func bordered() -> Self { Self(style: .gray) }
    public static func borderedTinted() -> Self { Self(style: .tinted) }
    public static func borderedProminent() -> Self { Self(style: .filled) }
    public static func glass() -> Self { Self(style: .gray) }
    public static func prominentGlass() -> Self { Self(style: .filled) }
    private init(style: Style) { self.style = style }
    public func updated(for button: UIButton) -> Self { self }
  }

  private struct Look { var title: String?, rich: NSAttributedString?, colour: UIColor?, image: UIImage?, back: UIImage?, shadow: UIColor? }
  private var looks = [UInt: Look]()
  public private(set) var buttonType = ButtonType.custom
  private var madeLabel: UILabel?, madeImage: UIImageView?, backView: UIImageView?
  public var configuration: Configuration? { didSet { refresh() } }
  public var configurationUpdateHandler: ConfigurationUpdateHandler? { didSet { refresh() } }
  public var automaticallyUpdatesConfiguration = true
  public var contentEdgeInsets = UIEdgeInsets.zero { didSet { rearrange() } }
  public var titleEdgeInsets = UIEdgeInsets.zero { didSet { rearrange() } }
  public var imageEdgeInsets = UIEdgeInsets.zero { didSet { rearrange() } }
  public var adjustsImageWhenHighlighted = true
  public var adjustsImageWhenDisabled = true
  public var showsTouchWhenHighlighted = false
  public var isPointerInteractionEnabled = false
  public var showsMenuAsPrimaryAction = false

  public override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityTraits = .button
    isAccessibilityElement = true
  }
  public required init?(coder: NSCoder) {
    super.init(coder: coder)
    accessibilityTraits = .button
  }
  public convenience init(type t: ButtonType) {
    self.init(frame: .zero)
    buttonType = t
    let mark = [.detailDisclosure: "info.circle", .infoLight: "info.circle", .infoDark: "info.circle", .contactAdd: "plus.circle.fill", .close: "xmark.circle.fill"][t]
    if let mark { setImage(UIImage(systemName: mark), for: .normal) }
  }
  public convenience init(type: ButtonType, primaryAction: UIAction?) {
    self.init(type: type)
    take(primaryAction)
  }
  public convenience init(frame: CGRect, primaryAction: UIAction?) {
    self.init(frame: frame)
    take(primaryAction)
  }
  public convenience init(primaryAction: UIAction?) {
    self.init(type: .system)
    take(primaryAction)
  }
  public convenience init(configuration: Configuration, primaryAction: UIAction? = nil) {
    self.init(type: .system)
    self.configuration = configuration
    take(primaryAction)
    refresh()
  }
  private func take(_ a: UIAction?) {
    guard let a else { return }
    if !a.title.isEmpty { setTitle(a.title, for: .normal) }
    if let i = a.image { setImage(i, for: .normal) }
    addAction(a, for: .primaryActionTriggered)
  }

  open var titleLabel: UILabel? {
    if let madeLabel { return madeLabel }
    let l = UILabel()
    l.font = .systemFont(ofSize: 18)
    l.lineBreakMode = .byTruncatingMiddle
    madeLabel = l
    addSubview(l)
    return l
  }
  open var imageView: UIImageView? {
    if let madeImage { return madeImage }
    let v = UIImageView()
    v.contentMode = .scaleAspectFit
    madeImage = v
    addSubview(v)
    return v
  }
  open var subtitleLabel: UILabel? { nil }

  private func set(_ s: State, _ change: (inout Look) -> Void) {
    change(&looks[s.rawValue, default: Look()])
    refresh()
  }
  private func find<T>(_ s: State, _ get: (Look) -> T?) -> T? {
    if let l = looks[s.rawValue], let v = get(l) { return v }
    // A highlighted selected button falls back to one of the two before the normal look.
    if s.rawValue.nonzeroBitCount > 1 {
      for bit: State in [.disabled, .selected, .highlighted] where s.contains(bit) { if let l = looks[bit.rawValue], let v = get(l) { return v } }
    }
    return looks[0].flatMap(get)
  }
  open func setTitle(_ t: String?, for s: State) { set(s) { $0.title = t } }
  open func setAttributedTitle(_ t: NSAttributedString?, for s: State) { set(s) { $0.rich = t } }
  open func setTitleColor(_ c: UIColor?, for s: State) { set(s) { $0.colour = c } }
  open func setTitleShadowColor(_ c: UIColor?, for s: State) { set(s) { $0.shadow = c } }
  open func setImage(_ i: UIImage?, for s: State) { set(s) { $0.image = i } }
  open func setBackgroundImage(_ i: UIImage?, for s: State) { set(s) { $0.back = i } }
  open func setPreferredSymbolConfiguration(_ c: UIImage.SymbolConfiguration?, forImageIn s: State) { imageView?.preferredSymbolConfiguration = c }
  open func title(for s: State) -> String? { find(s, \.title) }
  open func attributedTitle(for s: State) -> NSAttributedString? { find(s, \.rich) }
  open func titleColor(for s: State) -> UIColor? { find(s, \.colour) }
  open func image(for s: State) -> UIImage? { find(s, \.image) }
  open func backgroundImage(for s: State) -> UIImage? { find(s, \.back) }
  open var currentTitle: String? { title(for: state) }
  open var currentAttributedTitle: NSAttributedString? { attributedTitle(for: state) }
  open var currentImage: UIImage? { image(for: state) }
  open var currentBackgroundImage: UIImage? { backgroundImage(for: state) }
  open var currentTitleColor: UIColor { colour }
  private var colour: UIColor {
    if let c = titleColor(for: state) { return c }
    if buttonType == .system { return isEnabled ? tintColor : .tertiaryLabel }
    return .white
  }

  open func setNeedsUpdateConfiguration() { refresh() }
  open func updateConfiguration() {}
  private var refreshing = false
  override func stateChanged() { refresh() }
  open override func tintColorDidChange() { super.tintColorDidChange(); refresh() }
  override func traitsChanged(_ old: UITraitCollection) { super.traitsChanged(old); refresh() }

  private func refresh() {
    guard !refreshing else { return }
    refreshing = true
    configurationUpdateHandler?(self)
    updateConfiguration()
    refreshing = false
    let back = currentBackgroundImage
    if back != nil || backView != nil {
      let v = backView ?? UIImageView(frame: bounds)
      if backView == nil {
        backView = v
        insertSubview(v, at: 0)
      }
      v.image = back
      v.isHidden = back == nil
    }
    if let c = configuration {
      let accent = c.baseBackgroundColor ?? tintColor!
      let fore = c.baseForegroundColor ?? (c.style == .filled ? .white : tintColor!)
      var fill: UIColor
      switch c.style {
      case .plain: fill = c.baseBackgroundColor ?? .clear
      case .gray: fill = c.baseBackgroundColor ?? .secondarySystemFill
      case .tinted: fill = accent.withAlphaComponent(0.2)
      case .filled: fill = accent
      }
      if let b = c.background.backgroundColor { fill = b }
      if !isEnabled { fill = .tertiarySystemFill }
      layer.backgroundColor = (isHighlighted ? fill.withAlphaComponent(fill.cgColor.alpha * 0.75) : fill).cgColor
      layer.borderColor = c.background.strokeColor?.cgColor
      layer.borderWidth = c.background.strokeWidth
      let text: NSAttributedString?
      if var attributed = c.attributedTitle {
        if let transform = c.titleTextAttributesTransformer {
          for run in attributed.runs { attributed[run.range].setAttributes(transform(run.attributes)) }
        }
        text = attributed.nsAttributedString
      } else if let plain = c.title ?? currentTitle {
        text = c.titleTextAttributesTransformer.map { AttributedString(plain, attributes: $0(AttributeContainer())).nsAttributedString }
          ?? NSAttributedString(string: plain)
      } else {
        text = nil
      }
      if text != nil || madeLabel != nil {
        let l = titleLabel!
        l.font = madeLabel?.font == .systemFont(ofSize: 18) ? .systemFont(ofSize: 17) : l.font
        l.textColor = isEnabled ? fore : .tertiaryLabel
        l.attributedText = text
        l.isHidden = text == nil
      }
      let picture = c.image ?? currentImage
      if picture != nil || madeImage != nil {
        imageView!.tintColor = isEnabled ? fore : .tertiaryLabel
        imageView!.preferredSymbolConfiguration = c.preferredSymbolConfigurationForImage
        imageView!.image = picture
        imageView!.isHidden = picture == nil
      }
    } else {
      let rich = currentAttributedTitle, plain = currentTitle
      if rich != nil || plain != nil || madeLabel != nil {
        let l = titleLabel!
        if let rich { l.attributedText = rich } else { l.text = plain }
        l.textColor = colour
        l.shadowColor = find(state, \.shadow)
        l.isHidden = rich == nil && plain == nil
      }
      let i = currentImage
      if i != nil || madeImage != nil {
        imageView!.image = i
        imageView!.isHidden = i == nil
      }
    }
    dim()
    rearrange()
  }
  /// The feedback that a button gives when it has no picture or colour of its own for the state.
  private func dim() {
    guard configuration == nil else { return }
    let own = looks[State.highlighted.rawValue]
    if buttonType == .system {
      let a: CGFloat = isHighlighted ? 0.25 : 1
      UIView.animate(withDuration: isHighlighted ? 0 : 0.3, delay: 0, options: .allowUserInteraction) { [madeLabel, madeImage] in
        madeLabel?.alpha = own?.colour == nil ? a : 1
        madeImage?.alpha = own?.image == nil ? a : 1
      }
    } else {
      let a: CGFloat = !isEnabled && adjustsImageWhenDisabled && looks[State.disabled.rawValue]?.image == nil ? 0.5
        : isHighlighted && adjustsImageWhenHighlighted && own?.image == nil ? 0.6 : 1
      madeImage?.alpha = a
      backView?.alpha = looks[State.highlighted.rawValue]?.back == nil ? a : 1
    }
  }
  private func rearrange() {
    setNeedsLayout()
    invalidateIntrinsicContentSize()
  }

  private var insets: UIEdgeInsets { configuration?.contentInsets.plain ?? contentEdgeInsets }
  private var imageSize: CGSize { madeImage.flatMap { $0.isHidden ? nil : $0.sizeThatFits(.zero) } ?? .zero }
  private var padding: CGFloat { imageSize.width > 0 && titleSize(1e9).width > 0 ? configuration?.imagePadding ?? 0 : 0 }
  private var stacked: Bool { configuration.map { $0.imagePlacement == .top || $0.imagePlacement == .bottom } ?? false }
  private func titleSize(_ width: CGFloat) -> CGSize {
    guard let l = madeLabel, !l.isHidden else { return .zero }
    return l.sizeThatFits(CGSize(width: max(1, width), height: 0))
  }
  open override var intrinsicContentSize: CGSize {
    let t = titleSize(1e9), i = imageSize, e = insets
    var s = stacked
      ? CGSize(width: max(t.width, i.width), height: t.height + i.height + padding)
      : CGSize(width: t.width + i.width + padding, height: max(t.height, i.height))
    s.width += e.left + e.right
    s.height += e.top + e.bottom
    if configuration == nil, contentEdgeInsets == .zero, let b = currentBackgroundImage { s = CGSize(width: max(s.width, b.size.width), height: max(s.height, b.size.height)) }
    if configuration == nil, buttonType == .system, t.height > 0 { s = CGSize(width: max(30, s.width), height: max(s.height + 12, 34)) }
    return s
  }
  open override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }

  open func contentRect(forBounds b: CGRect) -> CGRect { b.inset(by: insets) }
  open func backgroundRect(forBounds b: CGRect) -> CGRect { b }
  private func place(_ content: CGRect) -> (image: CGRect, title: CGRect) {
    let i = imageSize, p = padding, room = CGSize(width: max(0, content.width), height: max(0, content.height))
    var pic = CGSize(width: min(i.width, room.width), height: min(i.height, room.height))
    if configuration != nil, i.height > 0, pic.height < i.height { pic.width = i.width * pic.height / i.height }
    func x(_ w: CGFloat) -> CGFloat {
      switch contentHorizontalAlignment {
      case .left, .leading, .fill: content.minX
      case .right, .trailing: content.maxX - w
      case .center: content.midX - w / 2
      }
    }
    func y(_ h: CGFloat) -> CGFloat {
      switch contentVerticalAlignment {
      case .top, .fill: content.minY
      case .bottom: content.maxY - h
      case .center: content.midY - h / 2
      }
    }
    if stacked {
      var t = titleSize(room.width)
      t.height = min(t.height, max(0, room.height - pic.height - p))
      let top = y(pic.height + p + t.height), below = configuration!.imagePlacement == .bottom
      return (
        CGRect(x: x(pic.width), y: below ? top + t.height + p : top, width: pic.width, height: pic.height),
        CGRect(x: x(t.width), y: below ? top : top + pic.height + p, width: t.width, height: t.height))
    }
    var t = titleSize(room.width - pic.width - p)
    t = CGSize(width: min(t.width, max(0, room.width - pic.width - p)), height: min(t.height, room.height))
    if contentHorizontalAlignment == .fill { t.width = max(0, room.width - pic.width - p) }
    let fillY = contentVerticalAlignment == .fill, left = x(pic.width + p + t.width), after = configuration?.imagePlacement == .trailing
    if fillY { pic.height = room.height; t.height = room.height }
    if contentHorizontalAlignment == .fill, t.width <= 0 { pic.width = room.width }
    return (
      CGRect(x: after ? left + t.width + p : left, y: y(pic.height), width: pic.width, height: pic.height),
      CGRect(x: after ? left : left + pic.width + p, y: y(t.height), width: t.width, height: t.height))
  }
  /// Insets move a part by half their difference when it is centred, and by the whole at an edge.
  private func nudge(_ r: CGRect, _ i: UIEdgeInsets) -> CGRect {
    guard i != .zero else { return r }
    let dx: CGFloat = switch contentHorizontalAlignment {
      case .left, .leading, .fill: i.left
      case .right, .trailing: -i.right
      case .center: (i.left - i.right) / 2
    }
    let dy: CGFloat = switch contentVerticalAlignment {
      case .top, .fill: i.top
      case .bottom: -i.bottom
      case .center: (i.top - i.bottom) / 2
    }
    return r.offsetBy(dx: dx, dy: dy)
  }
  open func imageRect(forContentRect c: CGRect) -> CGRect { nudge(place(c).image, imageEdgeInsets) }
  open func titleRect(forContentRect c: CGRect) -> CGRect { nudge(place(c).title, titleEdgeInsets) }

  open override func layoutSubviews() {
    super.layoutSubviews()
    backView?.frame = backgroundRect(forBounds: bounds)
    let c = contentRect(forBounds: bounds), k = ScreenInfo.scale
    func whole(_ r: CGRect) -> CGRect { CGRect(x: (r.minX * k).rounded() / k, y: (r.minY * k).rounded() / k, width: r.width, height: r.height) }
    // Centre and bounds, since either part may carry a transform.
    func put(_ v: UIView, _ r: CGRect) {
      let r = whole(r)
      if v.bounds.size != r.size { v.bounds = CGRect(origin: .zero, size: r.size) }
      v.center = CGPoint(x: r.midX, y: r.midY)
    }
    if let v = madeImage, !v.isHidden { put(v, imageRect(forContentRect: c)) }
    if let l = madeLabel, !l.isHidden { put(l, titleRect(forContentRect: c)) }
    if let c = configuration {
      let r: CGFloat = switch c.cornerStyle {
        case .capsule: min(bounds.width, bounds.height) / 2
        case .small: 5
        case .large: 10
        case .fixed: c.background.cornerRadius
        default: 7
      }
      layer.cornerRadius = min(r, min(bounds.width, bounds.height) / 2)
    }
  }
}
public struct NSDirectionalRectEdge: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let top = Self(rawValue: 1)
  public static let leading = Self(rawValue: 2)
  public static let bottom = Self(rawValue: 4)
  public static let trailing = Self(rawValue: 8)
  public static let all = Self(rawValue: 15)
}
public struct UIBackgroundConfiguration {
  public var backgroundColor: UIColor?
  public var cornerRadius: CGFloat = 7
  public var strokeColor: UIColor?
  public var strokeWidth: CGFloat = 0
  public init() {}
  public static func clear() -> Self { Self() }
}

// MARK: - Slider, switch, progress, spinner

@preconcurrency @MainActor open class UISlider: UIControl {
  private var now: Float = 0
  open var value: Float { get { now } set { setValue(newValue, animated: false) } }
  open var minimumValue: Float = 0 { didSet { value = now } }
  open var maximumValue: Float = 1 { didSet { value = now } }
  open var isContinuous = true
  open var minimumTrackTintColor: UIColor? { didSet { colour() } }
  open var maximumTrackTintColor: UIColor? { didSet { colour() } }
  open var thumbTintColor: UIColor? { didSet { colour() } }
  private let low = CALayer(), high = CALayer(), thumb = CALayer()
  private var grab: CGFloat = 0
  private let size: CGFloat = 28

  public override init(frame: CGRect) { super.init(frame: frame); build() }
  public required init?(coder: NSCoder) { super.init(coder: coder); build() }
  private func build() {
    accessibilityTraits = .adjustable
    isAccessibilityElement = true
    for l in [high, low, thumb] { layer.addSublayer(l) }
    thumb.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    thumb.cornerRadius = size / 2
    (thumb.shadowColor, thumb.shadowOpacity, thumb.shadowRadius, thumb.shadowOffset) = (CGColor(gray: 0, alpha: 1), 0.25, 3, CGSize(width: 0, height: 2))
    colour()
  }
  private func colour() {
    low.backgroundColor = (minimumTrackTintColor ?? tintColor).cgColor
    high.backgroundColor = (maximumTrackTintColor ?? .systemFill).cgColor
    thumb.backgroundColor = (thumbTintColor ?? .white).cgColor
  }
  open override func tintColorDidChange() { super.tintColorDidChange(); colour() }
  open func setValue(_ v: Float, animated: Bool) {
    now = min(max(minimumValue, maximumValue), max(minimumValue, v))
    CATransaction.begin()
    if animated { CATransaction.setAnimationDuration(0.2) } else { CATransaction.setDisableActions(true) }
    place()
    CATransaction.commit()
  }
  private var fraction: CGFloat { maximumValue > minimumValue ? CGFloat((now - minimumValue) / (maximumValue - minimumValue)) : 0 }
  open func trackRect(forBounds b: CGRect) -> CGRect { CGRect(x: b.minX + 2, y: b.midY - 2, width: b.width - 4, height: 4) }
  open func thumbRect(forBounds b: CGRect, trackRect r: CGRect, value: Float) -> CGRect {
    let f = maximumValue > minimumValue ? CGFloat((value - minimumValue) / (maximumValue - minimumValue)) : 0
    return CGRect(x: b.minX + (b.width - size) * f, y: b.midY - size / 2, width: size, height: size)
  }
  private func place() {
    let t = trackRect(forBounds: bounds), k = thumbRect(forBounds: bounds, trackRect: t, value: now)
    high.frame = t
    low.frame = CGRect(x: t.minX, y: t.minY, width: max(0, k.midX - t.minX), height: t.height)
    (high.cornerRadius, low.cornerRadius) = (2, 2)
    thumb.position = CGPoint(x: k.midX, y: k.midY)
  }
  open override func layoutSubviews() {
    super.layoutSubviews()
    setValue(now, animated: false)
  }
  open override var intrinsicContentSize: CGSize { CGSize(width: -1, height: 34) }
  open override func sizeThatFits(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: 34) }
  open override func beginTracking(_ t: UITouch, with event: UIEvent?) -> Bool {
    let x = t.location(in: self).x
    grab = x - thumb.position.x
    // With a mouse, pressing on the track brings the knob along.
    if abs(grab) > size * 0.8 { grab = 0; drag(x) }
    return true
  }
  open override func continueTracking(_ t: UITouch, with event: UIEvent?) -> Bool { drag(t.location(in: self).x); return true }
  private func drag(_ x: CGFloat) {
    let f = Float(min(1, max(0, (x - grab - size / 2) / max(1, bounds.width - size))))
    let v = minimumValue + f * (maximumValue - minimumValue)
    guard v != now else { return }
    setValue(v, animated: false)
    if isContinuous { sendActions(for: .valueChanged) }
  }
  open override func endTracking(_ t: UITouch?, with event: UIEvent?) { if !isContinuous { sendActions(for: .valueChanged) } }
  open override func accessibilityIncrement() { value += (maximumValue - minimumValue) / 10; sendActions(for: .valueChanged) }
  open override func accessibilityDecrement() { value -= (maximumValue - minimumValue) / 10; sendActions(for: .valueChanged) }
}

@preconcurrency @MainActor open class UISwitch: UIControl {
  private var on = false
  open var isOn: Bool { get { on } set { setOn(newValue, animated: false) } }
  open var onTintColor: UIColor? { didSet { show() } }
  open var thumbTintColor: UIColor? { didSet { show() } }
  private let knob = CALayer()
  public override init(frame: CGRect) {
    super.init(frame: CGRect(origin: frame.origin, size: CGSize(width: 51, height: 31)))
    build()
  }
  public required init?(coder: NSCoder) { super.init(coder: coder); build() }
  private func build() {
    isAccessibilityElement = true
    accessibilityTraits = [.button, .toggleButton]
    layer.addSublayer(knob)
    layer.cornerRadius = 15.5
    knob.bounds = CGRect(x: 0, y: 0, width: 27, height: 27)
    knob.cornerRadius = 13.5
    show()
  }
  private func show() {
    layer.backgroundColor = (on ? onTintColor ?? .systemGreen : .systemFill).cgColor
    knob.backgroundColor = (thumbTintColor ?? .white).cgColor
    knob.position = CGPoint(x: on ? 35.5 : 15.5, y: 15.5)
  }
  open func setOn(_ v: Bool, animated: Bool) {
    on = v
    if animated { UIView.animate(withDuration: 0.2) { self.show() } } else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      show()
      CATransaction.commit()
    }
  }
  open override var intrinsicContentSize: CGSize { CGSize(width: 51, height: 31) }
  open override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }
  open override func endTracking(_ t: UITouch?, with event: UIEvent?) {
    setOn(!on, animated: true)
    sendActions(for: .valueChanged)
  }
}

@preconcurrency @MainActor open class UIProgressView: UIView {
  public enum Style: Int, Sendable { case `default`, bar }
  private let bar = CALayer()
  open var progress: Float = 0 { didSet { setNeedsLayout() } }
  open var progressTintColor: UIColor? { didSet { setNeedsLayout() } }
  open var trackTintColor: UIColor? { didSet { setNeedsLayout() } }
  public override init(frame: CGRect) { super.init(frame: frame); layer.addSublayer(bar) }
  public required init?(coder: NSCoder) { super.init(coder: coder); layer.addSublayer(bar) }
  public convenience init(progressViewStyle: Style) { self.init(frame: .zero) }
  open func setProgress(_ p: Float, animated: Bool) {
    progress = p
    guard animated else { return }
    UIView.animate(withDuration: 0.25) { self.layoutIfNeeded() }
  }
  open override func layoutSubviews() {
    layer.backgroundColor = (trackTintColor ?? .systemFill).cgColor
    layer.cornerRadius = bounds.height / 2
    bar.cornerRadius = bounds.height / 2
    bar.backgroundColor = (progressTintColor ?? tintColor).cgColor
    bar.frame = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(min(1, max(0, progress))), height: bounds.height)
  }
  open override var intrinsicContentSize: CGSize { CGSize(width: -1, height: 4) }
  open override func sizeThatFits(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: 4) }
}

@preconcurrency @MainActor open class UIActivityIndicatorView: UIView {
  public enum Style: Int, Sendable { case medium = 100, large = 101 }
  open var style: Style { didSet { build() } }
  open var color: UIColor! = .systemGray { didSet { build() } }
  open var hidesWhenStopped = true { didSet { isHidden = hidesWhenStopped && !isAnimating } }
  public private(set) var isAnimating = false
  private let wheel = CALayer()
  private var side: CGFloat { style == .large ? 37 : 20 }
  public init(style: Style) {
    self.style = style
    super.init(frame: CGRect(x: 0, y: 0, width: style == .large ? 37 : 20, height: style == .large ? 37 : 20))
    build()
    isHidden = true
  }
  public required init?(coder: NSCoder) {
    style = .medium
    super.init(coder: coder)
    build()
    isHidden = true
  }
  private func build() {
    if wheel.superlayer == nil { layer.addSublayer(wheel) }
    wheel.sublayers = (0..<8).map { i in
      let l = CALayer(), w = side * 0.11, a = CGFloat(i) * .pi / 4
      l.bounds = CGRect(x: 0, y: 0, width: w, height: side * 0.28)
      l.cornerRadius = w / 2
      l.backgroundColor = color.cgColor
      l.opacity = 0.25 + 0.75 * Float(i) / 7
      l.position = CGPoint(x: side / 2 + sin(a) * side * 0.36, y: side / 2 - cos(a) * side * 0.36)
      l.setAffineTransform(CGAffineTransform(rotationAngle: a))
      return l
    }
    wheel.bounds = CGRect(x: 0, y: 0, width: side, height: side)
    setNeedsLayout()
  }
  open override func layoutSubviews() { wheel.position = CGPoint(x: bounds.midX, y: bounds.midY) }
  open override var intrinsicContentSize: CGSize { CGSize(width: side, height: side) }
  open override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }
  open func startAnimating() {
    isAnimating = true
    isHidden = false
    spin()
  }
  private func spin() {
    guard isAnimating, window != nil, wheel.animation(forKey: "spin") == nil else { return }
    let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
    a.values = (0...8).map { NSNumber(value: Double($0) * .pi / 4) }
    a.calculationMode = .discrete
    a.duration = 0.8
    a.repeatCount = .infinity
    wheel.add(a, forKey: "spin")
  }
  open override func didMoveToWindow() { super.didMoveToWindow(); spin() }
  open func stopAnimating() {
    isAnimating = false
    wheel.removeAnimation(forKey: "spin")
    if hidesWhenStopped { isHidden = true }
  }
}

// MARK: - Glass and blur

open class UIVisualEffect: NSObject, @unchecked Sendable {}
public final class UIBlurEffect: UIVisualEffect, @unchecked Sendable {
  public enum Style: Int, Sendable {
    case extraLight, light, dark, regular = 4, prominent, systemUltraThinMaterial, systemThinMaterial, systemMaterial, systemThickMaterial, systemChromeMaterial
    case systemUltraThinMaterialLight, systemThinMaterialLight, systemMaterialLight, systemThickMaterialLight, systemChromeMaterialLight
    case systemUltraThinMaterialDark, systemThinMaterialDark, systemMaterialDark, systemThickMaterialDark, systemChromeMaterialDark
  }
  let style: Style
  public init(style: Style) { self.style = style }
}
/// Its contents are drawn as they are, without taking colour from behind.
public final class UIVibrancyEffect: UIVisualEffect, @unchecked Sendable {
  public init(blurEffect: UIBlurEffect) {}
}
public final class UIGlassEffect: UIVisualEffect, @unchecked Sendable {
  public enum Style: Int, Sendable { case regular, clear }
  let style: Style
  public var isInteractive = false
  public var tintColor: UIColor?
  public init(style: Style) { self.style = style }
  public override convenience init() { self.init(style: .regular) }
}
@preconcurrency @MainActor open class UIVisualEffectView: UIView {
  open var effect: UIVisualEffect? { didSet { show() } }
  public let contentView = UIView()
  public init(effect: UIVisualEffect?) {
    self.effect = effect
    super.init(frame: .zero)
    addSubview(contentView)
    show()
  }
  public required init?(coder: NSCoder) { super.init(coder: coder); addSubview(contentView) }
  open override func layoutSubviews() { contentView.frame = bounds }
  private func show() {
    var blur: CGFloat = 0, fill: UIColor?
    if let b = effect as? UIBlurEffect {
      let n = b.style.rawValue
      let dark = b.style == .dark || n >= 16 || n >= 4 && n <= 10 && UITraitCollection.current.userInterfaceStyle == .dark
      let thickness = n < 6 ? 0.45 : [0.3, 0.45, 0.6, 0.78, 0.7][(n - 6) % 5]
      blur = n < 6 ? 20 : 24
      fill = UIColor(white: dark ? 0.11 : 0.97, alpha: thickness)
    } else if let g = effect as? UIGlassEffect {
      blur = g.style == .clear ? 6 : 14
      fill = g.tintColor?.withAlphaComponent(0.45) ?? UIColor(white: UITraitCollection.current.userInterfaceStyle == .dark ? 0.2 : 1, alpha: g.style == .clear ? 0.12 : 0.3)
    }
    layer._backdropBlur = blur
    layer.backgroundColor = fill?.cgColor
  }
  override func traitsChanged(_ old: UITraitCollection) { super.traitsChanged(old); show() }
}
