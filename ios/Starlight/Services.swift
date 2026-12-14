#if os(iOS)
  import SwiftUI

  enum Service: String, CaseIterable, Identifiable {
    case ding, bridge, gmail, aliyun, github, podcast
    var id: String { rawValue }
    private var position: Int {
      switch self {
      case .ding: 0
      case .bridge: 1
      case .gmail: 2
      case .aliyun: 3
      case .github: 4
      case .podcast: 5
      }
    }
    var name: String { ["钉钉", "长桥", "Gmail", "阿里云 CLI", "GitHub", "小宇宙"][position] }
    var summary: String {
      ["查看日程和待办", "查看行情、自选股和持仓", "搜索邮件、整理摘要", "查询云资源和运行状态", "查看仓库、Issue 和 PR", "整理公开播客链接"][position]
    }
    var permission: String {
      [
        "仅查看你的日程和待办。", "thyme 只查看行情、自选股和持仓。", "只读取邮件内容，不发送邮件。", "仅查询资源和运行状态，不修改云资源。",
        "仅查看所选仓库的 Issue 和 PR。", "",
      ][position]
    }
    var note: String {
      switch self {
      case .bridge: return "不下单、不修改订单，可随时断开。"
      case .github: return "你可以在 GitHub 选择允许访问的仓库。"
      default: return "你可以随时断开连接。"
      }
    }
    func badge(_ size: CGFloat) -> some View {
      let colors: [UInt32] = [0x28649C, 0x316A5A, 0xA7483C, 0xAA5C21, 0x3F4753, 0x335CC0]
      let tone = Color(hex: colors[position])
      return Image(
        systemName: [
          "calendar", "chart.xyaxis.line", "envelope", "cloud",
          "chevron.left.forwardslash.chevron.right", "headphones",
        ][position]
      ).font(.system(size: size * 0.44)).foregroundStyle(tone)
        .frame(width: size, height: size).background(
          Color(hex: [0xDCEBFC, 0xDCEEE6, 0xF6E6E0, 0xFAEBDD, 0xE7E9EB, 0xE4EBFB][position])
        ).clipShape(RoundedRectangle(cornerRadius: size * 0.3))
    }
  }
  @MainActor protocol ServiceAccess {
    func authorized() async throws -> Set<Service>
    func authorize(_ service: Service) async throws
    func disconnect(_ service: Service) async throws
  }
  struct Services: View {
    @EnvironmentObject var store: AppStore
    var access: (any ServiceAccess)? = nil
    @State var selected: Service?
    @State var linked = Set<Service>()
    @State var available = false
    @State var problem = ""
    @State var link = ""
    @State var work: Task<Void, Never>?
    var body: some View {
      Page("连接器") {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(Service.allCases) { s in
              Button {
                link = ""
                problem = ""
                selected = s
              } label: {
                HStack(spacing: 14) {
                  s.badge(46)
                  VStack(alignment: .leading, spacing: 6) {
                    Text(s.name).font(.body.weight(.medium))
                    Text(s.summary).font(.footnote).foregroundStyle(Theme.secondary)
                      .multilineTextAlignment(.leading)
                  }
                  Spacer(minLength: 0)
                  if s == .podcast {
                    Text("添加链接").foregroundStyle(Theme.accent).font(.subheadline)
                  } else if linked.contains(s) {
                    Text("已授权  ›").foregroundStyle(Theme.accent)
                  } else {
                    Text(available ? "连接" : "不可用").font(.subheadline.weight(.medium))
                      .foregroundStyle(Theme.accent).frame(width: 72, height: 34).background(
                        Theme.accent.opacity(0.096), in: Capsule())
                  }
                }.frame(minHeight: 88).contentShape(Rectangle())
              }.accessibilityLabel(s.name)
              if s != .podcast { Divider().padding(.leading, 60) }
            }
            if !problem.isEmpty && selected == nil {
              Text(problem).font(.footnote).foregroundStyle(Theme.warning)
            }
          }.padding(.horizontal, 24).padding(.top, 13)
        }
      }.task {
        guard let access else { return }
        do {
          linked = try await access.authorized()
          available = true
        } catch { problem = "无法读取授权状态" }
      }.sheet(
        item: $selected,
        onDismiss: {
          work?.cancel()
          work = nil
          problem = ""
        }
      ) { s in sheet(s) }
    }
    func sheet(_ s: Service) -> some View {
      ScrollView {
        VStack(spacing: 18) {
          s.badge(58)
          Text(s == .podcast ? "添加小宇宙链接" : "连接" + s.name).font(.title2.bold())
          if s == .podcast {
            TextField(
              "粘贴公开节目或单集链接", text: $link,
              prompt: Text("粘贴公开节目或单集链接").foregroundColor(Theme.secondary)
            ).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
              .padding().background(
                Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
          } else {
            Text(s.permission).font(.subheadline)
            Text(s.note).font(.footnote).foregroundStyle(Theme.secondary)
          }

          if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(Theme.warning) }
          if !available && s != .podcast {
            Text(access == nil ? "授权服务尚未接入" : "暂时无法读取授权状态").font(.headline).foregroundStyle(
              Theme.secondary
            )
            .frame(maxWidth: .infinity, minHeight: 54).background(
              Theme.accent.opacity(0.09), in: Capsule()
            ).padding(.top, 17)
          } else {
            Button {
              if s == .podcast { attachLink() } else { connect(s) }
            } label: {
              Text(
                work != nil
                  ? "处理中…"
                  : s == .podcast ? "添加到对话" : linked.contains(s) ? "断开连接" : "前往 \(s.name) 授权"
              ).primaryAction()
            }
            .disabled(work != nil).padding(.top, 20)
          }
        }.padding(.horizontal, 21).padding(.top, 32).padding(.bottom, 18)
      }.overlay(alignment: .topTrailing) { SheetClose(label: "取消") { selected = nil }.padding(10) }
        .presentationBackground(Color(hex: 0xFAFBF6)).presentationDragIndicator(.visible)
        .presentationDetents([.height(347), .large])
    }
    func attachLink() {
      let input = link.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let u = URL(string: input), u.scheme == "https",
        ["xiaoyuzhoufm.com", "www.xiaoyuzhoufm.com"].contains(u.host ?? ""), u.user == nil,
        u.password == nil, u.pathComponents.count == 3,
        ["episode", "podcast"].contains(u.pathComponents[1])
      else {
        problem = "请输入小宇宙公开节目或单集的 HTTPS 链接。"
        return
      }
      store.draft += (store.draft.isEmpty ? "" : " ") + input
      selected = nil
      store.tab = 0
      store.navigationPath = []
      store.showingHistory = false
    }
    func connect(_ s: Service) {
      guard let access else {
        problem = "\(s.name) 授权服务尚未接入，未读取任何账号数据。"
        return
      }
      work = Task {
        defer { work = nil }
        do {
          if linked.contains(s) {
            try await access.disconnect(s)
          } else {
            try await access.authorize(s)
          }
          try Task.checkCancellation()
          let refreshed = try await access.authorized()
          try Task.checkCancellation()
          linked = refreshed
          selected = nil
        } catch { if !Task.isCancelled { problem = "操作未完成，请稍后重试。" } }
      }
    }
  }
#endif
