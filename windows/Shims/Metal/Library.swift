import MetalVK

// Functions compiled ahead of time. See "GPU contract" in windows/PORTING.md for shaders.json.

private struct Manifest: Decodable {
  struct Texture: Decodable { let index, binding: Int, kind: String? }
  struct Sampler: Decodable {
    let binding: Int, index: Int?
    let min, mag, mip, address, compare, border: String?
    let maxAnisotropy: Int?, normalized: Bool?
  }
  struct Constant: Decodable { let id: Int, type: String, name: String?, definedId: Int? }
  struct Fetch: Decodable { let color: Int }
  struct Function: Decodable {
    let stage, spv: String
    let buffers: [Int]?
    /// Not in the first version of the contract: the buffers a function writes. Kernels without it count as writing all.
    let writes: [Int]?
    let textures: [Texture]?, samplers: [Sampler]?, threadgroup: [Int]?, threadgroupConstants: [Int]?, constants: [Constant]?
    let framebufferFetch: [Fetch]?, spvMultisampled: String?
  }
  struct Library: Decodable { let functions: [String: Function] }
  let functions: [String: Function], libraries: [String: Library]?
}

final class VulkanFunction: MTLFunction, @unchecked Sendable {
  let handle: OpaquePointer, name: String, functionType: MTLFunctionType
  var label: String?
  var device: MTLDevice { VulkanDevice.shared! }
  init(_ handle: OpaquePointer, _ name: String, _ type: MTLFunctionType) { (self.handle, self.name, functionType) = (handle, name, type) }
  deinit { release(handle) }
}

final class VulkanLibrary: MTLLibrary, @unchecked Sendable {
  /// SD_SHADERS, or the folder "shaders" beside the program.
  static var standard: URL {
    if let path = ProcessInfo.processInfo.environment["SD_SHADERS"], !path.isEmpty { return URL(fileURLWithPath: path, isDirectory: true) }
    let program = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
    return program.deletingLastPathComponent().appendingPathComponent("shaders", isDirectory: true)
  }
  var label: String?
  var device: MTLDevice { VulkanDevice.shared! }
  let functionNames: [String]
  private let folder: URL, functions: [String: Manifest.Function], sources: [String: Manifest.Library]
  private let lock = NSLock()
  private var made = [String: VulkanFunction]()

  init(_ folder: URL) throws {
    let file = folder.appendingPathComponent("shaders.json")
    guard let data = try? Data(contentsOf: file) else { throw MTLLibraryError(.fileNotFound, "\(file.path) is missing") }
    do {
      let all = try JSONDecoder().decode(Manifest.self, from: data)
      (functions, sources) = (all.functions, all.libraries ?? [:])
    }
    catch { throw MTLLibraryError(.internal, "\(file.path): \(error)") }
    self.folder = folder
    functionNames = functions.keys.sorted()
  }
  /// Metal source that was compiled ahead of time, found by its hash or else by the names of its entry points.
  init(_ all: VulkanLibrary, source: String) throws {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in source.utf8 { hash = (hash ^ UInt64(b)) &* 0x100_0000_01b3 }
    let digits = String(hash, radix: 16), key = String(repeating: "0", count: 16 - digits.count) + digits
    (folder, sources) = (all.folder, [:])
    let names = Self.entryPoints(source)
    if let found = all.sources[key] ?? all.sources.values.first(where: { Set($0.functions.keys) == names }) { functions = found.functions } else {
      let missing = names.subtracting(all.functionNames)
      guard !names.isEmpty, missing.isEmpty else {
        throw MTLLibraryError(.compileFailure, "Source \(key) was not compiled ahead of time, nor were \(missing.sorted().joined(separator: ", "))")
      }
      functions = all.functions.filter { names.contains($0.key) }
    }
    functionNames = functions.keys.sorted()
  }

