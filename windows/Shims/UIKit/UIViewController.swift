import Foundation

public enum UIModalPresentationStyle: Int, Sendable {
  case automatic = -2, none = -1, fullScreen = 0, pageSheet, formSheet, currentContext, custom, overFullScreen, overCurrentContext, popover
}
public enum UIModalTransitionStyle: Int, Sendable { case coverVertical, flipHorizontal, crossDissolve, partialCurl }
public enum UIStatusBarStyle: Int, Sendable { case `default`, lightContent, darkContent = 3 }
@preconcurrency @MainActor public protocol UIViewControllerTransitionCoordinator: AnyObject {}

@preconcurrency @MainActor open class UIViewController: UIResponder {
  private var loaded: UIView?
  open var title: String?
  public private(set) weak var parent: UIViewController?
  public private(set) var children = [UIViewController]()
  open var additionalSafeAreaInsets = UIEdgeInsets.zero { didSet { loaded?.safeAreaMayHaveChanged() } }
  open var modalPresentationStyle = UIModalPresentationStyle.automatic
  open var modalTransitionStyle = UIModalTransitionStyle.coverVertical
  open var isModalInPresentation = false
  open var preferredContentSize = CGSize.zero
  open var overrideUserInterfaceStyle = UIUserInterfaceStyle.unspecified
  open var definesPresentationContext = false

  public init(nibName: String?, bundle: Bundle?) { super.init() }
  public required init?(coder: NSCoder) { super.init() }
  public convenience override init() { self.init(nibName: nil, bundle: nil) }

  // MARK: View

  open var view: UIView! {
    get {
      if loaded == nil {
        loadView()
        loaded!.controller = self
        viewDidLoad()
      }
      return loaded
    }
    set {
      loaded?.controller = nil
      loaded = newValue
      newValue?.controller = self
    }
  }
  open var viewIfLoaded: UIView? { loaded }
  open var isViewLoaded: Bool { loaded != nil }
  open func loadViewIfNeeded() { _ = view }
  open func loadView() { loaded = UIView(frame: CGRect(origin: .zero, size: ScreenInfo.size)) }
  open func viewDidLoad() {}
  open func viewWillAppear(_ animated: Bool) {}
  open func viewIsAppearing(_ animated: Bool) {}
  open func viewDidAppear(_ animated: Bool) {}
  open func viewWillDisappear(_ animated: Bool) {}
  open func viewDidDisappear(_ animated: Bool) {}
  open func viewWillLayoutSubviews() {}
  open func viewDidLayoutSubviews() {}
  open func viewSafeAreaInsetsDidChange() {}
  open func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {}
  open func traitCollectionDidChange(_ previous: UITraitCollection?) {}
  open func didReceiveMemoryWarning() {}
  open var traitCollection: UITraitCollection { .current }
  private var showing = false
  func appear(_ on: Bool, _ animated: Bool) {
    guard on != showing else { return }
    showing = on
    if on { viewWillAppear(animated); viewIsAppearing(animated) } else { viewWillDisappear(animated) }
    for c in children { c.appear(on, animated) }
  }
  func appeared(_ on: Bool, _ animated: Bool) {
    if on { viewDidAppear(animated) } else { viewDidDisappear(animated) }
    for c in children { c.appeared(on, animated) }
  }
  open override var next: UIResponder? { loaded?.superview }

  // MARK: Wishes about a phone's screen edges, which a window has none of

