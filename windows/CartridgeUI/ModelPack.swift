// The host's view of the personal model importer. Finding, checking, converting and installing models is the iOS
// console's own code (ModelSource.swift, PersonalImport.swift, ContentStore.swift) with the title's adapter.
import Darwin
import Foundation

public struct ModelPack: Sendable {
  public enum Source: Sendable {
    case files([URL]), folder(URL), zip(URL), repository(URL)
  }

  public struct Match: Sendable {
    public let name, detail: String
    public let bytes: Int
    let path, slot: String
    let national: Int
  }

  public struct Scan: Sendable {
    public let name: String
    public let matches: [Match]
    /// Files that fit no appearance of the game, and files that compete for the same one.
    public let unmatched, conflicts: Int
    let input: PersonalInput
  }

  public struct Converted: Sendable {
    public struct Skipped: Sendable { public let name, reason: String }
    public let moving, still: Int
    public let skipped: [Skipped]
    let models: [ConvertedArtwork]
    let job: PersonalJob
  }

  public enum Failure: LocalizedError {
    case unavailable
    public var errorDescription: String? { "Install the 3D graphics first. Imported models replace parts of them." }
  }

  let adapter: any PersonalArtwork
  let store: ContentStore
  let revision, generation: String
  let cache: PersonalCache
  public let layers: Int
}

extension ModelPack {
  /// Reads the game's roster. Call off the main thread. `graphics` must be installed.
  public init<Title: GamePackage>(for title: Title.Type, pack: GraphicsPack, rom: URL) throws {
    guard let status = try pack.store.status(for: pack.revision), !status.isDisabled,
      let adapter = try Title.personalArtwork(
        rom: rom, root: pack.store.publicRoot(for: pack.revision, generation: status.generation))
    else { throw Failure.unavailable }
    self.init(
      adapter: adapter, store: pack.store, revision: pack.revision, generation: status.generation,
      cache: PersonalCache(
        revision: pack.revision, generation: status.generation, version: adapter.version,
        root: pack.store.storage.appendingPathComponent("Cache", isDirectory: true)),
      layers: status.overlays.count)
  }

  public func scan(_ source: Source) async throws -> Scan {
    let input: PersonalInput
    switch source {
    case .files(let urls): input = try await .open(.files, urls)
    case .folder(let url): input = try await .open(.folder, [url])
    case .zip(let url): input = try await .open(.zip, [url])
    case .repository(let url): input = try await .open(.github, [url])
    }
    let found = try PersonalMatches(input.source, adapter: adapter)
    let slots = Dictionary(adapter.slots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let order = Dictionary(adapter.slots.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    // The same choice as the iOS list makes when it opens: one clear match of a supported size.
    let matches = found.candidates.compactMap { file -> Match? in
      guard file.supportedSize, !file.conflict, file.suggestions.count == 1, let slot = slots[file.suggestions[0]] else { return nil }
      let number = Int(slot.detail.dropFirst().prefix { $0.isNumber }) ?? 0
      return Match(name: slot.name, detail: slot.detail, bytes: file.size, path: file.path, slot: slot.id, national: number)
    }.sorted { order[$0.slot]! < order[$1.slot]! }
    return Scan(name: input.source.name, matches: matches, unmatched: found.unmatched, conflicts: found.conflicts, input: input)
  }

  /// "Treecko, 25, 252-260". An empty text selects everything.
  public static func select(_ matches: [Match], _ text: String) -> [Match] {
    func plain(_ name: Substring) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "♀" || $0 == "♂" } }
    let words = text.split(whereSeparator: { ",;\n\r".contains($0) }).filter { !$0.allSatisfy(\.isWhitespace) }
    guard !words.isEmpty else { return matches }
    var names = Set<String>(), numbers = IndexSet()
    for word in words {
      let ends = word.split(separator: "-", omittingEmptySubsequences: false).map { Int($0.filter { !$0.isWhitespace && $0 != "#" }) }
      if ends.count == 1, let n = ends[0], n > 0 { numbers.insert(n) } else if ends.count == 2, let a = ends[0], let b = ends[1], 0 < a, a <= b, b < 10_000 {
        numbers.insert(integersIn: a...b)
      } else { names.insert(plain(word)) }
    }
    return matches.filter { numbers.contains($0.national) || names.contains(plain($0.name[...])) }
  }

  /// `progress` receives the finished share and the model in work.
  public func convert(_ matches: [Match], of scan: Scan, progress: @escaping @Sendable (Double, String) -> Void) async throws -> Converted {
    let job = PersonalJob(
      id: UUID(), name: scan.name, reference: scan.input.reference, choices: matches.map { .init(path: $0.path, size: $0.bytes, slot: $0.slot) })
    try cache.begin(job)
    var models = [ConvertedArtwork](), skipped = [Converted.Skipped]()
    for (i, match) in matches.enumerated() {
      try Task.checkCancellation()
      let title = "\(match.name) \(match.detail), \(i + 1) of \(matches.count)", count = Double(matches.count)
      progress(Double(i) / count, title)
      do {
        let bytes = try await scan.input.read(match.path) { done, total in
          progress((Double(i) + 0.7 * Double(done) / Double(max(total, 1))) / count, title)
        }
        let model = try autoreleasepool { try cache.convert(bytes, choice: job.choices[i], job: job, adapter: adapter) }
        if model.report.status == .unsupported {
          skipped.append(.init(name: "\(match.name) \(match.detail)", reason: model.report.note))
        } else { models.append(model) }
      } catch {
        try Task.checkCancellation()
        if error is CancellationError || ModelSource.shouldPause(after: error) || (error as? CocoaError)?.code == .fileWriteOutOfSpace { throw error }
        skipped.append(.init(name: "\(match.name) \(match.detail)", reason: error.localizedDescription))
      }
    }
    let still = models.filter { $0.report.status == .staticPose }.count
    return Converted(moving: models.count - still, still: still, skipped: skipped, models: models, job: job)
  }

  /// Builds a personal layer and installs it over the public graphics. A running game keeps the files it has open.
  public func install(_ converted: Converted, onlyMoving: Bool, progress: @escaping @Sendable (Double?, String) -> Void) throws {
    let models = converted.models.filter { !onlyMoving || $0.report.status != .staticPose }
    progress(nil, "Building the pack…")
    let archive = try PersonalArchive(models, job: converted.job, cache: cache, adapter: adapter, store: store, revision: revision, generation: generation) {
      progress(Double($0) / Double(max($1, 1)), "Building the pack…")
    }
    progress(nil, "Checking and installing. This takes about a minute…")
    try store.install(
      archive.file, for: revision, expectedKind: .overlay, expectedGeneration: generation, artwork: archive.source, validate: adapter.validate)
    try? cache.clear()
  }

  /// Takes every imported model off. The public graphics underneath are untouched.
  public func removeAll() throws { try store.removeOverlay(for: revision, validate: adapter.validate) }
}
