import Foundation

setvbuf(stdout, nil, _IONBF, 0)
MainActor.assumeIsolated {
  hud()
  symbols()
  behaviour()
}
print("\(checks - failures) of \(checks) checks passed")
exit(failures == 0 ? 0 : 1)
