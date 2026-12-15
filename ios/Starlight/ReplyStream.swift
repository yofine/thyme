#if os(iOS)
  import SwiftUI

  /// One display link for all in-flight replies, including interleaved Pi turns.
  @MainActor @Observable final class ReplyStream: NSObject {
    private(set) var inks: [UUID: AnswerInk] = [:]
    private(set) var waiting = false
    private(set) var phase = 0.0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var known: [UUID: String] = [:]
    @ObservationIgnored private var conversation: UUID?
    @ObservationIgnored private var waitStart: Double?
    @ObservationIgnored private var reduce = false
    @ObservationIgnored private var paused = false

    // Tab switches suspend drawing, but the pending turn retains its original start time.
    func pause() {
      link?.invalidate()
      link = nil
      paused = true
      // On return, render text that arrived offscreen at its current length.
      inks.removeAll()
      known.removeAll()
    }

    func reset() {
      pause()
      conversation = nil
      waiting = false
      waitStart = nil
    }

    func read(_ store: AppStore, reduced: Bool) {
      let now = CACurrentMediaTime()
      let messages = store.messages
      let initial = conversation != store.activeID
      if initial {
        reset()
        conversation = store.activeID
      }
      let resume = paused
      paused = false
      reduce = reduced
      let open = store.busy
      let interrupted = ["已停止", "失败", "需要重连"].contains(store.current?.status ?? "")
      let wasWaiting = waiting
      let pending = store.pendingPrompt != nil || (store.busy && messages.last?.role == "user")
      if pending && (!interrupted || store.pendingPrompt != nil) {
        if let waitStart {
          if !waiting && now - waitStart >= 0.30 { waiting = true }
        } else {
          waitStart = now
        }
      } else {
        waitStart = nil
        if waiting { waiting = false }
      }
      var latest: [UUID: String] = [:]
      for m in messages where m.role == "assistant" {
        latest[m.id] = m.text
        guard !initial, !resume, !interrupted, !m.text.isEmpty, known[m.id] != m.text,
          open || waitStart != nil || inks[m.id] != nil
            || (known[m.id] == nil && messages.last?.id == m.id)
        else { continue }
        let ink = inks[m.id] ?? AnswerInk(now: now)
        if let old = known[m.id], !old.isEmpty, ink.raw.isEmpty {
          ink.pace.restore(old, now: now)
        }
        if wasWaiting && !pending && !reduced && m.id == messages.last?.id {
          ink.waitStart = now
          ink.waitOpacity = 1
        }
        ink.raw = m.text
        ink.pace.accept(m.text, now: now)
        ink.finished = false
        if inks[m.id] == nil { inks[m.id] = ink }
      }
      known = latest
      for (id, ink) in inks {
        if interrupted || latest[id] == nil {
          inks[id] = nil
        } else if !store.busy && !ink.finished {
          ink.finished = true
          ink.pace.finish(now: now)
        }
      }
      if link == nil && (waitStart != nil || !inks.isEmpty) {
        let display = CADisplayLink(target: self, selector: #selector(frame))
        display.add(to: .main, forMode: .common)
        link = display
      }
    }

    @objc private func frame() {
      let now = CACurrentMediaTime()
      if let start = waitStart, now - start >= 0.30 {
        if !waiting {
          withAnimation(reduce ? nil : .easeOut(duration: 0.28)) { waiting = true }
        }
        if !reduce { phase = now - start - 0.30 }
      }
      var running = waitStart != nil && (!waiting || !reduce)
      for (id, ink) in inks {
        if ink.pace.moving || ink.waitOpacity > 0 || ink.finished
          || ink.pace.position != ink.renderedCount
        {
          ink.advance(now, reduced: reduce)
        }
        if ink.finished && !ink.pace.moving {
          inks[id] = nil
          if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: ink.raw)
          }
        } else if ink.pace.needsFrame || ink.waitOpacity > 0 {
          running = true
        }
      }
      if !running {
        link?.invalidate()
        link = nil
      }
    }
  }

  struct Thinking: View {
    let stream: ReplyStream
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .footnote) private var labelSize: CGFloat = 13

    var body: some View {
      let t = reduced ? 0 : stream.phase
      HStack(spacing: 7) {
        Canvas { context, size in
          context.scaleBy(x: size.width / 64, y: size.height / 64)
          func point(_ a: Double) -> CGPoint {
            let r = 26 * cos(3 * a)
            return CGPoint(x: 32 + r * cos(a), y: 32 + r * sin(a))
          }
          var rose = Path()
          rose.move(to: point(0))
          for i in 1...128 { rose.addLine(to: point(.pi * Double(i) / 128)) }
          context.stroke(rose, with: .color(Theme.ink.opacity(0.18)), lineWidth: 2.4)
          var from = point(2 * t - 1.6)
          for i in 1...64 {
            let s = Double(i) / 64
            let to = point(2 * t - 1.6 * (1 - s))
            var section = Path()
            section.move(to: from)
            section.addLine(to: to)
            context.stroke(
              section, with: .color(Theme.ink.opacity(pow(s, 1.8))),
              style: StrokeStyle(lineWidth: 0.4 + 7 * pow(s, 0.9), lineCap: .round))
            from = to
          }
        }.frame(width: labelSize * 1.5, height: labelSize * 1.5).accessibilityHidden(true)
        let x = (t / 1.6).truncatingRemainder(dividingBy: 1) * 1.8 - 0.4
        Text("思考中").font(.footnote).foregroundStyle(Theme.ink)
          .mask {
            if reduced {
              Color.black
            } else {
              LinearGradient(
                colors: [.black.opacity(0.6), .black, .black.opacity(0.6)],
                startPoint: .init(x: x - 0.4, y: 0), endPoint: .init(x: x + 0.4, y: 0))
            }
          }
      }.accessibilityElement(children: .ignore).accessibilityLabel("思考中")
    }
  }
