import Foundation

public struct CAShapeLayerFillRule: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let nonZero = Self(rawValue: "non-zero")
  public static let evenOdd = Self(rawValue: "even-odd")
}
public struct CAShapeLayerLineCap: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let butt = Self(rawValue: "butt")
  public static let round = Self(rawValue: "round")
  public static let square = Self(rawValue: "square")
}
public struct CAShapeLayerLineJoin: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let miter = Self(rawValue: "miter")
  public static let round = Self(rawValue: "round")
  public static let bevel = Self(rawValue: "bevel")
}

open class CAShapeLayer: CALayer {
  private var shape = ShapeState()
  private var raster: ShapeRaster?

  private func set(_ key: String, _ body: () -> Void) {
    raster = nil
    change(key, body)
  }
  public var path: CGPath? {
    get { shape.path }
    set {
      if newValue == nil && shape.path == nil { return }
      // An equal path keeps its picture.
      if let new = newValue, let old = shape.path, new == old { return }
      let copy = newValue?.copy()
      raster = nil
      touch()
      shape.path = copy
    }
  }
  public var fillColor: CGColor? {
    get { shape.fillColor }
    set { if newValue != shape.fillColor { set("fillColor") { shape.fillColor = newValue } } }
  }
  public var fillRule: CAShapeLayerFillRule {
    get { shape.fillRule }
    set { if newValue != shape.fillRule { set("fillRule") { shape.fillRule = newValue } } }
  }
  public var strokeColor: CGColor? {
    get { shape.strokeColor }
    set { if newValue != shape.strokeColor { set("strokeColor") { shape.strokeColor = newValue } } }
  }
  public var strokeStart: CGFloat {
    get { shape.strokeStart }
    set { if newValue != shape.strokeStart { set("strokeStart") { shape.strokeStart = newValue } } }
  }
  public var strokeEnd: CGFloat {
    get { shape.strokeEnd }
    set { if newValue != shape.strokeEnd { set("strokeEnd") { shape.strokeEnd = newValue } } }
  }
  public var lineWidth: CGFloat {
    get { shape.lineWidth }
    set { if newValue != shape.lineWidth { set("lineWidth") { shape.lineWidth = newValue } } }
  }
  public var miterLimit: CGFloat {
    get { shape.miterLimit }
    set { if newValue != shape.miterLimit { set("miterLimit") { shape.miterLimit = newValue } } }
  }
  public var lineCap: CAShapeLayerLineCap {
    get { shape.lineCap }
    set { if newValue != shape.lineCap { set("lineCap") { shape.lineCap = newValue } } }
  }
  public var lineJoin: CAShapeLayerLineJoin {
    get { shape.lineJoin }
    set { if newValue != shape.lineJoin { set("lineJoin") { shape.lineJoin = newValue } } }
  }
  public var lineDashPhase: CGFloat {
    get { shape.lineDashPhase }
    set { if newValue != shape.lineDashPhase { set("lineDashPhase") { shape.lineDashPhase = newValue } } }
  }
  public var lineDashPattern: [NSNumber]? {
    get { shape.lineDashPattern?.map { NSNumber(value: Double($0)) } }
    set {
      let new = newValue?.map { CGFloat($0.doubleValue) }
      if new != shape.lineDashPattern { set("lineDashPattern") { shape.lineDashPattern = new } }
    }
  }
  override func animatable(_ key: String) -> Bool {
    switch key {
    case "fillColor", "strokeColor", "strokeStart", "strokeEnd", "lineWidth", "miterLimit", "lineDashPhase":
      return true
    default: return super.animatable(key)
    }
  }
  open override func _copyState(from layer: CALayer) {
    super._copyState(from: layer)
    if let l = layer as? CAShapeLayer { (shape, raster) = (l.shape, l.raster) }
  }
  open override func _fill(_ node: AnyObject, model: CALayer) {
    guard shape.path != nil, let node = node as? RenderNode else { return }
    let r = raster ?? ShapeRaster(shape)
    raster = r
    // A copy that did not change the geometry gives its bitmaps back to the layer.
    if model !== self, let m = model as? CAShapeLayer, m.raster == nil, animationsLeaveShape(model) { m.raster = r }
    node.content = .shape(r)
  }
  private func animationsLeaveShape(_ model: CALayer) -> Bool {
    !model.animations.contains { _, a in
      guard let p = a as? CAPropertyAnimation else { return !(a is CATransition) }
      return ["path", "fillColor", "strokeColor", "strokeStart", "strokeEnd", "lineWidth", "lineDashPhase", "miterLimit"]
        .contains(p.keyPath)
    }
  }
  open override func value(forKeyPath key: String) -> Any? {
    switch key {
    case "path": return path
    case "fillColor": return fillColor
    case "strokeColor": return strokeColor
    case "strokeStart": return strokeStart
    case "strokeEnd": return strokeEnd
    case "lineWidth": return lineWidth
    case "miterLimit": return miterLimit
    case "lineDashPhase": return lineDashPhase
    case "lineDashPattern": return lineDashPattern
    default: return super.value(forKeyPath: key)
    }
  }
  open override func setValue(_ value: Any?, forKeyPath key: String) {
    func n(_ old: CGFloat) -> CGFloat { value.flatMap(AnimValue.number).map { CGFloat($0) } ?? old }
    switch key {
    case "path": path = value as? CGPath
    case "fillColor": fillColor = (value as? CGColorConvertible)?.cgColor
    case "strokeColor": strokeColor = (value as? CGColorConvertible)?.cgColor
    case "strokeStart": strokeStart = n(strokeStart)
    case "strokeEnd": strokeEnd = n(strokeEnd)
    case "lineWidth": lineWidth = n(lineWidth)
    case "miterLimit": miterLimit = n(miterLimit)
    case "lineDashPhase": lineDashPhase = n(lineDashPhase)
    case "lineDashPattern": lineDashPattern = value as? [NSNumber]
    default: super.setValue(value, forKeyPath: key)
    }
  }
}

