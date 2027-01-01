import Foundation

/// The Cassowary simplex method: required constraints always hold, and the others bend in order of strength.
struct LinearSolver {
  typealias Variable = Int
  struct Expression {
    var terms = [Variable: Double](), constant = 0.0
    init(_ c: Double = 0) { constant = c }
    init(variable v: Variable) { terms[v] = 1 }
    static func + (a: Expression, b: Expression) -> Expression {
      var r = a
      for (v, k) in b.terms { r.terms[v, default: 0] += k }
      r.constant += b.constant
      return r
    }
    static func + (a: Expression, c: Double) -> Expression { var r = a; r.constant += c; return r }
    static func * (a: Expression, k: Double) -> Expression {
      var r = a
      r.terms = a.terms.mapValues { $0 * k }
      r.constant *= k
      return r
    }
    static func - (a: Expression, b: Expression) -> Expression { a + b * -1 }
  }
  enum Relation { case lessOrEqual, equal, greaterOrEqual }

  private enum Kind: UInt8 { case external, slack, error, dummy }
  private struct Symbol: Hashable, Comparable {
    let id: Int, kind: Kind
    static func < (a: Symbol, b: Symbol) -> Bool { a.id < b.id }
  }
  private struct Row {
    var cells = [Symbol: Double](), constant = 0.0
    mutating func add(_ s: Symbol, _ k: Double) {
      let v = (cells[s] ?? 0) + k
      cells[s] = abs(v) < 1e-9 ? nil : v
    }
    mutating func add(_ r: Row, _ k: Double) {
      constant += r.constant * k
      for (s, c) in r.cells { add(s, c * k) }
    }
    mutating func solve(for s: Symbol) {
      let k = -1 / cells.removeValue(forKey: s)!
      constant *= k
      for key in cells.keys { cells[key]! *= k }
    }
    mutating func solve(_ out: Symbol, _ into: Symbol) {
      add(out, -1)
      solve(for: into)
    }
    mutating func substitute(_ s: Symbol, _ r: Row) {
      if let k = cells.removeValue(forKey: s) { add(r, k) }
    }
  }
  private var rows = [Symbol: Row](), objective = Row(), count = 0
  private var externals = [Variable: Symbol]()

  private mutating func symbol(_ k: Kind) -> Symbol {
    count += 1
    return Symbol(id: count, kind: k)
  }

  /// Adds `expression relation 0`. A weight of nil makes it required. False if it contradicts others, and it is then left out.
  @discardableResult
  mutating func add(_ e: Expression, _ relation: Relation, weight: Double?) -> Bool {
    let keep = (rows, objective)
    var row = Row()
    row.constant = e.constant
    for (v, k) in e.terms.sorted(by: { $0.key < $1.key }) where abs(k) > 1e-9 {
      let s: Symbol
      if let known = externals[v] { s = known } else {
        s = symbol(.external)
        externals[v] = s
      }
      if let r = rows[s] { row.add(r, k) } else { row.add(s, k) }
    }
    var marker: Symbol, other: Symbol?
    if relation == .equal {
      if let weight {
        let plus = symbol(.error), minus = symbol(.error)
        row.add(plus, -1)
        row.add(minus, 1)
        objective.add(plus, weight)
        objective.add(minus, weight)
        (marker, other) = (plus, minus)
      } else {
        marker = symbol(.dummy)
        row.add(marker, 1)
      }
    } else {
      let k = relation == .lessOrEqual ? 1.0 : -1.0
      marker = symbol(.slack)
      row.add(marker, k)
      if let weight {
        let error = symbol(.error)
        row.add(error, -k)
        objective.add(error, weight)
        other = error
      }
    }
    if row.constant < 0 {
      row.constant *= -1
      for s in row.cells.keys { row.cells[s]! *= -1 }
    }
    var subject = row.cells.keys.filter { $0.kind == .external }.min()
    if subject == nil, marker.kind != .dummy, marker.kind != .external, (row.cells[marker] ?? 0) < 0 { subject = marker }
    if subject == nil, let o = other, (row.cells[o] ?? 0) < 0 { subject = o }
    if subject == nil, row.cells.keys.allSatisfy({ $0.kind == .dummy }) {
      if abs(row.constant) > 1e-6 {
        (rows, objective) = keep
        return false
      }
      subject = marker
    }
    if let subject {
      row.solve(for: subject)
      replace(subject, row)
      rows[subject] = row
    } else if !addArtificial(row) {
      (rows, objective) = keep
      return false
    }
    optimise()
    return true
  }
  private mutating func replace(_ s: Symbol, _ r: Row) {
    for k in rows.keys { rows[k]!.substitute(s, r) }
    objective.substitute(s, r)
  }
  private mutating func addArtificial(_ row: Row) -> Bool {
    let art = symbol(.slack)
    rows[art] = row
    let saved = objective
    // The true objective rides along as a row, so that pivots keep it in step.
    let carrier = symbol(.external)
    rows[carrier] = saved
    objective = row
    optimise(skipping: carrier)
    let done = abs(objective.constant) < 1e-6
    objective = rows.removeValue(forKey: carrier)!
    if var r = rows.removeValue(forKey: art) {
      if r.cells.isEmpty { return done }
      guard let enter = r.cells.keys.filter({ $0.kind == .slack || $0.kind == .error }).min() else { return false }
      r.solve(art, enter)
      replace(enter, r)
      rows[enter] = r
    }
    for k in rows.keys { rows[k]!.cells[art] = nil }
    objective.cells[art] = nil
    return done
  }
  private mutating func optimise(skipping carrier: Symbol? = nil) {
    for _ in 0..<10_000 {
      // The smallest symbol, which rules out cycles.
      guard let enter = objective.cells.filter({ $0.key.kind != .dummy && $0.value < -1e-9 }).keys.min() else { return }
      var best = Double.infinity, leave: Symbol?
      for (s, r) in rows where s.kind != .external && s != carrier {
        guard let k = r.cells[enter], k < 0 else { continue }
        let ratio = -r.constant / k
        if ratio < best - 1e-12 || ratio <= best + 1e-12 && s < (leave ?? s) { (best, leave) = (min(best, ratio), s) }
      }
      guard let leave else { return }
      var r = rows.removeValue(forKey: leave)!
      r.solve(leave, enter)
      replace(enter, r)
      rows[enter] = r
    }
  }
  func value(_ v: Variable) -> Double { externals[v].flatMap { rows[$0]?.constant } ?? 0 }
  func value(_ e: Expression) -> Double { e.terms.reduce(e.constant) { $0 + value($1.key) * $1.value } }
}
