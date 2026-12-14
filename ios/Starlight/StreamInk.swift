#if os(iOS)
  import SwiftUI
  import UIKit

  @available(iOS 18.0, *)
  private struct InkRenderer: TextRenderer {
    let times: [Int: Double]
    let now: Double
    let em: CGFloat

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
      var offset = 0
      let start = times.keys.min() ?? Int.max
      for line in layout {
        for run in line {
          defer { offset += run.count }
          if offset + run.count <= start {
            ctx.draw(run)
            continue
          }
          var i = 0
          while i < run.count {
            let birth = times[offset + i]
            var end = i + 1
            while end < run.count && times[offset + end] == birth { end += 1 }
            var copy = ctx
            if let birth {
              let t = max(0, min(1, (now - birth) / StreamPace.fade))
              copy.opacity = Self.ease(t)
              if t < 0.6 {
                copy.addFilter(.blur(radius: em * StreamPace.blurEm * (1 - Self.ease(t / 0.6))))
              }
            }
            copy.draw(run[i..<end])
            i = end
          }
        }
      }
    }

    // Solve x(t) for cubic-bezier(0, 0, 0.2, 1).
    private static func ease(_ x: Double) -> Double {
      var t = sqrt(x)
      for _ in 0..<3 where t > 0 { t -= (t * t * (0.6 + 0.4 * t) - x) / (1.2 * t * (1 + t)) }
      return t * t * (3 - 2 * t)
    }
  }

  @Observable final class AnswerInk {
    var text = ""
    var waitOpacity = 0.0
    @ObservationIgnored var waitStart: Double?
    var times: [Int: Double] = [:]
    var now: Double = 0
    @ObservationIgnored var pace: StreamPace
    @ObservationIgnored var finished = false
    @ObservationIgnored var raw = ""
    @ObservationIgnored var renderedCount = 0
    @ObservationIgnored var plain = ""
    @ObservationIgnored var offsets: [Int] = []

    init(now: Double) { pace = StreamPace(now: now) }

    func advance(_ time: Double, reduced: Bool) {
      if let start = waitStart {
        waitOpacity = max(0, 1 - (time - start) / 0.2)
        if waitOpacity == 0 { waitStart = nil }
      }
      pace.tick(now: time, reduced: reduced)
      if pace.position != renderedCount || (finished && !pace.hasBacklog && text != raw) {
        renderedCount = pace.position
        text = finished && !pace.hasBacklog ? raw : StreamingMarkdown.preview(pace.visible)
        // MarkdownUI gives each paragraph, code block and table cell its own Text.Layout.
        // Match the block against the source without inline delimiters to retain original ages.
        plain = ""
        offsets.removeAll(keepingCapacity: true)
        for (i, c) in text.enumerated() where !"*`_".contains(c) {
          plain.append(c)
          offsets.append(i)
        }
      }
      if times != pace.births { times = pace.births }
      now = time
    }

    func localTimes(_ block: String?) -> [Int: Double] {
      guard let block else { return times }
      if times.isEmpty { return [:] }
      let needle = block.filter { !"*`_".contains($0) }
      guard !needle.isEmpty, let range = plain.range(of: needle),
        plain[range.upperBound...].range(of: needle) == nil
      else {
        return [:]
      }
      let start = plain.distance(from: plain.startIndex, to: range.lowerBound)
      var local: [Int: Double] = [:]
      var index = start
      var glyph = 0
      for c in block {
        if offsets.indices.contains(index), let birth = times[offsets[index]], !c.isNewline {
          local[glyph] = birth
        }
        if !"*`_".contains(c) { index += 1 }
        if !c.isNewline { glyph += 1 }
      }
      return local
    }
  }

  private struct StreamInkModifier: ViewModifier {
    let ink: AnswerInk?
    let block: String?
    let em: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
      if #available(iOS 18.0, *), let ink {
        let times = ink.localTimes(block)
        content.textRenderer(InkRenderer(times: times, now: times.isEmpty ? 0 : ink.now, em: em))
      } else {
        content
      }
    }
  }

  extension View {
    func streamInk(_ ink: AnswerInk?, block: @autoclosure () -> String? = nil, em: CGFloat = 16)
      -> some View
    {
      modifier(StreamInkModifier(ink: ink, block: ink == nil ? nil : block(), em: em))
    }
  }

  struct AssistantText: View {
    var source: String
    var ink: AnswerInk?
    var body: some View {
      let text = ink?.text ?? source
      Group {
        if text.range(of: "[#*_~`\\[\\n>]", options: .regularExpression) != nil {
          AssistantMarkdown(text: text, ink: ink).textSelection(.disabled)
        } else {
          Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
            .streamInk(ink, em: UIFont.preferredFont(forTextStyle: .body).pointSize)
        }
      }.accessibilityHidden(ink != nil)
    }
  }
#endif
