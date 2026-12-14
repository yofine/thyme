#if os(iOS)
  import SwiftUI

  struct Preferences: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var garden: Garden
    @AppStorage("season") var season = 0
    private var configurationStatus: String {
      switch (store.config.hasModel, store.config.hasDesktop) {
      case (true, true): "已保存到本机"
      case (true, false): "已配置模型"
      case (false, true): "已配置云电脑"
      case (false, false): "未设置"
      }
    }
    var body: some View {
      Page("设置") {
        ScrollView {
          VStack(spacing: 0) {
            Herb(stage: 1, size: 62).padding(.top, 38)
            Wordmark(size: 30).padding(.bottom, 52)
            VStack(spacing: 0) {
              row(
                "slider.horizontal.3", "模型与云电脑", configurationStatus,
                .modelSettings)
              Divider().padding(.leading, 42)
              row("link", "连接器", "", .connectors)
              Divider().padding(.leading, 42)
              row(
                "sun.horizon", "外观",
                season < 0 ? "跟随季节" : ["春 · 晨露", "夏 · 林荫", "秋 · 斜阳", "冬 · 薄霜"][season], .look)
            }.panel().padding(.horizontal, 18)
          }
        }
        Text("thyme   0.1").font(.footnote).foregroundStyle(Theme.secondary).padding(.bottom, 31)
      }
    }
    func row(_ icon: String, _ title: String, _ status: String, _ route: AppRoute) -> some View {
      Button {
        store.navigate(route)
      } label: {
        HStack(spacing: 14) {
          Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Theme.accent).frame(
            width: 26)
          Text(title).font(.body.weight(.medium))
          Spacer(minLength: 2)
          Text(status).font(.subheadline).foregroundStyle(Theme.secondary)
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondary)
        }.frame(minHeight: 66).contentShape(Rectangle())
      }.accessibilityLabel(title)
    }
  }

  struct ConnectionForm: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var apiKey = ""
    @State private var model = ProviderConfig.bailian.model
    private var models: [String] {
      let choices = [ProviderConfig.bailian.model, "qwen3.8-max", "qwen3.7-plus"]
      return choices.contains(model) ? choices : choices + [model]
    }
    private var modelKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cloudKey: String { cloud.apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var existing: ProviderConfig {
      let saved = store.config.agent.provider
      return saved.isBailian ? saved : .bailian
    }
    private var savedCloudKey: String {
      store.config.cloud?.apiKey ?? store.config.agent.desktop?.apiKey ?? ""
    }
    @State private var cloud = CloudSandboxConfig()
    @State private var error = ""
    @State private var loaded = false
    var body: some View {
      Page("模型与云电脑") {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              Label("模型", systemImage: "circle.hexagongrid").font(.headline)
              Spacer()
              Text("阿里云百炼").font(.subheadline).foregroundStyle(Theme.secondary)
            }.padding(.horizontal, 8)
            VStack(spacing: 0) {
              key("填写百炼密钥", $apiKey)
              Divider()
              HStack {
                Text("模型")
                Spacer()
                Menu {
                  Picker("模型", selection: $model) {
                    ForEach(models, id: \.self) { name in Text(verbatim: name).tag(name) }
                  }
                } label: {
                  HStack(spacing: 7) {
                    Text(verbatim: model).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                  }.foregroundStyle(Theme.secondary).frame(minHeight: 55)
                }.accessibilityIdentifier("bailianModel").accessibilityLabel(model)
              }
            }.panel()
            if modelKey.hasPrefix("sk-") {
              Text(modelKey.hasPrefix("sk-sp-") ? "Token Plan" : "按量付费")
                .font(.footnote).foregroundStyle(Theme.secondary).padding(.leading, 8)
            }
            HStack {
              Label("云电脑", systemImage: "cloud").font(.headline)
              Spacer()
              Text("阿里云 FC").font(.subheadline).foregroundStyle(Theme.secondary)
            }.padding(.horizontal, 8).padding(.top, 24)
            VStack(spacing: 0) {
              key("填写沙箱密钥", $cloud.apiKey)
            }.panel()
            if !error.isEmpty { Text(error).foregroundStyle(Theme.warning) }
            if store.activeWork || store.computerWorking || store.desktopFrame != nil {
              Text("请先结束当前任务或桌面会话，再保存设置。").font(.footnote)
            }
          }.textInputAutocapitalization(.never).autocorrectionDisabled().padding(18).padding(
            .top, 7)
        }.scrollDismissesKeyboard(.interactively)
        VStack(spacing: 8) {
          Label("密钥保存在这台设备的钥匙串中。", systemImage: "lock")
        }
        .font(.footnote).foregroundStyle(Theme.secondary).padding(.bottom, 26)
      }.pageAction {
        Button("保存", action: save).foregroundStyle(Theme.accent).padding(.horizontal, 21).frame(
          height: 54
        ).disabled(disabled).opacity(disabled ? 0.4 : 1)
      }.onAppear {
        guard !loaded else { return }
        loaded = true
        apiKey = existing.apiKey
        model = existing.model.isEmpty ? ProviderConfig.bailian.model : existing.model
        if let saved = store.config.cloud {
          cloud = saved
        } else if let d = store.config.agent.desktop {
          cloud.apiKey = d.apiKey
          cloud.domain = d.domain
          cloud.apiUrl = d.apiUrl
        }
      }
    }
    var disabled: Bool {
      let unchanged =
        modelKey == existing.apiKey && cloudKey == savedCloudKey
        && (modelKey.isEmpty || model == existing.model)
      return !loaded || unchanged
        || store.computerWorking || store.activeWork
        || store.desktopFrame != nil
    }
    func key(_ hint: String, _ value: Binding<String>) -> some View {
      HStack {
        Text("API Key")
        SecureField(hint, text: value, prompt: Text(hint).foregroundColor(Theme.secondary))
          .multilineTextAlignment(.trailing).accessibilityLabel(hint)
        if !value.wrappedValue.isEmpty {
          Image(systemName: "lock").font(.subheadline).foregroundStyle(Theme.secondary)
        }
      }.frame(minHeight: 55)
    }
    func save() {
      guard !disabled else { return }
      var next = store.config
      if modelKey != existing.apiKey || (!modelKey.isEmpty && model != existing.model) {
        next.agent.provider = .bailian(key: modelKey, model: model)
      }
      if cloudKey != savedCloudKey {
        if cloudKey.isEmpty {
          next.removeCloud()
        } else {
          cloud.apiKey = cloudKey
          next.configureCloud(cloud)
        }
      }
      do {
        try store.save(next)
        dismiss()
      } catch { self.error = error.localizedDescription }
    }
  }
#endif