  open var prefersStatusBarHidden: Bool { false }
  open var preferredStatusBarStyle: UIStatusBarStyle { .default }
  open var prefersHomeIndicatorAutoHidden: Bool { false }
  open var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [] }
  open var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
  open var shouldAutorotate: Bool { true }
  open var prefersPointerLocked: Bool { false }
  open func setNeedsStatusBarAppearanceUpdate() {}
  open func setNeedsUpdateOfHomeIndicatorAutoHidden() {}
  open func setNeedsUpdateOfScreenEdgesDeferringSystemGestures() {}
  open func setNeedsUpdateOfSupportedInterfaceOrientations() {}

  // MARK: Children

  open func addChild(_ c: UIViewController) {
    guard c.parent !== self else { return }
    c.removeFromParent()
    c.willMove(toParent: self)
    c.parent = self
    children.append(c)
    if showing, c.isViewLoaded, c.view.window != nil { c.appear(true, false) }
  }
  open func removeFromParent() {
    guard let p = parent else { return }
    p.children.removeAll { $0 === self }
    parent = nil
    didMove(toParent: nil)
  }
  open func willMove(toParent p: UIViewController?) {}
  open func didMove(toParent p: UIViewController?) {}

  // MARK: Presenting

  public private(set) var presentedViewController: UIViewController?
  public private(set) weak var presentingViewController: UIViewController?
  public private(set) var isBeingPresented = false
  public private(set) var isBeingDismissed = false
  private var madePresentation: UIPresentationController?
  open var presentationController: UIPresentationController? {
    if madePresentation == nil { madePresentation = UIPresentationController(presentedViewController: self, presenting: presentingViewController) }
    return madePresentation
  }
  var stageView: PresentationStage?

  open func present(_ c: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
    if let top = presentedViewController {
      // As UIKit does for a controller that already shows one, unless that one is on its way out.
      guard top.isBeingDismissed else { NSLog("%@ is already presenting", String(describing: type(of: self))); return }
      top.stageView?.removeFromSuperview()
    }
    var root = self
    while let p = root.parent { root = p }
    guard let w = root.viewIfLoaded?.window else { NSLog("A controller cannot present before its view is in a window"); return }
    presentedViewController = c
    c.presentingViewController = self
    c.isBeingPresented = true
    _ = c.presentationController
    let stage = PresentationStage(c, in: w)
    c.stageView = stage
    w.addSubview(stage)
    c.appear(true, animated)
    stage.layoutIfNeeded()
    stage.enter(animated) {
      c.isBeingPresented = false
      c.appeared(true, animated)
      completion?()
    }
  }
  open func dismiss(animated: Bool, completion: (() -> Void)? = nil) {
    guard let c = presentedViewController else {
      if let p = presentingViewController { p.dismiss(animated: animated, completion: completion) } else { completion?() }
      return
    }
    guard !c.isBeingDismissed else { return }
    if c.presentedViewController != nil { c.dismiss(animated: false) }
    c.isBeingDismissed = true
    c.appear(false, animated)
    let stage = c.stageView
    stage?.leave(animated) { [self] in
      stage?.removeFromSuperview()
      c.isBeingDismissed = false
      c.stageView = nil
      c.presentingViewController = nil
      if presentedViewController === c { presentedViewController = nil }
      c.appeared(false, animated)
      completion?()
    }
  }
  open override func accessibilityPerformEscape() -> Bool { false }
}

@preconcurrency @MainActor public protocol UIAdaptivePresentationControllerDelegate: AnyObject {
  func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool
  func presentationControllerWillDismiss(_ presentationController: UIPresentationController)
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController)
  func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController)
}
extension UIAdaptivePresentationControllerDelegate {
  public func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool { true }
  public func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {}
  public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {}
  public func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {}
}
@preconcurrency @MainActor open class UIPresentationController: NSObject {
  public let presentedViewController: UIViewController
  public private(set) weak var presentingViewController: UIViewController!
  open weak var delegate: UIAdaptivePresentationControllerDelegate?
  public init(presentedViewController c: UIViewController, presenting: UIViewController?) { (presentedViewController, presentingViewController) = (c, presenting) }
  open var presentedView: UIView? { presentedViewController.viewIfLoaded }
  open var containerView: UIView? { presentedViewController.stageView }
  /// The user asks for it to go, by a click beside it or by Escape.
  func userDismiss() {
    let c = presentedViewController
    guard !c.isModalInPresentation, delegate?.presentationControllerShouldDismiss(self) != false else {
      delegate?.presentationControllerDidAttemptToDismiss(self)
      return
    }
    delegate?.presentationControllerWillDismiss(self)
    c.presentingViewController?.dismiss(animated: true) { [self] in delegate?.presentationControllerDidDismiss(self) }
  }
}