public struct CAGradientLayerType: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let axial = Self(rawValue: "axial")
  public static let radial = Self(rawValue: "radial")
  public static let conic = Self(rawValue: "conic")
}

open class CAGradientLayer: CALayer {
  private var gradient = GradientState()
  public var colors: [Any]? {
    get { gradient.colors.isEmpty ? nil : gradient.colors }
    set {
      let new = (newValue ?? []).compactMap { ($0 as? CGColorConvertible)?.cgColor }
      if new != gradient.colors { change("colors") { gradient.colors = new } }
    }
  }
  public var locations: [NSNumber]? {
    get { gradient.locations?.map { NSNumber(value: Double($0)) } }
    set {
      let new = newValue?.map { CGFloat($0.doubleValue) }
      if new != gradient.locations { change("locations") { gradient.locations = new } }
    }
  }
  public var startPoint: CGPoint {
    get { gradient.startPoint }
    set { if newValue != gradient.startPoint { change("startPoint") { gradient.startPoint = newValue } } }
  }
  public var endPoint: CGPoint {
    get { gradient.endPoint }
    set { if newValue != gradient.endPoint { change("endPoint") { gradient.endPoint = newValue } } }
  }
  public var type: CAGradientLayerType {
    get { gradient.type }
    set { gradient.type = newValue; touch() }
  }
  override func animatable(_ key: String) -> Bool {
    ["colors", "locations", "startPoint", "endPoint"].contains(key) || super.animatable(key)
  }
  open override func _copyState(from layer: CALayer) {
    super._copyState(from: layer)
    if let l = layer as? CAGradientLayer { gradient = l.gradient }
  }
  open override func _fill(_ node: AnyObject, model: CALayer) {
    if !gradient.colors.isEmpty { (node as? RenderNode)?.content = .gradient(gradient) }
  }
  open override func value(forKeyPath key: String) -> Any? {
    switch key {
    case "colors": return colors
    case "locations": return locations
    case "startPoint": return startPoint
    case "endPoint": return endPoint
    case "startPoint.x": return startPoint.x
    case "startPoint.y": return startPoint.y
    case "endPoint.x": return endPoint.x
    case "endPoint.y": return endPoint.y
    default: return super.value(forKeyPath: key)
    }
  }
  open override func setValue(_ value: Any?, forKeyPath key: String) {
    func n(_ old: CGFloat) -> CGFloat { value.flatMap(AnimValue.number).map { CGFloat($0) } ?? old }
    switch key {
    case "colors": colors = value as? [Any]
    case "locations": locations = (value as? [Any])?.compactMap(AnimValue.number).map { NSNumber(value: $0) }
    case "startPoint": startPoint = value as? CGPoint ?? startPoint
    case "endPoint": endPoint = value as? CGPoint ?? endPoint
    case "startPoint.x": startPoint.x = n(startPoint.x)
    case "startPoint.y": startPoint.y = n(startPoint.y)
    case "endPoint.x": endPoint.x = n(endPoint.x)
    case "endPoint.y": endPoint.y = n(endPoint.y)
    default: super.setValue(value, forKeyPath: key)
    }
  }
}

