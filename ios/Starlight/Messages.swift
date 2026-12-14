#if os(iOS)
  import AVFoundation
  import SwiftUI

  extension Date {
    var memoryTime: String {
      let calendar = Calendar.current
      if calendar.isDateInToday(self) { return thymeTime }
      if calendar.isDateInYesterday(self) { return "昨天" }
      if calendar.isDate(self, equalTo: Date(), toGranularity: .weekOfYear) {
        return formatted(.dateTime.weekday())
      }
      if let last = calendar.date(byAdding: .weekOfYear, value: -1, to: Date()),
        calendar.isDate(self, equalTo: last, toGranularity: .weekOfYear)
      {
        return "上" + formatted(.dateTime.weekday())
      }
      return formatted(.dateTime.month().day())
    }
    var thymeTime: String {
      let c = Calendar.current
      let time = formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
      if c.isDateInToday(self) { return "今天  " + time }
      if c.isDateInYesterday(self) { return "昨天  " + time }
      return formatted(.dateTime.month().day()) + "  " + time
    }
  }
  struct PressedBubble: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
      value = nextValue() ?? value
    }
  }
  struct Messages: View {
    @Binding var menuVisible: Bool
    @State private var pressed: ChatMessage?
    @StateObject private var voice = ChatVoice()
    @Environment(\.scenePhase) private var scene
    @State private var needsVoiceKey = false
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var reduced: Bool {
      #if DEBUG && targetEnvironment(simulator)
        if ChatStorage.fixture != nil
          && ProcessInfo.processInfo.arguments.contains("-reducedStream")
        {
          return true
        }
      #endif
      return systemReduced
    }
    @ScaledMetric(relativeTo: .body) private var actionHeight: CGFloat = 46
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var garden: Garden
    @FocusState private var focus: Bool
    @State private var follow = true
    @State private var stream = ReplyStream()
    @State private var reading = false
    @State private var provisional = ChatMessage(role: "user", text: "")
    @State private var forwarding: ChatMessage?
    @State private var removing: ChatMessage?
    @AppStorage("season") var season = 0
    private var empty: Bool { store.messages.isEmpty && store.pendingPrompt == nil }
    private var conversation: some View {
      VStack(spacing: 0) {
        HStack {
          CircleControl(icon: "sidebar.left", label: "对话历史") {
            focus = false
            store.openHistory()
          }.disabled(store.activeWork)
          Spacer()
          CircleControl(icon: "gearshape", label: "设置") {
            focus = false
            store.navigate(.settings)
          }
        }.overlay { if !empty { Wordmark(size: 23).offset(y: -4) } }.frame(height: 54).padding(
          .horizontal, 12)
        if empty {
          VStack(spacing: -5) {
            Herb(stage: 1, size: 74)
            Wordmark(size: 39)
          }
          .padding(.bottom, 64).frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(Rectangle()).onTapGesture { focus = false }
        } else {
          transcript
        }
        if let progress = store.backgroundProgress, store.backgroundJobs > 0 {
          Text(verbatim: progress).font(.footnote).foregroundStyle(Theme.secondary)
            .lineLimit(1).padding(.horizontal, 19).accessibilityLabel("后台进度，" + progress)
        }
        if let e = store.error {
          HStack {
            Text(e).font(.footnote).lineLimit(4)
            Spacer()
            if store.canReconnect { Button("重连") { store.reconnect() }.fixedSize() }
            CircleControl(icon: "xmark", label: "关闭提示") { store.error = nil }
          }.padding(.horizontal, 18).foregroundStyle(Theme.warning)
        }
        composer
      }
      .onAppear { stream.read(store, reduced: reduced) }
      .onChange(of: store.activeID) { _, _ in
        voice.cancel()
        stream.read(store, reduced: reduced)
      }
      .onChange(of: store.messages.map { StreamMessageKey(id: $0.id, text: $0.text) }) { _, _ in
        stream.read(store, reduced: reduced)
      }
      .onChange(of: store.busy) { _, _ in stream.read(store, reduced: reduced) }
      .onChange(of: store.canStop) { _, _ in stream.read(store, reduced: reduced) }
      .onChange(of: store.pendingPrompt) { _, prompt in
        if prompt != nil { provisional = ChatMessage(role: "user", text: "") }
        stream.read(store, reduced: reduced)
      }
      .onChange(of: store.approvals.count) { _, _ in stream.read(store, reduced: reduced) }
      .onChange(of: reduced) { _, _ in stream.read(store, reduced: reduced) }
    }
    var body: some View {
      conversation
        .onDisappear { stream.reset(); voice.cancel() }
        .onChange(of: scene) { _, phase in if phase == .background { voice.cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
          voice.cancel()
        }
        .alert("语音功能需要百炼 Token Plan", isPresented: $needsVoiceKey) {
          Button("去设置") { store.navigate(.modelSettings) }
          Button("取消", role: .cancel) {}
        } message: {
          Text("请在「模型与云电脑」中填写 sk-sp- 开头的套餐密钥。")
        }
        .alert("语音提示", isPresented: Binding(get: { voice.error != nil }, set: { if !$0 { voice.error = nil } })) {
          Button("好") { voice.error = nil }
        } message: { Text(voice.error ?? "") }
        .overlayPreferenceValue(PressedBubble.self) { anchor in
          if let m = pressed, let anchor {
            GeometryReader { g in
              let frame = g[anchor]
              let available = g.size.height
              let count: CGFloat = m.role == "assistant" ? 6 : 5
              let height = min(count * actionHeight + 4, available - 18)
              let above = frame.minY - 12 - height
              let below = frame.maxY + 12
              let y = above >= 0 ? above : min(max(0, below), available - height - 4)
              let width = min(max(196, actionHeight * 4.25), g.size.width - 38)
              ZStack(alignment: .topLeading) {
                Color(hex: 0x1D251B).opacity(0.24).ignoresSafeArea()
                  .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 18).frame(width: frame.width, height: frame.height)
                      .offset(x: frame.minX, y: frame.minY).blendMode(.destinationOut)
                  }.compositingGroup().contentShape(Rectangle()).onTapGesture { pressed = nil }
                ScrollView {
                  VStack(spacing: 0) {
                    messageActions(m)
                  }.padding(.horizontal, 18)
                }.scrollBounceBehavior(.basedOnSize).frame(width: width, height: height)
                  .background(.white, in: RoundedRectangle(cornerRadius: 22)).shadow(
                    color: Theme.ink.opacity(0.14), radius: 17, y: 6
                  )
                  .offset(x: m.role == "user" ? g.size.width - 19 - width : 19, y: y)
              }.accessibilityAddTraits(.isModal).accessibilityAction(.escape) { pressed = nil }
            }
          }
        }.animation(reduced ? nil : .easeOut(duration: 0.14), value: pressed?.id)
        .onChange(of: menuVisible) { _, v in if !v { pressed = nil } }
        .onChange(of: pressed?.id) { _, v in menuVisible = v != nil }.onDisappear {
          menuVisible = false
        }
        .sheet(item: $forwarding) { msg in
          SharePanel(message: msg)
        }
        .confirmationDialog(
          "删除这条消息？",
          isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
          presenting: removing
        ) { msg in
          Button("删除消息", role: .destructive) { store.deleteMessage(msg.id) }
        }
    }
    @ViewBuilder private func messageActions(_ m: ChatMessage) -> some View {
      row("复制", "doc.on.doc") { copyText(m.text) }
      if m.role == "assistant" {
        Divider()
        let playing = voice.speaking == m.id
        row(playing ? "停止朗读" : "朗读", playing ? "stop.circle" : "speaker.wave.2") {
          if playing { voice.cancel() }
          else { withAudio { voice.read(m, using: $0) } }
        }.disabled(voice.dictating)
      }
      Divider()
      row("回复", "arrowshape.turn.up.left") {
        store.reply = m
        focus = true
      }
      Divider()
      row("生成记忆气泡", "leaf") {
        garden.suggest(m, source: store.current)
        store.tab = 1
      }
      Divider()
      row("转发", "arrowshape.turn.up.right") { forwarding = m }
      Divider()
      row("删除", "trash") { removing = m }.foregroundStyle(Theme.warning).disabled(
        store.activeWork)
    }
    func row(_ text: String, _ icon: String, action: @escaping () -> Void) -> some View {
      Button {
        pressed = nil
        action()
      } label: {
        HStack {
          Text(text)
          Spacer()
          Image(systemName: icon)
        }.font(.callout).frame(height: actionHeight).contentShape(Rectangle())
      }.accessibilityLabel(text)
    }
    private struct StreamMessageKey: Equatable {
      let id: UUID
      let text: String
    }
    private var waitingBubble: some View {
      Thinking(stream: stream).padding(.horizontal, 16).padding(.vertical, 12)
        .background(
          .white,
          in: UnevenRoundedRectangle(
            topLeadingRadius: 21, bottomLeadingRadius: 7,
            bottomTrailingRadius: 21, topTrailingRadius: 21)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    var transcript: some View {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            let messages = store.messages
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, m in
              let prev = index > 0 ? messages[index - 1] : nil
              let stamp = prev.map { separated($0, m) } ?? true
              let same = prev?.role == m.role && !stamp
              let next = index + 1 < messages.count ? messages[index + 1] : nil
              if stamp {
                Text(m.date.thymeTime)
                  .font(.footnote).foregroundStyle(Theme.secondary).padding(
                    .top, index == 0 ? 12 : 27
                  ).padding(.bottom, 10)
              }
              bubble(m, grouped: next.map { $0.role == m.role && !separated(m, $0) } ?? false)
                .padding(.top, same ? 6 : stamp ? 5 : 12).id(m.id)
            }
            if let p = store.pendingPrompt {
              let stamp = messages.last.map { separated($0, provisional) } ?? true
              if stamp {
                Text(provisional.date.thymeTime).font(.footnote).foregroundStyle(Theme.secondary)
                  .padding(.top, messages.isEmpty ? 12 : 27).padding(.bottom, 10)
              }
              bubble(
                ChatMessage(
                  id: provisional.id, role: "user", text: p, attachments: store.pendingAttachments),
                grouped: false, pending: true
              ).padding(.top, stamp ? 5 : messages.last?.role == "user" ? 6 : 12)
            }
            if stream.waiting && (store.pendingPrompt != nil || messages.last?.role == "user") {
              waitingBubble.padding(.top, 12)
                .transition(
                  reduced
                    ? .identity
                    : .asymmetric(
                      insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .leading)),
                      removal: .identity))
            }
            ForEach(store.approvals) { ApprovalCard(approval: $0).padding(.top, 10) }
            if store.canReconnect, store.error == nil {
              Button("重新连接") { store.reconnect() }.padding()
            } else if !store.busy, ["失败", "已停止"].contains(store.current?.status ?? "") {
              Button("重新编辑") { store.retryDraft() }.padding()
            }
            Color.clear.frame(height: 12).id("end")
          }.padding(.horizontal, 19)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: { _ in
              if follow { proxy.scrollTo("end", anchor: .bottom) }
            }
        }.scrollDismissesKeyboard(.interactively)
          .modifier(ReadingPosition(follow: $follow, reading: $reading))
          .onAppear {
            if let id = store.focusMessage {
              follow = false
              proxy.scrollTo(id, anchor: .center)
              store.focusMessage = nil
            } else {
              proxy.scrollTo("end", anchor: .bottom)
            }
          }
          .onChange(of: store.pendingPrompt) { _, v in
            if v != nil {
              follow = true
              proxy.scrollTo("end", anchor: .bottom)
            }
          }
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: { _ in
            if follow { proxy.scrollTo("end", anchor: .bottom) }
          }
          .overlay(alignment: .bottomTrailing) {
            if !follow {
              CircleControl(icon: "arrow.down", label: "最新消息") {
                follow = true
                proxy.scrollTo("end", anchor: .bottom)
              }.lens(0.8).padding()
            }
          }
      }
    }
    func separated(_ a: ChatMessage, _ b: ChatMessage) -> Bool {
      !Calendar.current.isDate(a.date, inSameDayAs: b.date)
        || b.date.timeIntervalSince(a.date) > 300
    }
    func bubble(_ m: ChatMessage, grouped: Bool, pending: Bool = false) -> some View {
      let mine = m.role == "user"
      let shape = UnevenRoundedRectangle(
        topLeadingRadius: 21, bottomLeadingRadius: mine || grouped ? 21 : 7,
        bottomTrailingRadius: mine && !grouped ? 7 : 21, topTrailingRadius: 21)
      return VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
        ForEach(m.attachments ?? []) { a in
          if a.kind == "image" {
            MessagePhoto(attachment: a)
          } else {
            AttachmentChip(attachment: a)
          }
        }
        Group {
          if m.text.isEmpty {
            if !store.busy && m.attachments?.isEmpty != false { Text(store.current?.status ?? "已停止").font(.caption) }
          } else if !mine {
            AssistantText(source: m.text, ink: stream.inks[m.id])
          } else {
            Text(m.text).font(.body).fixedSize(horizontal: false, vertical: true)
          }
        }.padding(.horizontal, 16).padding(.vertical, 12).background {
          shape.fill(mine ? Color(hex: 0xDAEACE) : .white).shadow(
            color: .black.opacity(mine ? 0 : 0.047), radius: 2, y: 1)
        }
      }
      .overlay(alignment: .topLeading) {
        if !mine, let ink = stream.inks[m.id], ink.waitOpacity > 0 {
          waitingBubble.fixedSize().opacity(ink.waitOpacity).accessibilityHidden(true)
        }
      }
      .anchorPreference(key: PressedBubble.self, value: .bounds) { pressed?.id == m.id ? $0 : nil }
      .simultaneousGesture(
        LongPressGesture(minimumDuration: 0.45).onEnded { _ in
          guard !pending, !m.text.isEmpty, stream.inks[m.id] == nil else { return }
          focus = false
          pressed = m
        }
      )
      .accessibilityAction(named: "消息操作") {
        if !pending && stream.inks[m.id] == nil { pressed = m }
      }
      .padding(mine ? .leading : .trailing, 37).frame(
        maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
    var showStop: Bool {
      store.canStop
        && (!store.canSend
          || (store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && store.attachments.isEmpty))
    }
    var composer: some View {
      VStack(spacing: 0) {
        if let reply = store.reply {
          HStack {
            Text(reply.text).lineLimit(1).font(.footnote)
            Spacer()
            CircleControl(icon: "xmark", label: "取消回复") { store.reply = nil }
          }.padding(.horizontal, 16)
        }
        if !store.attachments.isEmpty {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack {
              ForEach(store.attachments) { a in
                AttachmentChip(attachment: a) { store.removeAttachment(a.id) }
              }
            }.padding([.horizontal, .top], 12)
          }
        }
        if voice.dictating {
          HStack {
            CircleControl(icon: "xmark", label: "取消语音输入") { voice.cancel() }
            Spacer()
            if case .listening(let start) = voice.phase {
              Image(systemName: "waveform").foregroundStyle(Theme.accent)
              Text(start, style: .timer).monospacedDigit().fixedSize()
              Spacer()
              CircleControl(icon: "checkmark", label: "完成录音") { voice.finishRecording() }
            } else {
              ProgressView().controlSize(.small)
              Text(voice.phase == .transcribing ? "正在转写" : "准备录音").font(.subheadline)
              Spacer()
              Color.clear.frame(width: 44, height: 44)
            }
          }.padding(5)
        } else {
          textComposer
        }
      }.lens(0.81, radius: 27).padding(.horizontal, 17).padding(.top, 7).padding(
        .bottom, 14)
    }
    private func withAudio(_ action: (TokenPlanAudio) -> Void) {
      guard let client = TokenPlanAudio(store.config.agent.provider) else {
        needsVoiceKey = true
        return
      }
      guard ChatStorage.fixture == nil else { voice.error = "本地界面测试已禁用联网"; return }
      action(client)
    }
    private var textComposer: some View {
      HStack(spacing: 4) {
        CircleControl(icon: "plus", label: "添加附件") {
          focus = false
          store.importAttachment = true
        }.disabled(!store.canSend)
        TextField(
          "发消息给 thyme", text: $store.draft,
          prompt: Text("发消息给 thyme").foregroundColor(Theme.secondary)
        ).textFieldStyle(.plain).focused($focus)
          .submitLabel(.send).onSubmit { send() }
        if voice.speaking != nil {
          CircleControl(icon: "stop.circle", label: "停止朗读") { voice.cancel() }
              .overlay {
                if case .loading = voice.phase {
                  ProgressView().controlSize(.small).allowsHitTesting(false)
                    .frame(width: 16, height: 16).offset(x: 13, y: -10)
                }
              }
        } else {
          CircleControl(icon: "mic", label: "语音输入") {
            focus = false
            withAudio { client in
              voice.record(using: client) { [weak store] text in
                guard let store else { return }
                if let last = store.draft.last, !last.isWhitespace { store.draft += " " }
                store.draft += text
              }
            }
          }
        }
        Button {
          if showStop { store.stop() } else { send() }
        } label: {
          Image(systemName: showStop ? "stop.fill" : "arrow.up").font(
            .system(size: 18, weight: .semibold)
          )
          .foregroundStyle(.white).frame(width: 38, height: 38).background(
            Color(hex: Season.tones[Season.current(season)]), in: Circle()
          )
          .frame(width: 44, height: 44)
        }.accessibilityLabel(showStop ? "停止所有任务" : "发送")
      }.padding(5)
    }
    func send() {
      guard !voice.dictating, store.canSend,
        !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || !store.attachments.isEmpty
      else { return }
      focus = false
      voice.cancel()
      store.send()
    }
  }
  private struct ReadingPosition: ViewModifier {
    @Binding var follow: Bool
    @Binding var reading: Bool
    @ViewBuilder func body(content: Content) -> some View {
      if #available(iOS 18, *) {
        content.onScrollPhaseChange { _, phase, context in
          reading = phase == .interacting || phase == .decelerating
          if reading {
            let g = context.geometry
            follow = g.visibleRect.maxY >= g.contentSize.height - 16
          }
        }.onScrollGeometryChange(for: Bool.self) { g in
          g.visibleRect.maxY >= g.contentSize.height - 16
        } action: { _, bottom in
          if reading || bottom { follow = bottom }
        }
      } else {
        content.simultaneousGesture(
          DragGesture().onChanged { value in
            if value.translation.height > 2 { follow = false }
          })
      }
    }
  }
  struct ChatHistory: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var deletion: Conversation?
    var body: some View {
      VStack(spacing: 16) {
        HStack {
          CircleControl(icon: "chevron.right", label: "返回") { store.closeHistory() }
          Spacer()
          CircleControl(icon: "square.and.pencil", label: "新对话") { store.newConversation() }
        }.frame(height: 54).padding(.horizontal, 12).overlay { Text("对话历史").font(.headline) }
        HStack {
          Image(systemName: "magnifyingglass")
          TextField("搜索对话", text: $query, prompt: Text("搜索对话").foregroundColor(Theme.secondary))
            .foregroundStyle(Theme.ink)
        }.foregroundStyle(Theme.secondary).padding(.horizontal, 16).frame(height: 46).lens(0.63)
          .padding(.horizontal, 19)
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(
              store.conversations.filter { c in
                query.isEmpty || c.title.localizedCaseInsensitiveContains(query)
                  || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
              }.sorted { $0.updatedAt > $1.updatedAt }
            ) { c in
              Button {
                store.select(c.id)
              } label: {
                HStack(spacing: 12) {
                  VStack(alignment: .leading, spacing: 8) {
                    Text(c.title).lineLimit(1).font(.body.weight(.medium))
                    Text(c.updatedAt.thymeTime).font(.footnote).foregroundStyle(Theme.secondary)
                  }
                  Spacer()
                  if c.id == store.activeID {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                  }
                }.frame(minHeight: 86).contentShape(Rectangle())
              }.disabled(store.activeWork)
                .contextMenu { Button("删除对话", role: .destructive) { deletion = c } }
              Divider()
            }
          }.padding(.horizontal, 25)
        }.scrollDismissesKeyboard(.interactively)
      }
      .confirmationDialog(
        "删除这段对话？",
        isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
        presenting: deletion
      ) { c in
        Button("删除对话", role: .destructive) { store.deleteConversation(c.id) }
      } message: { _ in
        Text("已浇灌的记忆会保留在本机。")
      }
    }
  }
  struct SharePanel: UIViewControllerRepresentable {
    let message: ChatMessage
    func makeUIViewController(context: Context) -> UIActivityViewController {
      var items: [Any] = [message.text]
      items.append(contentsOf: (message.attachments ?? []).map { $0.url })
      return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
  }
#endif
