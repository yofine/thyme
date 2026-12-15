#if os(iOS)
  import SwiftUI

  struct Journal: Codable {
    var entries: [Memory] = []
    var credited: Set<UUID> = []
    var dates: [Date] = [Date()]
    var files: [ContextAttachment] = []
    var chosen: Int?
  }
  @MainActor final class Garden: ObservableObject, ConversationMemory {
    static let names = ["萌芽", "展叶", "分枝", "繁茂"]
    @Published private(set) var book = Journal()
    private var records: [UUID: PersonalMemory.Record] = [:]
    private func reindex(_ journal: Journal) {
      var next: [UUID: PersonalMemory.Record] = [:]
      for item in journal.entries where item.saved {
        if let old = records[item.id], old.text == item.text {
          next[item.id] = old
        } else {
          next[item.id] = PersonalMemory.Record(item)
        }
      }
      records = next
    }
    @Published var problem: String?
    @Published var selected: UUID?
    @Published var grew = false
    var stage: Int { book.dates.count - 1 }
    var days: Int { day(book.dates[0], Date()) }
    func day(_ a: Date, _ b: Date) -> Int {
      let c = Calendar.current
      return max(
        1,
        (c.dateComponents([.day], from: c.startOfDay(for: a), to: c.startOfDay(for: b)).day ?? 0)
          + 1)
    }
    private let file = ChatStorage.directory.appendingPathComponent("garden.json")
    private var readable = true
    init() {
      do {
        if FileManager.default.fileExists(atPath: file.path) {
          let loaded = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file))
          guard (1...4).contains(loaded.dates.count) else { throw APIError.message("生长记录无效") }
          reindex(loaded)
          book = loaded
        } else {
          try write(book)
        }
      } catch {
        readable = false
        problem = "无法读取生长记录，已停止写入。"
      }
    }
    private func write(_ value: Journal) throws {
      guard readable else { throw APIError.message("记录暂不可用") }
      try FileManager.default.createDirectory(
        at: ChatStorage.directory, withIntermediateDirectories: true)
      try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtection])
      reindex(value)
      book = value
    }
    @discardableResult func change(_ edit: (inout Journal) -> Void) -> Bool {
      var next = book
      edit(&next)
      do {
        try write(next)
        return true
      } catch {
        problem = "未能保存，请解锁设备后重试。"
        return false
      }
    }
    var pending: [Memory] { book.entries.filter { !$0.saved } }
    func recall(_ query: String) -> [String] {
      related(query).map(\.text)
    }
    private func related(_ query: String) -> [PersonalMemory.Record] {
      PersonalMemory.related(query, from: book.entries.compactMap { records[$0.id] })
    }
    // New bubbles are a view of saved memories. Older pending items remain
    // reviewable without being silently promoted into the model context.
    var bubbles: [Memory] {
      var topics = Set<String>()
      let recent = book.entries.filter { $0.saved && $0.automatic != nil && topics.insert($0.topic).inserted }
      return Array(recent.prefix(3)) + pending
    }

    private var extraction: Task<Void, Never>?
    private var inFlight = Set<UUID>()
    private var revision = 0

    func command(_ message: ChatMessage, source: UUID) -> String? {
      guard message.role == "user", let target = PersonalMemory.forgetTarget(message.text) else { return nil }
      let matches = book.entries.filter { $0.saved && PersonalMemory.key($0.text).contains(target) }
      let exact = matches.filter { PersonalMemory.key($0.text) == target }
      let items = exact.isEmpty ? matches : exact
      guard target.count >= 2, items.count <= 1 else { return "请在记忆页选择要忘记的内容。" }
      guard let item = items.first else { return "没有找到对应的长期记忆。" }
      forget(item.id)
      return book.entries.contains(where: { $0.id == item.id })
        ? "没有删除这条记忆。" : "已忘记这条记忆。原聊天记录会保留。"
    }

    // Serialise analyses, never chat. Each new turn sees the previous results.
    // Deletion/edit invalidates outstanding responses before they can recreate a fact.
    func consider(_ message: ChatMessage, source: UUID, store: AppStore) {
      let provider = store.config.agent.provider
      guard message.role == "user", message.memoryCommand != true,
        message.attachments?.isEmpty != false, !provider.apiKey.isEmpty,
        !message.text.isEmpty, message.text.count <= 4000, PersonalMemory.safe(message.text),
        !message.text.hasPrefix("「"), !book.credited.contains(message.id),
        !book.entries.contains(where: { ($0.sourceMessage ?? $0.id) == message.id }),
        inFlight.insert(message.id).inserted else { return }
      let previous = extraction
      let version = revision
      extraction = Task(priority: .utility) { [weak self, weak store] in
        await previous?.value
        guard let self else { return }
        defer {
          inFlight.remove(message.id)
          if inFlight.isEmpty { extraction = nil }
        }
        guard let store, version == revision, store.config.agent.provider == provider,
          let chat = store.conversations.first(where: { $0.id == source }),
          let offset = chat.messages.firstIndex(where: { $0.id == message.id }) else { return }
        let context = chat.messages[..<offset].suffix(6).compactMap { previous -> String? in
          guard previous.role == "user", previous.memoryCommand != true,
            previous.attachments?.isEmpty != false, previous.text.count <= 400,
            !previous.text.hasPrefix("「"), PersonalMemory.safe(previous.text) else { return nil }
          return previous.text
        }
        let candidates = related(message.text)
        do {
          let facts = try await MemoryModel(provider: provider).extract(
            current: message.text, context: Array(context.suffix(2)), existing: candidates.map(\.text))
          guard !Task.isCancelled, version == revision, store.config.agent.provider == provider,
            store.conversations.first(where: { $0.id == source })?.messages.contains(where: {
              $0.id == message.id && $0.text == message.text
            }) == true else { return }
          save(facts, from: message, source: source, candidates: candidates)
        } catch {
          DeviceLog.shared.failure("记忆整理", error)
        }
      }
    }

    private func save(_ facts: [MemoryModel.Fact], from message: ChatMessage, source: UUID,
                      candidates: [PersonalMemory.Record]) {
      guard !facts.isEmpty else { return }
      var seen = Set(book.entries.map { PersonalMemory.key($0.text) })
      var remove = Set<UUID>()
      var additions: [Memory] = []
      for fact in facts {
        guard seen.insert(PersonalMemory.key(fact.text)).inserted else { continue }
        if let index = fact.replaces {
          guard candidates.indices.contains(index),
            let old = book.entries.first(where: { $0.id == candidates[index].id }),
            old.automatic == true, old.date <= message.date, remove.insert(old.id).inserted else { continue }
        }
        additions.append(Memory(id: UUID(), source: source, topic: fact.topic, text: fact.text,
          date: message.date, saved: true, automatic: true, sourceMessage: message.id,
          keywords: [fact.category].compactMap { $0 } + fact.keywords, general: fact.general))
      }
      guard !additions.isEmpty else { return }
      change { journal in
        journal.entries.removeAll { remove.contains($0.id) }
        journal.entries.insert(contentsOf: additions, at: 0)
      }
    }
    func update(_ item: Memory, water: Bool = false) {
      guard let index = book.entries.firstIndex(where: { $0.id == item.id }),
        !water || !book.entries[index].saved
      else { return }
      var m = item
      m.text = m.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !m.text.isEmpty, !book.entries.contains(where: { $0.id != m.id && $0.text == m.text })
      else {
        problem = "请填写一条不同的记忆。"
        return
      }
      if item.text != book.entries[index].text {
        if m.saved { m.automatic = false }
        m.keywords = nil
        m.general = false
        m.date = Date()
      }
      let previous = stage
      let ok = change { j in
        if water {
          m.saved = true
          m.date = Date()
          if j.credited.insert(m.id).inserted, previous < 3,
            j.credited.count >= [4, 14, 36][previous]
          {
            j.dates.append(m.date)
          }
        }
        j.entries.remove(at: index)
        j.entries.insert(m, at: 0)
      }
      if ok {
        revision += 1
        selected = nil
        grew = stage > previous
      }
    }
    func forget(_ id: UUID) {
      if change({ $0.entries.removeAll { $0.id == id } }) { revision += 1; selected = nil }
    }
    func removeFile(_ item: ContextAttachment) {
      guard book.files.contains(where: { $0.id == item.id }) else { return }
      if change({ $0.files.removeAll { $0.id == item.id } }) {
        try? FileManager.default.removeItem(at: item.url)
      }
    }
    func chooseIcon(_ i: Int) {
      guard stage == 3, Self.names.indices.contains(i) else { return }
      if change({ $0.chosen = i }) { syncIcon() }
    }
    private var switching = false
    func syncIcon() {
      guard ChatStorage.fixture == nil else { return }
      let app = UIApplication.shared
      guard app.applicationState == .active, app.supportsAlternateIcons, !switching else { return }
      let choice = stage == 3 ? (book.chosen ?? stage) : stage
      let icon: [String?] = [nil, "Leaves", "Branch", "Bloom"]
      guard icon.indices.contains(choice), app.alternateIconName != icon[choice] else { return }
      switching = true
      app.setAlternateIconName(icon[choice]) { error in
        Task { @MainActor in
          self.switching = false
          if let error { self.problem = error.localizedDescription }
        }
      }
    }
    func files(_ store: AppStore) -> [ContextAttachment] {
      var seen = Set<UUID>()
      let history = store.conversations.sorted { $0.updatedAt > $1.updatedAt }.flatMap {
        $0.messages.reversed().flatMap { $0.attachments ?? [] }
      }
      return (book.files + history).filter {
        seen.insert($0.id).inserted && FileManager.default.fileExists(atPath: $0.url.path)
      }
    }
  }
  struct Dew: View {
    let text: String
    var size: CGFloat = 80
    var gold = true
    var body: some View {
      Image(gold ? "Dew1" : "Dew0").resizable().frame(width: size * 4 / 3, height: size * 4 / 3)
        .frame(width: size, height: size)
        .overlay {
          Text(text).font(.system(size: size >= 78 ? 16 : 14, weight: .medium)).lineLimit(1)
            .minimumScaleFactor(0.7).padding(6)
        }
    }
  }
  struct GardenView: View {
    @EnvironmentObject var garden: Garden
    @EnvironmentObject var store: AppStore
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var section = 0
    @State private var search = false
    @State private var query = ""
    @State private var reverse = false
    @State private var viewport: CGFloat = 612
    @State private var contentWidth: CGFloat = 0
    var spread: Bool { contentWidth >= 720 && !search }
    @State private var floating = false
    @State private var edit = ""
    @State private var absorbing: Memory?
    @State private var falling = false
    @State private var preview: ContextAttachment?
    @State private var importing = false
    @State private var more = false
    @State private var note = ""
    @AppStorage("season") var season = 0
    func openBubble(_ m: Memory) {
      if m.saved { store.navigate(.memory(m.id)) }
      else { garden.selected = m.id }
    }
    var chosen: Memory? { garden.pending.first { $0.id == garden.selected } }
    var body: some View {
      VStack(spacing: 0) {
        HStack {
          CircleControl(icon: "clock.arrow.circlepath", label: "生长记录") { store.navigate(.growth) }
          Spacer()
          CircleControl(icon: search ? "xmark" : "magnifyingglass", label: search ? "关闭搜索" : "搜索") {
            search.toggle()
            query = ""
            garden.selected = nil
            garden.grew = false
          }
        }.overlay { Wordmark(size: 23).offset(y: -4) }.padding(.horizontal, 12).frame(height: 54)
        if search {
          TextField("搜索记忆和文件", text: $query).padding(14).background(
            .white.opacity(0.75), in: Capsule()
          ).padding(.horizontal)
        }
        let layout =
          spread ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
          if spread { tree.frame(maxWidth: 390).frame(maxHeight: .infinity) }
          ScrollView {
            if !search && !spread { tree }
            if let chosen {
              review(chosen).frame(minHeight: spread ? viewport : 0)
            } else if garden.grew {
              VStack(spacing: 16) {
                Text("相伴第 \(garden.days) 天").font(.subheadline)
                Text(["萌芽", "新叶舒展开了", "长出了第一根侧枝", "枝叶繁茂"][garden.stage]).font(.title2.bold())
                if garden.stage == 2 {
                  Text("还记得刚长出两片叶子的时候吗？").foregroundStyle(Theme.accent).font(.subheadline)
                }
                Button {
                  garden.grew = false
                  store.navigate(.growth)
                } label: {
                  Text("查看生长记录").primaryAction().frame(width: 192)
                }.padding(.top, 9)
              }.padding()
            } else {
              LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                  VStack(spacing: 0) { feed }.frame(
                    maxWidth: .infinity, minHeight: search ? 0 : max(0, viewport - 54),
                    alignment: .top)
                } header: {
                  filter
                }
              }
            }
          }.coordinateSpace(name: "feed").onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            viewport = $0
          }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: spread ? .infinity : 544)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }.frame(maxWidth: 1000).onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        contentWidth = $0
      }.onAppear {
        edit = chosen?.text ?? ""
        floating = true
      }
      .onChange(of: garden.selected) { _, _ in
        edit = chosen?.text ?? ""
        if chosen != nil {
          section = 0
          search = false
        }
      }
      .sheet(item: $preview) { AttachmentPreview(attachment: $0) }
      .confirmationDialog("记忆", isPresented: $more) {
        ForEach(garden.bubbles) { m in Button(String(m.text.prefix(35))) { openBubble(m) }
        }
      }
      .fileImporter(
        isPresented: $importing,
        allowedContentTypes: section == 2
          ? [.image] : [.pdf, .plainText, .commaSeparatedText, .json, .image, .text]
      ) { result in
        Task {
          do {
            let url = try result.get()
            let item = try await Task.detached { try AttachmentStorage.document(url) }.value
            garden.change { $0.files.insert(item, at: 0) }
            section = item.kind == "image" ? 2 : 1
          } catch { garden.problem = error.localizedDescription }
        }
      }
    }
    var tree: some View {
      let height: CGFloat = chosen != nil ? 329 : garden.grew ? 384 : 353
      let scale = min(1, max(0.64, (viewport - (spread ? 0 : 245)) / height))
      return GeometryReader { geo in
        let w = geo.size.width
        ZStack {
          Ellipse().fill(.black.opacity(0.15)).blur(radius: 6).frame(width: 120, height: 8)
            .position(x: w / 2, y: chosen != nil ? 300 : garden.grew ? 354 : 281)
          Herb(stage: garden.stage, size: garden.stage > 1 ? 188 : 154).position(
            x: w / 2, y: chosen != nil ? 210 : garden.grew ? 257 : 193)
          if let absorbing, falling, absorbing.id == garden.book.entries.first?.id {
            ForEach(0..<6, id: \.self) { i in
              let radius = CGFloat([2, 4, 6, 8, 11, 16][i])
              Image("Dew1").resizable().frame(width: radius * 2.67, height: radius * 2.67)
                .position(
                  x: w * [0.33, 0.38, 0.43, 0.49, 0.53, 0.57][i], y: [54, 67, 77, 83, 98, 120][i]
                ).transition(.opacity)
            }
          }
          if garden.grew || absorbing != nil {
            RadialGradient(
              colors: [Color(hex: 0xFDFFBD).opacity(0.93), .clear], center: .center, startRadius: 0,
              endRadius: 45
            )
            .frame(width: 94, height: 94).position(x: w / 2 + 24, y: 151).transition(.opacity)
            ForEach(0..<4, id: \.self) { i in
              Image(systemName: "sparkle").font(.system(size: i == 0 ? 12 : 8)).foregroundStyle(
                Color(hex: 0x758747)
              )
              .position(x: w * [0.31, 0.24, 0.46, 0.70][i], y: [166, 230, 191, 266][i])
            }
          }
          let bubbles = garden.bubbles
          ForEach(
            Array(
              (absorbing.map { [$0] + bubbles } ?? bubbles).prefix(3).enumerated()),
            id: \.element.id
          ) { i, m in
            let active = absorbing?.id == m.id && falling
            Button {
              if i == 2 && bubbles.count > 3 { more = true } else { openBubble(m) }
            } label: {
              Dew(
                text: i == 2 && bubbles.count > 3 ? "+\(bubbles.count-2)" : m.topic,
                size: garden.selected == m.id ? 96 : [80, 70, 60][i], gold: i == 0)
            }.accessibilityLabel(i == 2 && bubbles.count > 3 ? "更多记忆" : m.text)
              .accessibilityIdentifier("memoryBubble-\(i)").allowsHitTesting(absorbing == nil)
              .offset(y: floating && !reduced ? -4 : 3)
              .animation(
                reduced
                  ? nil
                  : .easeInOut(duration: 2.3 + Double(i) * 0.25).repeatForever(autoreverses: true),
                value: floating
              )
              .scaleEffect(active ? 0.1 : 1).opacity(active ? 0 : 1)
              .position(
                x: active ? w / 2 + 24 : w * [0.33, 0.78, 0.16][i],
                y: active ? 151 : [57, 97, 172][i])
          }
          if chosen == nil && !garden.grew {
            Text(note.isEmpty ? "\(Garden.names[garden.stage])   ·   相伴第 \(garden.days) 天" : note)
              .font(.subheadline.weight(.medium)).foregroundStyle(
                Color(hex: Season.tones[Season.current(season)])
              ).position(x: w / 2, y: 318)
          }
        }
      }.frame(height: height).scaleEffect(scale, anchor: .top).frame(
        height: height * scale, alignment: .top)
    }
    func review(_ m: Memory) -> some View {
      VStack(alignment: .leading, spacing: 21) {
        HStack {
          Text("来自「\(store.conversations.first{$0.id==m.source}?.title ?? "对话")」").lineLimit(1)
          Spacer()
          Button {
            garden.selected = nil
          } label: {
            Image(systemName: "xmark")
          }.accessibilityLabel("关闭")
        }.font(.subheadline).foregroundStyle(Theme.secondary)
        TextField("记忆内容", text: $edit, axis: .vertical).lineLimit(1...3).font(.title3.bold())
          .focused($editing)
        Text("浇灌后保存在本机，相关对话会将它提供给模型。").font(.subheadline).foregroundStyle(Theme.secondary)
        HStack(spacing: 27) {
          Button("编辑") { editing = true }
          Button("忽略") { garden.forget(m.id) }.foregroundStyle(Theme.secondary)
          Button {
            editing = false
            var updated = m
            updated.text = edit
            garden.update(updated, water: true)
            guard garden.book.entries.contains(where: { $0.id == m.id && $0.saved }) else { return }
            note = "已保存到本机"
            if !reduced {
              absorbing = m
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                withAnimation(.easeIn(duration: 0.62)) { falling = true }
              }
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                absorbing = nil
                falling = false
              }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { note = "" }
          } label: {
            Label("浇灌 thyme", systemImage: "drop.fill").primaryAction()
          }.disabled(edit.isEmpty)
        }.padding(.top, 10).font(.subheadline.weight(.medium)).disabled(absorbing != nil)
      }.padding(.horizontal, 26).padding(.vertical, viewport < 570 ? 18 : 30).lens(0.76).padding(
        .horizontal, 17
      ).padding(
        .vertical, 8
      ).disabled(absorbing != nil)
    }
    @FocusState var editing: Bool
    var filter: some View {
      HStack(spacing: 24) {
        ForEach(0..<3, id: \.self) { i in
          Button {
            section = i
          } label: {
            Text(["记忆", "文件", "图片"][i]).font(section == i ? .title2.bold() : .body)
              .foregroundStyle(section == i ? Theme.ink : Theme.secondary).frame(
                minWidth: 46, minHeight: 54
              )
              .overlay(alignment: .bottom) {
                if section == i {
                  Capsule().fill(Color(hex: Season.tones[Season.current(season)])).frame(
                    height: 2.5)
                }
              }
          }
        }
        Spacer()
        if section == 0 {
          CircleControl(icon: "slider.horizontal.3", label: "切换时间排序") { reverse.toggle() }
        } else {
          CircleControl(icon: "plus", label: "导入") { importing = true }
        }
      }.padding(.leading, 24).padding(.trailing, 12).overlay(alignment: .bottom) {
        Divider().padding(.horizontal, 24)
      }.background {
        GeometryReader { g in
          if g.frame(in: .named("feed")).minY < 1 && garden.book.entries.count > 6 {
            Rectangle().fill(.ultraThinMaterial)
          }
        }
      }
    }
    @ViewBuilder var feed: some View {
      if section == 0 {
        let items = garden.book.entries.filter {
          $0.saved
            && (query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)
              || $0.topic.contains(query))
        }
        if items.isEmpty {
          Text(query.isEmpty ? "聊到你的习惯和偏好时，记忆会出现在这里。" : "没有找到记忆").font(.subheadline).foregroundStyle(
            Theme.secondary
          ).padding(.top, 36)
        }
        ForEach(reverse ? Array(items.reversed()) : items) { m in
          Button {
            store.navigate(.memory(m.id))
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 8) {
                Text(m.text).font(.body.weight(.medium)).lineLimit(2).multilineTextAlignment(
                  .leading)
                Text(m.date.memoryTime + "    ·    " + m.topic).font(.footnote).foregroundStyle(
                  Theme.secondary)
              }
              Spacer()
              Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondary)
            }.frame(minHeight: 87).contentShape(Rectangle())
          }.padding(.horizontal, 24)
          Divider().padding(.horizontal, 24)
        }
      } else {
        let list = garden.files(store).filter {
          ($0.kind == "image") == ((section == 2))
            && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }
        if list.isEmpty { Text("暂无内容").foregroundStyle(Theme.secondary).padding(.top, 40) }
        ForEach(list) { a in
          HStack {
            Button {
              preview = a
            } label: {
              FileRow(item: a)
            }
            Spacer()
            Menu {
              Button("添加到对话") {
                do {
                  try store.reuse(a)
                  store.tab = 0
                } catch { garden.problem = error.localizedDescription }
              }
              if garden.book.files.contains(where: { $0.id == a.id }) {
                Button("删除", role: .destructive) { garden.removeFile(a) }
              }
            } label: {
              Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.accessibilityLabel("文件操作")
          }.padding(.horizontal, 24)
          Divider().padding(.leading, 80)
        }
      }
    }
  }
  struct Paper: View {
    let name: String
    var body: some View {
      let ext = String((name as NSString).pathExtension.prefix(4)).uppercased()
      let color =
        ext == "PDF" ? Color(hex: 0xA15A43) : ext == "TXT" ? Color(hex: 0x566F84) : Theme.accent
      VStack(alignment: .leading, spacing: 4) {
        ForEach(0..<3, id: \.self) { i in
          Capsule().fill(color.opacity(0.55)).frame(width: i == 2 ? 13 : 22, height: 1.3)
        }
        Text(ext).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).padding(.top, 2)
      }.frame(width: 40, height: 48).background(
        color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
  }
  struct FileRow: View {
    let item: ContextAttachment
    var body: some View {
      HStack(spacing: 14) {
        if let data = item.imageData {
          ScreenshotImage(data: data).frame(width: 46, height: 48)
        } else {
          Paper(name: item.name)
        }
        VStack(alignment: .leading, spacing: 6) {
          Text(item.name).lineLimit(1)
          Text(item.detail).font(.caption).foregroundStyle(Theme.secondary)
        }
      }.frame(minHeight: 80)
    }
  }
#endif
