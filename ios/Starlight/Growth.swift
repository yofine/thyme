#if os(iOS)
  import SwiftUI
  struct MemoryPage: View {
    let id: UUID
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var garden: Garden
    @Environment(\.dismiss) var dismiss
    @State var edit = false
    @State var text = ""
    @State var forget = false
    @State var preview: ContextAttachment?
    var body: some View {
      Page("记忆") {
        if let m = garden.book.entries.first(where: { $0.id == id }) {
          let source = store.conversations.first { $0.id == m.source }
          ScrollView {
            VStack(spacing: 22) {
              Dew(text: m.topic, size: 86).padding(.top, 34)
              if edit {
                TextField("记忆内容", text: $text, axis: .vertical).padding().panel()
              } else {
                Text(m.text).font(.title3.bold()).padding(.top, 14)
              }
              Text(m.date.thymeTime + (m.automatic == true ? "  ·  自动记住" : "  ·  已保存")).font(.subheadline).foregroundStyle(
                Theme.secondary)
              Text(PersonalMemory.eligible(m.text) ? "相关对话会将这条记忆提供给模型。" : "这条记忆仅保存在本机。")
                .font(.footnote).foregroundStyle(Theme.secondary)
              if let msg = source?.messages.first(where: { $0.id == (m.sourceMessage ?? m.id) }) {
                caption("来自对话")
                Button {
                  store.select(m.source)
                  store.focusMessage = msg.id
                } label: {
                  HStack {
                    Image(systemName: "bubble.left")
                    Text(msg.text).lineLimit(3)
                    Spacer()
                    Image(systemName: "chevron.right")
                  }
                }
                let files = source?.messages.flatMap { $0.attachments ?? [] } ?? []
                if !files.isEmpty { caption("同一段对话里的文件") }
                ForEach(files) { a in
                  Button {
                    preview = a
                  } label: {
                    FileRow(item: a)
                  }
                }
              } else {
                Text("来源消息已删除").font(.caption)
              }
              Button("忘记这条记忆", role: .destructive) { forget = true }.foregroundStyle(.red).padding()
            }.padding(.horizontal, 24)
          }.sheet(item: $preview) { AttachmentPreview(attachment: $0) }
        }
        if !edit { ThymeTabs() }
      }.pageAction {
        Button(edit ? "完成" : "编辑") {
          guard var m = garden.book.entries.first(where: { $0.id == id }) else { return }
          if edit {
            m.text = text
            garden.update(m)
            if garden.problem != nil { return }
          } else {
            text = m.text
          }
          edit.toggle()
        }.foregroundStyle(Theme.accent).padding(.horizontal, 22).frame(height: 54)
      }.confirmationDialog("忘记这条记忆？", isPresented: $forget) {
        Button("忘记", role: .destructive) {
          garden.forget(id)
          if !garden.book.entries.contains(where: { $0.id == id }) { dismiss() }
        }
      }
    }
    func caption(_ s: String) -> some View {
      Text(s).font(.subheadline).foregroundStyle(Theme.secondary).frame(
        maxWidth: .infinity, alignment: .leading
      ).padding(.top, 30)
    }
  }
  struct Tile: View {
    let stage: Int
    var size: CGFloat = 64
    var body: some View {
      Herb(stage: stage, size: size * 0.74).frame(width: size, height: size).background(
        Color(hex: 0xF7F5EE), in: RoundedRectangle(cornerRadius: size * 0.23)
      ).shadow(color: .black.opacity(0.09), radius: 6, y: 3)
    }
  }
  struct Growth: View {
    @EnvironmentObject var garden: Garden
    var body: some View {
      Page("生长记录") {
        ScrollView {
          ForEach(garden.book.dates.indices.reversed(), id: \.self) { i in
            let d = garden.book.dates[i]
            HStack(spacing: 28) {
              Tile(stage: i, size: 94).overlay(alignment: .bottom) {
                if i > 0 {
                  Rectangle().fill(Theme.accent.opacity(0.23)).frame(width: 1, height: 56).offset(
                    y: 66)
                }
              }
              VStack(alignment: .leading, spacing: 13) {
                Text("第 \(garden.day(garden.book.dates[0],d)) 天").font(.footnote).foregroundStyle(
                  Theme.secondary)
                Text(Garden.names[i]).font(.title2.bold())
                Text(["我们第一次见面。", "新叶慢慢舒展开了。", "第一根侧枝长出来了。", "枝叶已经繁茂。"][i]).font(.subheadline)
                  .foregroundStyle(Theme.accent)
              }
              Spacer()
            }.padding(.horizontal, 27).padding(.vertical, 32)
          }
        }
        ThymeTabs()
      }
    }
  }
  struct Appearance: View {
    @AppStorage("season") var season = 0
    @EnvironmentObject var garden: Garden
    @EnvironmentObject var store: AppStore
    var body: some View {
      Page("外观") {
        ScrollView {
          VStack(alignment: .leading, spacing: 34) {
            Text("四季主题").font(.title3.bold())
            HStack(spacing: 12) {
              ForEach(0..<4, id: \.self) { i in
                let selected = Season.current(season) == i
                Button {
                  season = i
                } label: {
                  VStack(spacing: 16) {
                    Image("Light\(i)").resizable().frame(height: 145).clipShape(
                      RoundedRectangle(cornerRadius: 20)
                    )
                    .overlay { Herb(stage: 1, size: 36) }
                    .overlay {
                      RoundedRectangle(cornerRadius: 22).inset(by: -3).stroke(
                        selected ? Theme.accent : .clear, lineWidth: 2)
                    }
                    .overlay(alignment: .topTrailing) {
                      if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(
                          .white, Theme.accent
                        ).padding(8)
                      }
                    }
                    Text(Season.names[i]).font(.subheadline)
                  }
                }.accessibilityAddTraits(selected ? .isSelected : [])
              }
            }
            Toggle(
              "跟随季节切换",
              isOn: Binding(
                get: { season == -1 }, set: { season = $0 ? -1 : Season.current(season) })
            ).frame(minHeight: 59).panel()
            Text("App 图标").font(.title3.bold()).padding(.top, 24)
            Button {
              store.navigate(.icons)
            } label: {
              let i = garden.book.chosen ?? garden.stage
              HStack(spacing: 18) {
                Tile(stage: i)
                VStack(alignment: .leading, spacing: 6) {
                  Text(Garden.names[i])
                  Text(garden.stage < 3 ? "跟随生长" : "已解锁").font(.subheadline).foregroundStyle(
                    Theme.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote)
              }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.accessibilityLabel("App 图标").accessibilityIdentifier("appIcons")
            Text("随植株自动变化，长到「繁茂」后可自由选择。").font(.footnote).foregroundStyle(Theme.secondary)
          }.padding(23).padding(.top, 5)
        }
      }
    }
  }
  struct Icons: View {
    @EnvironmentObject var garden: Garden
    var body: some View {
      let current = garden.book.chosen ?? garden.stage
      Page("App 图标") {
        ScrollView {
          VStack(spacing: 22) {
            Tile(stage: current, size: 116).padding(.top, 24)
            Text(Garden.names[current]).font(.title2.bold())
            if garden.stage < 3 {
              Text("图标随植株自动变化").font(.subheadline).foregroundStyle(Theme.accent).padding(
                .bottom, 21)
              ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 18) {
                  Circle().fill(i <= current ? Theme.accent : Theme.border).frame(
                    width: 8, height: 8
                  )
                  .overlay {
                    if i == current { Circle().stroke(Theme.accent).frame(width: 16, height: 16) }
                  }
                  .overlay {
                    if i < 3 {
                      Rectangle().fill(Theme.accent.opacity(0.21)).frame(width: 1, height: 54)
                        .offset(y: 37)
                    }
                  }
                  Tile(stage: i, size: 52)
                  Text(Garden.names[i]).fontWeight(i == current ? .bold : .regular)
                  Spacer()
                  Text(
                    i == current
                      ? "当前阶段"
                      : i > current
                        ? "尚未到达" : "第 \(garden.day(garden.book.dates[0],garden.book.dates[i])) 天"
                  ).font(.subheadline).foregroundStyle(Theme.secondary)
                }
              }
              Text("长到「繁茂」后，可自由选择任一阶段的图标。").font(.footnote).foregroundStyle(Theme.secondary)
                .padding(.top, 32)
            } else {
              Text("全部图标已解锁")
              HStack {
                ForEach(0..<4, id: \.self) { i in
                  Button {
                    garden.chooseIcon(i)
                  } label: {
                    VStack {
                      Tile(stage: i, size: 58).overlay {
                        RoundedRectangle(cornerRadius: 16).inset(by: -3).stroke(
                          current == i ? Theme.accent : .clear, lineWidth: 2)
                      }.overlay(alignment: .topTrailing) {
                        if current == i {
                          Image(systemName: "checkmark.circle.fill").foregroundStyle(
                            .white, Theme.accent)
                        }
                      }
                      Text(Garden.names[i]).padding(.top, 12)
                    }.frame(maxWidth: .infinity)
                  }
                }
              }.padding(.vertical, 50)
              Text("选择喜欢的图标，不会改变植株的成长状态。").font(.footnote)
            }
          }.padding(.horizontal, 26)
        }
      }
    }
  }
#endif
