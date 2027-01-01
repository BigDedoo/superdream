import Foundation
import Metal

// Run without arguments for everything, or with parts of test names. SD_VALIDATE=1 or =sync adds the validation layer.
setvbuf(stdout, nil, _IONBF, 0)
try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
print(device.name)
drawing()
memory()
live()
if CommandLine.arguments.contains("provoke") {
  // Shows that the layer is there and that its errors are counted.
  _ = texture(.rgba8Unorm, 8, 8, .shaderRead).makeTextureView(pixelFormat: .r8Unorm)
  check(metalValidationErrorCount > 0, "no validation error was counted")
}
metalSavePipelineCache()
print("\(checks) checks, \(failures) failed, \(metalValidationErrorCount) validation errors")
exit(failures == 0 ? 0 : 1)