  /// The names that follow `vertex`, `fragment` and `kernel` in Metal source: the last word before the bracket.
  static func entryPoints(_ source: String) -> Set<String> {
    var names = Set<String>()
    var code = ""
    for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
      code += (line.range(of: "//").map { line[..<$0.lowerBound] } ?? line) + "\n"
    }
    var words = [Substring](), at = code.startIndex, pending = false
    while at < code.endIndex {
      let c = code[at]
      if c.isLetter || c == "_" {
        let start = at
        while at < code.endIndex, code[at].isLetter || code[at].isNumber || code[at] == "_" { at = code.index(after: at) }
        let word = code[start..<at]
        if !pending, ["vertex", "fragment", "kernel"].contains(word) { pending = true; words = [] } else if pending { words.append(word) }
        continue
      }
      if c == "(", pending, words.count > 1 { names.insert(String(words.last!)); pending = false }
      if c == ";" || c == "{" || c == "}" { pending = false }
      at = code.index(after: at)
    }
    return names
  }

  func makeFunction(name: String) -> MTLFunction? {
    lock.withLock {
      if let f = made[name] { return f }
      do {
        let f = try build(name, nil)
        made[name] = f
        return f
      } catch {
        NSLog("Metal: %@", "\(error)")
        return nil
      }
    }
  }
  func makeFunction(name: String, constantValues: MTLFunctionConstantValues) throws -> MTLFunction { try build(name, constantValues) }

  private func build(_ name: String, _ values: MTLFunctionConstantValues?) throws -> VulkanFunction {
    guard let f = functions[name] else { throw MTLLibraryError(.functionNotFound, "There is no function \(name) in \(folder.path)") }
    guard let code = try? Data(contentsOf: folder.appendingPathComponent(f.spv)) else { throw MTLLibraryError(.fileNotFound, "\(f.spv) is missing") }
    let stages: [String: (Int32, MTLFunctionType)] = ["vertex": (0, .vertex), "fragment": (1, .fragment), "kernel": (2, .kernel), "compute": (2, .kernel)]
    guard let (stage, type) = stages[f.stage] else { throw MTLLibraryError(.unsupported, "\(name) is a \(f.stage) function") }
    var constants = [MVKConstant]()
    for c in f.constants ?? [] {
      guard let (kind, bytes) = values?.byIndex[c.id] ?? c.name.flatMap({ values?.byName[$0] }) else { continue }
      var out = MVKConstant()
      out.id = UInt32(c.id)
      // SPIR-V booleans are 32 bits wide here. Anything else has the same size as in Metal.
      var data = c.type == "bool" ? [bytes[0] == 0 ? 0 : 1, 0, 0, 0] : bytes
      // Narrow integers may have been widened by the compiler.
      if ["int", "uint"].contains(c.type), data.count < 4 {
        let negative = [.char, .short].contains(kind) && data.last! > 127
        data += [UInt8](repeating: negative ? 255 : 0, count: 4 - data.count)
      }
      let declared = ["bool": 4, "int": 4, "uint": 4, "float": 4, "short": 2, "ushort": 2, "half": 2, "char": 1, "uchar": 1][c.type]
      guard declared == data.count else { throw MTLLibraryError(.compileFailure, "\(name): constant \(c.id) is a \(c.type), not a \(kind)") }
      out.size = UInt32(data.count)
      withUnsafeMutableBytes(of: &out.data) { $0.copyBytes(from: data) }
      constants.append(out)
      if let id = c.definedId {
        out = MVKConstant()
        (out.id, out.size, out.data.0) = (UInt32(id), 4, 1)
        constants.append(out)
      }
    }
    let textures = (f.textures ?? []).map { MVKTextureSlot(index: Int32($0.index), binding: Int32($0.binding), storage: $0.kind == "storage" ? 1 : 0) }
    let samplers = (f.samplers ?? []).map { MVKSamplerSlot(index: Int32($0.index ?? -1), binding: Int32($0.binding), state: Self.state($0)) }
    func mask(_ list: [Int]) -> UInt32 { list.reduce(0) { $1 < 31 ? $0 | 1 << UInt32($1) : $0 } }
    let size = f.threadgroup ?? [1, 1, 1]
    var d = MVKShaderDesc()
    d.stage = stage
    d.bufferMask = mask(f.buffers ?? [])
    d.writeMask = f.writes.map(mask) ?? (type == .kernel ? .max : 0)
    d.threadgroup = (Int32(size[0]), Int32(size.count > 1 ? size[1] : 1), Int32(size.count > 2 ? size[2] : 1))
    if let ids = f.threadgroupConstants, ids.count == 3 { d.groupConstants = (Int32(ids[0]), Int32(ids[1]), Int32(ids[2])) }
    d.fetchMask = mask((f.framebufferFetch ?? []).map(\.color))
    var sampled = [UInt32]()
    if let file = f.spvMultisampled {
      guard let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { throw MTLLibraryError(.fileNotFound, "\(file) is missing") }
      sampled = data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
    }
    let handle: OpaquePointer? = name.withCString { title in
      d.name = title
      return code.withUnsafeBytes { code in
        sampled.withUnsafeBufferPointer { sampled in textures.withUnsafeBufferPointer { textures in samplers.withUnsafeBufferPointer { samplers in constants.withUnsafeBufferPointer { constants in
          (d.code, d.codeBytes) = (code.bindMemory(to: UInt32.self).baseAddress, code.count)
          (d.textures, d.textureCount) = (textures.baseAddress, Int32(textures.count))
          (d.samplers, d.samplerCount) = (samplers.baseAddress, Int32(samplers.count))
          (d.constants, d.constantCount) = (constants.baseAddress, Int32(constants.count))
          if !sampled.isEmpty { (d.sampledCode, d.sampledBytes) = (sampled.baseAddress, sampled.count * 4) }
          return mvk_shader_create(&d)
        } } } }
      }
    }
    guard let handle else { throw MTLLibraryError(.compileFailure, "The driver refused \(name)") }
    return VulkanFunction(handle, name, type)
  }

  private static func state(_ s: Manifest.Sampler) -> MVKSamplerDesc {
    func word(_ s: String?) -> String { (s ?? "").lowercased().filter { $0.isLetter || $0.isNumber } }
    func address(_ s: String) -> Int32 {
      switch s {
      case "repeat": 2
      case "mirroredrepeat", "mirrorrepeat": 3
      case "mirrorclamptoedge": 1
      case "clamptozero": 4
      case "clamptoborder", "clamptobordercolor": 5
      default: 0
      }
    }
    let compare: [String: Int32] = ["never": 0, "less": 1, "equal": 2, "lessequal": 3, "greater": 4, "notequal": 5, "greaterequal": 6, "always": 7]
    var d = MVKSamplerDesc()
    (d.min, d.mag) = (word(s.min) == "linear" ? 1 : 0, word(s.mag) == "linear" ? 1 : 0)
    d.mip = ["nearest": 1, "linear": 2][word(s.mip)] ?? 0
    let mode = address(word(s.address))
    (d.addressS, d.addressT, d.addressR) = (mode, mode, mode)
    d.compare = compare[word(s.compare)] ?? -1
    d.anisotropy = Int32(s.maxAnisotropy ?? 1)
    d.normalized = s.normalized ?? true ? 1 : 0
    d.border = ["opaqueblack": 1, "opaquewhite": 2][word(s.border)] ?? 0
    (d.lodMin, d.lodMax) = (0, 1000)
    return d
  }
}