/// The darkened window and the place of the presented view in it.
@MainActor final class PresentationStage: UIView {
  private unowned let c: UIViewController
  private let dim = UIView()
  private var sheet: Bool { [.automatic, .pageSheet, .formSheet, .popover].contains(c.modalPresentationStyle) && !(c is UIAlertController) }
  init(_ c: UIViewController, in w: UIWindow) {
    self.c = c
    super.init(frame: w.bounds)
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    dim.backgroundColor = UIColor(white: 0, alpha: 0.45)
    dim.isHidden = !(sheet || c is UIAlertController)
    addSubview(dim)
    addSubview(c.view)
    if sheet {
      c.view.layer.cornerRadius = 14
      c.view.clipsToBounds = true
    }
    accessibilityViewIsModal = true
  }
  required init?(coder: NSCoder) { nil }
  override func layoutSubviews() {
    dim.frame = bounds
    if let a = c as? UIAlertController {
      a.card.place(in: bounds.inset(by: safeAreaInsets))
    } else if sheet {
      let want = c.preferredContentSize, form = c.modalPresentationStyle == .formSheet
      let w = min(bounds.width, want.width > 0 ? want.width : form ? 540 : 780), h = want.height > 0 ? min(want.height, bounds.height - 24) : bounds.height - 24
      let f = CGRect(x: ((bounds.width - w) / 2).rounded(), y: ((bounds.height - h) / 2).rounded(), width: w, height: h)
      if c.view.bounds.size != f.size { c.view.bounds.size = f.size }
      c.view.center = CGPoint(x: f.midX, y: f.midY)
    } else {
      c.view.frame = bounds
    }
  }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    if sheet, let t = touches.first, t.view === dim || t.view === self { c.presentationController?.userDismiss() }
  }
  func enter(_ animated: Bool, _ done: @escaping () -> Void) {
    guard animated else { return done() }
    let v = c.view!
    dim.alpha = 0
    v.alpha = 0
    if c is UIAlertController { v.transform = CGAffineTransform(scaleX: 1.15, y: 1.15) } else if c.modalTransitionStyle == .coverVertical { v.transform = CGAffineTransform(translationX: 0, y: 60) }
    // Its own first state must be on the layers before the change.
    UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut, animations: { [dim] in
      dim.alpha = 1
      v.alpha = 1
      v.transform = .identity
    }) { _ in done() }
  }
  func leave(_ animated: Bool, _ done: @escaping () -> Void) {
    isUserInteractionEnabled = false
    guard animated, window != nil else { return done() }
    let v = c.view!, down = !(c is UIAlertController) && c.modalTransitionStyle == .coverVertical
    UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseIn, animations: { [dim] in
      dim.alpha = 0
      v.alpha = 0
      if down { v.transform = CGAffineTransform(translationX: 0, y: 60) }
    }) { _ in
      v.transform = .identity
      v.alpha = 1
      done()
    }
  }
}

// MARK: - Alerts