#endif

#if DEBUG && os(iOS) && targetEnvironment(simulator)
  extension AppStore {
    /// Isolated replay of the two delivery patterns, with no networking or persisted messages.
    func replayStream(prompt: String? = nil) async throws {
      guard ChatStorage.fixture == "blank" || prompt != nil,
        let index = conversations.firstIndex(where: { $0.id == activeID })
      else { return }
      if prompt == nil { try await Task.sleep(for: .seconds(1)) }
      if ProcessInfo.processInfo.arguments.contains("-longReply") {
        busy = true
        conversations[index].status = "回复中"
        conversations[index].messages.append(ChatMessage(role: "user", text: "百里香的养护记录"))
        let id = conversations[index].messages.count
        conversations[index].messages.append(ChatMessage(role: "assistant", text: ""))
        for day in 1...36 {
          try await Task.sleep(for: .milliseconds(day % 3 == 0 ? 340 : 110))
          conversations[index].messages[id].text += "第\(day)天，晴。早上给百里香浇了一点水，下午放在窗边。\n"
        }
        conversations[index].status = "已完成"
        busy = false
        return
      }
      let question = prompt ?? "春天适合怎么养百里香？"
      busy = true
      pendingPrompt = question
      let hold = ProcessInfo.processInfo.arguments.contains("-holdReply")
      try await Task.sleep(for: .seconds(hold ? 9 : 1.8))
      pendingPrompt = nil
      conversations[index].status = "执行中"
      conversations[index].messages.append(ChatMessage(role: "user", text: question))
      try await Task.sleep(for: .milliseconds(280))
      let id = conversations[index].messages.count
      conversations[index].messages.append(ChatMessage(role: "assistant", text: "先让它晒晒春天的太阳，"))
      let pieces: [(Int, String)] = [
        (240, "再看看盆土。把它放在朝南的窗边，尽量让每一枝都能见到光。"),
        (640, "\n\n**浇水"), (180, "看土，不看日历。** 伸手摸一下，"),
        (120, "如果表层还是湿的，就再等两天。"), (400, "\n\n用一句话记住它：Let the soil dr"),
        (360, "y between waterings."), (650, "\n\n```swift\nlet herb = "), (150, "\"thyme\"\n"),
        (260, "let hours = 6.5\n```\n\n"), (720, "| 位置 | 光照 |\n"),
        (220, "| --- | --- |\n| 窗边 | 充足 |\n"),
        (630, "\n天气回暖以后，记得开窗通风。"),
      ]
      for (delay, part) in pieces {
        try await Task.sleep(for: .milliseconds(delay))
        conversations[index].messages[id].text += part
      }
      conversations[index].status = "已完成"
      busy = false
    }
  }
#endif
