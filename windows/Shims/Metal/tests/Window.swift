// The window test for Windows. Other systems have their own.
import Foundation
import Metal
import WinSDK

/// What the desktop shows of the window.
func capture(_ window: HWND, _ name: String) {
  var r = RECT()
  GetClientRect(window, &r)
  let (w, h) = (Int32(r.right), Int32(r.bottom)), dc = GetDC(window), memory = CreateCompatibleDC(dc), bitmap = CreateCompatibleBitmap(dc, w, h)
  SelectObject(memory, bitmap)
  check(PrintWindow(window, memory, 1 | 2), "PrintWindow")  // client area, with what the GPU drew
  var info = BITMAPINFO(), bytes = [UInt8](repeating: 0, count: Int(w * h) * 4)
  info.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size); (info.bmiHeader.biWidth, info.bmiHeader.biHeight) = (w, -h)
  info.bmiHeader.biPlanes = 1; info.bmiHeader.biBitCount = 32
  GetDIBits(memory, bitmap, 0, UINT(h), &bytes, &info, UINT(DIB_RGB_COLORS))
  DeleteObject(bitmap); DeleteDC(memory); ReleaseDC(window, dc)
  let t = texture(.bgra8Unorm, Int(w), Int(h), .shaderRead)
  t.replace(region: MTLRegionMake2D(0, 0, Int(w), Int(h)), mipmapLevel: 0, withBytes: bytes, bytesPerRow: Int(w) * 4)
  save(t, name)
}

func window() throws {
  let module = GetModuleHandleW(nil)
  let title = "MetalTest".withCString(encodedAs: UTF16.self) { wcsdup($0)! }
  var c = WNDCLASSW()
  c.lpfnWndProc = { DefWindowProcW($0, $1, $2, $3) }; c.hInstance = module; c.lpszClassName = UnsafePointer(title)
  RegisterClassW(&c)
  let style = DWORD(WS_OVERLAPPEDWINDOW)
  var r = RECT(left: 0, top: 0, right: 960, bottom: 540)
  AdjustWindowRect(&r, style, false)
  guard let w = CreateWindowExW(0, title, title, style, 80, 80, r.right - r.left, r.bottom - r.top, nil, nil, module, nil) else { throw MTLLibraryError(.internal) }
  ShowWindow(w, SW_SHOWNOACTIVATE)
  check(metalAttachWindow(hinstance: UnsafeMutableRawPointer(module!), hwnd: UnsafeMutableRawPointer(w), width: 960, height: 540), "attach")
  func pump() { var m = MSG(); while PeekMessageW(&m, nil, 0, 0, UINT(PM_REMOVE)) { TranslateMessage(&m); DispatchMessageW(&m) } }
  func run(_ n: Int, _ scene: Scene) -> (Int, Double) {
    var shown = 0
    let start = metalCurrentTime()
    for f in 0..<n {
      pump()
      let b = queue.makeCommandBuffer()!
      scene.encode(b, f); b.commit()
      if metalPresent(scene.out) { shown += 1 }
    }
    return (shown, (metalCurrentTime() - start) / Double(n) * 1000)
  }
  let first = Scene(960, 540, draws: 300)
  let a = run(120, first)
  print(String(format: "  FIFO: %d shown, %.2f ms a frame", a.0, a.1))
  check(a.0 == 120, "every frame was shown"); capture(w, "window"); save(first.out, "window-wanted")
  let b = run(30, Scene(480, 270, draws: 50))
  check(b.0 == 30, "a smaller picture"); capture(w, "window-scaled")
  for (x, y) in [(700, 500), (1100, 640), (400, 300)] {
    SetWindowPos(w, nil, 0, 0, Int32(x), Int32(y), UINT(SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE)); pump()
    GetClientRect(w, &r); metalResizeWindow(width: Int(r.right), height: Int(r.bottom))
    check(run(10, Scene(Int(r.right), Int(r.bottom), draws: 50)).0 >= 9, "after a resize to \(x), \(y)")
  }
  // The window changes its size without a word to Metal.
  SetWindowPos(w, nil, 0, 0, 800, 600, UINT(SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE)); pump()
  check(run(10, first).0 >= 8, "after a resize that was not announced")
  ShowWindow(w, SW_MINIMIZE); pump(); metalResizeWindow(width: 0, height: 0)
  check(run(10, first).0 == 0, "nothing shown while minimised")
  ShowWindow(w, SW_SHOWNOACTIVATE); pump(); GetClientRect(w, &r); metalResizeWindow(width: Int(r.right), height: Int(r.bottom))
  check(run(10, first).0 >= 9, "shown again")
  metalSetPresentMode(.mailbox)
  let m = run(200, first)
  print(String(format: "  mailbox: %d shown, %.2f ms a frame", m.0, m.1))
  metalDetachWindow(); DestroyWindow(w)
  check(!metalPresent(first.out), "nothing shown without a window")
}