@preconcurrency @MainActor public final class UIAlertAction: NSObject {
  public enum Style: Int, Sendable { case `default`, cancel, destructive }
  public let title: String?
  public let style: Style
  public var isEnabled = true { didSet { button?.isEnabled = isEnabled } }
  let handler: ((UIAlertAction) -> Void)?
  weak var button: UIButton?
  public init(title: String?, style: Style, handler: ((UIAlertAction) -> Void)? = nil) { (self.title, self.style, self.handler) = (title, style, handler) }
}
@preconcurrency @MainActor open class UIAlertController: UIViewController {
  public enum Style: Int, Sendable { case actionSheet, alert }
  public private(set) var preferredStyle = Style.alert
  open var message: String? { didSet { rebuild() } }
  open override var title: String? { didSet { rebuild() } }
  public private(set) var actions = [UIAlertAction]()
  public var preferredAction: UIAlertAction? { didSet { rebuild() } }
  let card = AlertCard()
  public convenience init(title: String?, message: String?, preferredStyle: Style) {
    self.init(nibName: nil, bundle: nil)
    self.preferredStyle = preferredStyle
    self.title = title
    self.message = message
    rebuild()
  }
  open func addAction(_ a: UIAlertAction) {
    actions.append(a)
    rebuild()
  }
  open override func loadView() { view = card }
  private func rebuild() { card.show(title, message, actions, preferredAction) { [weak self] in self?.choose($0) } }
  func choose(_ a: UIAlertAction) {
    guard a.isEnabled, !isBeingDismissed, let p = presentingViewController else { return }
    // The handler runs after the alert has gone, so that it may present the next one.
    p.dismiss(animated: true) { a.handler?(a) }
  }
  /// What Return and Escape choose.
  var confirming: UIAlertAction? { preferredAction ?? (actions.count == 1 ? actions[0] : actions.last { $0.style == .default }) }
  var cancelling: UIAlertAction? { actions.first { $0.style == .cancel } ?? (actions.count == 1 ? actions[0] : nil) }
}
@MainActor final class AlertCard: UIView {
  private let head = UILabel(), text = UILabel()
  private var rows = [(UIButton, CALayer)](), upright: CALayer?
  init() {
    super.init(frame: .zero)
    backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : UIColor(white: 0.97, alpha: 1) }
    layer.cornerRadius = 16
    (layer.shadowColor, layer.shadowOpacity, layer.shadowRadius, layer.shadowOffset) = (CGColor(gray: 0, alpha: 1), 0.35, 24, CGSize(width: 0, height: 10))
    head.font = .systemFont(ofSize: 17, weight: .semibold)
    text.font = .systemFont(ofSize: 13)
    for l in [head, text] {
      l.numberOfLines = 0
      l.textAlignment = .center
      addSubview(l)
    }
  }
  required init?(coder: NSCoder) { nil }
  func show(_ title: String?, _ message: String?, _ actions: [UIAlertAction], _ best: UIAlertAction?, _ choose: @escaping (UIAlertAction) -> Void) {
    (head.text, text.text) = (title, message)
    for (b, l) in rows { b.removeFromSuperview(); l.removeFromSuperlayer() }
    // Cancel goes to the left of two and below more.
    var order = actions.filter { $0.style != .cancel }
    let cancel = actions.filter { $0.style == .cancel }
    order = actions.count == 2 ? cancel + order : order + cancel
    rows = order.map { a in
      let b = UIButton(type: .custom), line = CALayer()
      b.setTitle(a.title, for: .normal)
      b.setTitleColor(a.style == .destructive ? .systemRed : .systemBlue, for: .normal)
      b.setTitleColor(.tertiaryLabel, for: .disabled)
      b.titleLabel?.font = .systemFont(ofSize: 17, weight: a === best || best == nil && a.style == .cancel ? .semibold : .regular)
      b.titleLabel?.adjustsFontSizeToFitWidth = true
      b.titleLabel?.minimumScaleFactor = 0.6
      b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
      b.setBackgroundImage(Self.press, for: .highlighted)
      b.isEnabled = a.isEnabled
      b.addAction(UIAction { _ in choose(a) }, for: .touchUpInside)
      a.button = b
      addSubview(b)
      layer.addSublayer(line)
      return (b, line)
    }
    setNeedsLayout()
    superview?.setNeedsLayout()
  }
  private static let press = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image {
    UIColor(white: 0.5, alpha: 0.25).setFill()
    $0.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
  }
  private func measure(_ w: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
    let room = CGSize(width: w - 32, height: .greatestFiniteMagnitude)
    let a = head.text?.isEmpty == false ? head.sizeThatFits(room).height : 0, b = text.text?.isEmpty == false ? text.sizeThatFits(room).height : 0
    return (a, b, 20 + a + (a > 0 && b > 0 ? 4 : 0) + b + 20)
  }
  private var beside: Bool { rows.count == 2 && rows.allSatisfy { ($0.0.titleLabel?.sizeThatFits(.zero).width ?? 0) < 130 } }
  func place(in area: CGRect) {
    let w = min(300, area.width - 24), top = measure(w).2
    let size = CGSize(width: w, height: min(area.height - 8, top + 44 * CGFloat(rows.isEmpty ? 0 : beside ? 1 : rows.count)))
    if bounds.size != size { bounds.size = size }
    center = CGPoint(x: area.midX.rounded(), y: area.midY.rounded())
  }
  override func layoutSubviews() {
    let (a, b, _) = measure(bounds.width), buttons = 44 * CGFloat(rows.isEmpty ? 0 : beside ? 1 : rows.count)
    head.frame = CGRect(x: 16, y: 20, width: bounds.width - 32, height: a)
    // A message too long for the window is cut with an ellipsis rather than covering the buttons.
    let from = 20 + a + (a > 0 && b > 0 ? 4 : 0)
    text.frame = CGRect(x: 16, y: from, width: bounds.width - 32, height: max(0, min(b, bounds.height - buttons - from - 8)))
    let hair = 1 / ScreenInfo.scale
    var y = bounds.height - buttons
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (i, (b, line)) in rows.enumerated() {
      line.backgroundColor = UIColor.separator.cgColor
      if beside {
        b.frame = CGRect(x: bounds.width / 2 * CGFloat(i), y: y, width: bounds.width / 2, height: 44)
        line.frame = i == 0 ? CGRect(x: 0, y: y, width: bounds.width, height: hair) : CGRect(x: bounds.width / 2, y: y, width: hair, height: 44)
      } else {
        b.frame = CGRect(x: 0, y: y, width: bounds.width, height: 44)
        line.frame = CGRect(x: 0, y: y, width: bounds.width, height: hair)
        y += 44
      }
      let last = beside || i == rows.count - 1
      b.layer.cornerRadius = last ? 16 : 0
      b.layer.maskedCorners = !beside ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] : i == 0 ? .layerMinXMaxYCorner : .layerMaxXMaxYCorner
      b.clipsToBounds = last
    }
    CATransaction.commit()
  }
}
