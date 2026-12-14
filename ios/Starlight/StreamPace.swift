import Foundation

/// Presentation only. The message stored by AppStore always holds the unmodified source.
struct StreamPace {
  static let speed = 110.0
  static let lag = 0.4
  static let drain = 0.30
  static let fade = 0.40
  static let blurEm = 0.09
  private var rate = speed
  private var credit = 0.0
  private var lastFrame: Double
  private var drainStart: Double?
  private var drainCount = 0
  private var source = ""
  private var units: [Character] = []
  private(set) var visible = ""
  private(set) var births: [Int: Double] = [:]
  private(set) var position = 0
  private var inFence = false
  private var inCode = false
  private var inTable = false
  private var lineStart = 0
  var hasBacklog: Bool { position < units.count }
  var needsFrame: Bool {
    moving && (drainStart != nil || !births.isEmpty || credit < Double(units.count - position))
  }
  var moving: Bool { hasBacklog || !births.isEmpty }

  init(now: Double) { lastFrame = now }

  mutating func restore(_ text: String, now: Double) {
    self = Self(now: now)
    source = text
    units = Array(text)
    advance(to: units.count, birth: nil)
  }

  mutating func accept(_ text: String, now: Double) {
    guard text != source else { return }
    // A reconnect can replace the prefix. Never retype restored history.
    guard text.hasPrefix(source) else {
      restore(text, now: now)
      return
    }
    if !needsFrame {
      lastFrame = now
      credit = min(credit, Double(units.count - position))
    }
    units.append(
      contentsOf: String(decoding: text.utf8.dropFirst(source.utf8.count), as: UTF8.self))
    source = text
    drainStart = nil
  }

  mutating func finish(now: Double) {
    guard drainStart == nil else { return }
    drainCount = units.count - position
    drainStart = now
  }

  mutating func tick(now: Double, reduced: Bool = false) {
    births = births.filter { now - $0.value < Self.fade && !reduced }
    let dt = max(0, now - lastFrame)
    lastFrame = now
    guard hasBacklog else {
      credit = 0
      return
    }
    let target = max(0.4 * Self.speed, Double(units.count - position) / Self.lag)
    rate += (target - rate) * min(1, dt * 5)
    credit += dt * rate
    var limit = position + Int(credit)
    if let start = drainStart {
      let progress = min(1, max(0, (now - start) / Self.drain))
      limit = max(limit, units.count - Int(Double(drainCount) * (1 - progress)))
    }
    let before = position
    while position < units.count && position < limit {
      var end = position + 1
      let c = units[position]
      if !inCode && !inFence && !inTable && c != "|" && c != "`" {
        if Self.word(c) {
          while end < units.count && Self.word(units[end]) { end += 1 }
          // Hold partial Latin words across packets, including the last word until EOF.
          if end == units.count && drainStart == nil { break }
        }
        while end < units.count && "，。！？；：、）》】」』”’".contains(units[end]) { end += 1 }
      }
      guard end <= limit else { break }
      advance(to: end, birth: reduced ? nil : now)
    }
    credit = hasBacklog ? max(0, credit - Double(position - before)) : 0
  }

  private static func word(_ c: Character) -> Bool {
    guard let v = c.unicodeScalars.first?.value else { return false }
    switch v {
    case 0x3040...0x30ff, 0x3400...0x9fff, 0xac00...0xd7af, 0xf900...0xfaff, 0x20000...0x323af:
      return false
    default: return c.isLetter || c.isNumber || c == "'"
    }
  }

  private mutating func advance(to end: Int, birth: Double?) {
    for i in position..<end {
      let ch = units[i]
      if ch.isNewline {
        lineStart = i + 1
        inTable = false
      } else if ch == "|" {
        inTable = true
      } else if ch == "`" || ch == "~" {
        if i == lineStart + 2 && units[i - 2] == ch && units[i - 1] == ch {
          inFence.toggle()
          inCode = false
        } else if !inFence && ch == "`" {
          inCode.toggle()
        }
      }
      if let birth { births[i] = birth }
    }
    visible.append(contentsOf: units[position..<end])
    position = end
  }
}

/// Complete only the unfinished Markdown tail. Do not mutate the original source.
enum StreamingMarkdown {
  static func preview(_ text: String) -> String {
    guard text.contains(where: { "*_`|~".contains($0) }) else { return text }
    var lines = text.components(separatedBy: "\n")
    let tail = lines.removeLast()
    var fence: (marker: String, indent: String)?
    for line in lines {
      let left = line.drop(while: { $0 == " " })
      if let current = fence {
        if left.hasPrefix(current.marker),
          left.drop(while: { $0 == current.marker.first }).allSatisfy({ $0.isWhitespace })
        { fence = nil }
      } else if left.hasPrefix("```") || left.hasPrefix("~~~") {
        let marker = left.prefix(while: { $0 == left.first })
        fence = (String(marker), String(line[..<left.startIndex]))
      }
    }
    let trimmed = tail.trimmingCharacters(in: .whitespaces)
    if let fence {
      // Keep the opening fence's indentation inside lists. Show the first code line
      // immediately, but never append an extra fence to a complete closing line.
      if trimmed.hasPrefix(fence.marker), trimmed.allSatisfy({ $0 == fence.marker.first }) {
        return text
      }
      let part = fence.marker.hasPrefix(trimmed) ? "" : tail + "\n"
      return (lines + [part + fence.indent + fence.marker]).joined(separator: "\n")
    }
    if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") || trimmed == "``" {
      return lines.joined(separator: "\n")
    }
    // Keep a partial separator from turning a table back into a paragraph.
    if let header = lines.last, header.contains("|"),
      lines.dropLast().last?.contains("|") != true,
      trimmed.allSatisfy({ "|-: ".contains($0) })
    {
      let row = header.trimmingCharacters(in: .whitespaces)
      let columns = row.filter { $0 == "|" }.count + 1
        - (row.hasPrefix("|") ? 1 : 0) - (row.hasSuffix("|") ? 1 : 0)
      if columns >= 2 && (row.hasPrefix("|") || trimmed.contains("-")) {
        let indent = header.prefix(while: { $0 == " " })
        return (lines + [String(indent) + "|" + String(repeating: "---|", count: columns)])
          .joined(separator: "\n")
      }
    }
    if trimmed.hasPrefix("|") && lines.last?.contains("|") != true {
      return lines.joined(separator: "\n")
    }
    var result = tail
    var stack: [String] = []
    var i = tail.startIndex
    while i < tail.endIndex {
      let c = tail[i]
      let next = tail.index(after: i)
      if c == "\\" {
        i = next < tail.endIndex ? tail.index(after: next) : next
        continue
      }
      guard c == "`" || (stack.last != "`" && (c == "*" || c == "_")) else {
        i = next
        continue
      }
      if c == "_" && i > tail.startIndex && tail[tail.index(before: i)].isLetter
        && stack.last != "_"
      {
        i = next
        continue
      }
      let marker =
        c != "`" && next < tail.endIndex && tail[next] == c
        ? String(repeating: String(c), count: 2) : String(c)
      i = tail.index(i, offsetBy: marker.count)
      if stack.last == marker {
        stack.removeLast()
      } else if i == tail.endIndex {
        result.removeLast(marker.count)
      } else if !tail[i].isWhitespace {
        stack.append(marker)
      }
    }
    return (lines + [result + stack.reversed().joined()]).joined(separator: "\n")
  }
}
