import CoreGraphics
import Foundation
import ImageIO
import Metal
import UIKit

nonisolated(unsafe) var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
  checks += 1
  if !ok { failures += 1; print("FAILED line \(line): \(what)") }
}
func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.51) -> Bool { abs(a - b) <= e }
func near(_ a: CGRect, _ b: CGRect, _ e: CGFloat = 0.51) -> Bool {
  near(a.minX, b.minX, e) && near(a.minY, b.minY, e) && near(a.width, b.width, e) && near(a.height, b.height, e)
}
let folder = ProcessInfo.processInfo.environment["SD_OUT"].map { $0 + "/tests" } ?? "."
func save(_ i: CGImage, _ name: String) { try! UIImage(cgImage: i).pngData()!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png")) }

/// A window without a screen, and a clock that the test moves.
@MainActor final class Stage {
  let host: HostWindow, controller: UIViewController
  var view: UIView { controller.view }
  var now: Double { didSet { _caMediaTimeOverride = now } }
  init(_ size: CGSize, scale: CGFloat = 2, _ c: UIViewController? = nil) {
    now = 1000
    _caMediaTimeOverride = now
    controller = c ?? UIViewController()
    host = HostWindow(rootViewController: controller, size: size, scale: scale)
    host.presents = false
    frame()
  }
  func frame(_ n: Int = 1, dt: Double = 1 / 60) {
    for _ in 0..<n {
      now += dt
      _ = RunLoop.main.run(mode: .default, before: Date())
      host.frame(time: now)
    }
  }
  func run(_ seconds: Double) { frame(Int((seconds * 60).rounded())) }
  func down(_ x: CGFloat, _ y: CGFloat, id: Int = 1) { host.touchBegan(id: id, point: CGPoint(x: x, y: y)) }
  func move(_ x: CGFloat, _ y: CGFloat, id: Int = 1) { host.touchMoved(id: id, point: CGPoint(x: x, y: y)) }
  func up(_ x: CGFloat, _ y: CGFloat, id: Int = 1) { host.touchEnded(id: id, point: CGPoint(x: x, y: y)) }
  func tap(_ x: CGFloat, _ y: CGFloat) { down(x, y); frame(); up(x, y); frame() }
  /// Drags in steps of one frame.
  func drag(_ a: CGPoint, _ b: CGPoint, frames: Int = 10, lift: Bool = true) {
    down(a.x, a.y)
    for i in 1...frames { frame(); let k = CGFloat(i) / CGFloat(frames); move(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k) }
    if lift { frame(); up(b.x, b.y) }
  }
  /// Saves what the GPU and the CPU make of the window, and returns how far they are apart (excluding `gpuOnly` point rects).
  @discardableResult func picture(_ name: String, excluding gpuOnly: [CGRect] = []) -> Double {
    frame()
    let cpu = host.snapshot()
    save(cpu, name + "-cpu")
    guard let t = host.texture else { check(false, "no GPU picture"); return 255 }
    metalSavePNG(t, to: "\(folder)/\(name)-gpu.png")
    var g = [UInt8](repeating: 0, count: t.width * t.height * 4)
    t.getBytes(&g, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    guard cpu.width == t.width, cpu.height == t.height else { check(false, "sizes differ"); return 255 }
    var c = [UInt8](repeating: 0, count: g.count)
    CGContext(data: &c, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: t.width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
      .draw(cpu, in: CGRect(x: 0, y: 0, width: t.width, height: t.height))
    let s = host.scale
    let skip = gpuOnly.map { CGRect(x: $0.minX * s, y: $0.minY * s, width: $0.width * s, height: $0.height * s) }
    var sum = 0, count = 0
    for y in 0..<t.height {
      for x in 0..<t.width {
        let p = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
        if skip.contains(where: { $0.contains(p) }) { continue }
        let i = (y * t.width + x) * 4
        sum += abs(Int(g[i]) - Int(c[i])) + abs(Int(g[i + 1]) - Int(c[i + 1])) + abs(Int(g[i + 2]) - Int(c[i + 2]))
        count += 3
      }
    }
    return count > 0 ? Double(sum) / Double(count) : 0
  }
}