// MARK: - Key paths

extension CALayer {
  /// Subclasses of the layer extend this table in their own overrides.
  func baseValue(_ key: String) -> Any? {
    switch key {
    case "bounds": return bounds
    case "bounds.origin": return bounds.origin
    case "bounds.origin.x": return bounds.origin.x
    case "bounds.origin.y": return bounds.origin.y
    case "bounds.size": return bounds.size
    case "bounds.size.width": return bounds.size.width
    case "bounds.size.height": return bounds.size.height
    case "position": return position
    case "position.x": return position.x
    case "position.y": return position.y
    case "zPosition": return zPosition
    case "anchorPoint": return anchorPoint
    case "anchorPoint.x": return anchorPoint.x
    case "anchorPoint.y": return anchorPoint.y
    case "anchorPointZ": return anchorPointZ
    case "transform": return transform
    case "sublayerTransform": return sublayerTransform
    case "opacity": return opacity
    case "hidden": return isHidden
    case "masksToBounds": return masksToBounds
    case "backgroundColor": return backgroundColor
    case "cornerRadius": return cornerRadius
    case "borderWidth": return borderWidth
    case "borderColor": return borderColor
    case "shadowColor": return shadowColor
    case "shadowOpacity": return shadowOpacity
    case "shadowOffset": return shadowOffset
    case "shadowOffset.width": return shadowOffset.width
    case "shadowOffset.height": return shadowOffset.height
    case "shadowRadius": return shadowRadius
    case "shadowPath": return shadowPath
    case "contents": return contents
    case "contentsRect": return contentsRect
    case "contentsScale": return contentsScale
    default:
      let sub = key.hasPrefix("sublayerTransform.")
      guard sub || key.hasPrefix("transform.") else { return nil }
      let p = TransformParts(sub ? sublayerTransform : transform)
      switch String(key.drop { $0 != "." }.dropFirst()) {
      case "rotation", "rotation.z": return p.rotation.z
      case "rotation.x": return p.rotation.x
      case "rotation.y": return p.rotation.y
      case "scale": return (p.scale.x + p.scale.y) / 2
      case "scale.x": return p.scale.x
      case "scale.y": return p.scale.y
      case "scale.z": return p.scale.z
      case "translation": return CGSize(width: p.translation.x, height: p.translation.y)
      case "translation.x": return p.translation.x
      case "translation.y": return p.translation.y
      case "translation.z": return p.translation.z
      default: return nil
      }
    }
  }
  func setBaseValue(_ value: Any?, _ key: String) {
    guard key != "contents" else { contents = value; return }
    let number = value.flatMap(AnimValue.number)
    func n(_ old: CGFloat) -> CGFloat { number.map { CGFloat($0) } ?? old }
    switch key {
    case "bounds": bounds = value as? CGRect ?? bounds
    case "bounds.origin": bounds.origin = value as? CGPoint ?? bounds.origin
    case "bounds.origin.x": bounds.origin.x = n(bounds.origin.x)
    case "bounds.origin.y": bounds.origin.y = n(bounds.origin.y)
    case "bounds.size": bounds.size = value as? CGSize ?? bounds.size
    case "bounds.size.width": bounds.size.width = n(bounds.size.width)
    case "bounds.size.height": bounds.size.height = n(bounds.size.height)
    case "position": position = value as? CGPoint ?? position
    case "position.x": position.x = n(position.x)
    case "position.y": position.y = n(position.y)
    case "zPosition": zPosition = n(zPosition)
    case "anchorPoint": anchorPoint = value as? CGPoint ?? anchorPoint
    case "anchorPoint.x": anchorPoint.x = n(anchorPoint.x)
    case "anchorPoint.y": anchorPoint.y = n(anchorPoint.y)
    case "anchorPointZ": anchorPointZ = n(anchorPointZ)
    case "transform":
      if let m = value as? CGAffineTransform { setAffineTransform(m) } else { transform = value as? CATransform3D ?? CATransform3DIdentity }
    case "sublayerTransform": sublayerTransform = value as? CATransform3D ?? CATransform3DIdentity
    case "opacity": opacity = number.map { Float($0) } ?? opacity
    case "hidden": isHidden = number.map { $0 != 0 } ?? isHidden
    case "masksToBounds": masksToBounds = number.map { $0 != 0 } ?? masksToBounds
    case "backgroundColor": backgroundColor = (value as? CGColorConvertible)?.cgColor
    case "cornerRadius": cornerRadius = n(cornerRadius)
    case "borderWidth": borderWidth = n(borderWidth)
    case "borderColor": borderColor = (value as? CGColorConvertible)?.cgColor
    case "shadowColor": shadowColor = (value as? CGColorConvertible)?.cgColor
    case "shadowOpacity": shadowOpacity = number.map { Float($0) } ?? shadowOpacity
    case "shadowOffset": shadowOffset = value as? CGSize ?? shadowOffset
    case "shadowOffset.width": shadowOffset.width = n(shadowOffset.width)
    case "shadowOffset.height": shadowOffset.height = n(shadowOffset.height)
    case "shadowRadius": shadowRadius = n(shadowRadius)
    case "shadowPath": shadowPath = value as? CGPath
    case "contentsRect": contentsRect = value as? CGRect ?? contentsRect
    case "contentsScale": contentsScale = n(contentsScale)
    default:
      let sub = key.hasPrefix("sublayerTransform.")
      guard sub || key.hasPrefix("transform.") else { return }
      var p = TransformParts(sub ? sublayerTransform : transform)
      switch String(key.drop { $0 != "." }.dropFirst()) {
      case "rotation", "rotation.z": p.rotation.z = n(p.rotation.z)
      case "rotation.x": p.rotation.x = n(p.rotation.x)
      case "rotation.y": p.rotation.y = n(p.rotation.y)
      case "scale":
        let k = n(1)
        p.scale = (k, k, k)
      case "scale.x": p.scale.x = n(p.scale.x)
      case "scale.y": p.scale.y = n(p.scale.y)
      case "scale.z": p.scale.z = n(p.scale.z)
      case "translation":
        if let v = value as? CGSize { (p.translation.x, p.translation.y) = (v.width, v.height) }
        if let v = value as? CGPoint { (p.translation.x, p.translation.y) = (v.x, v.y) }
      case "translation.x": p.translation.x = n(p.translation.x)
      case "translation.y": p.translation.y = n(p.translation.y)
      case "translation.z": p.translation.z = n(p.translation.z)
      default: return
      }
      if sub { sublayerTransform = p.matrix } else { transform = p.matrix }
    }
  }
}
