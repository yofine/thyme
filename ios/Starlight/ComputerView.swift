import SwiftUI

struct ComputerPanel: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = "https://example.com"
    @State private var typing = ""
    @State private var zoom: CGFloat = 1
    @State private var clickMode = "click"
    private var active: Bool { store.desktopFrame != nil }
    private var configured: Bool { store.config.agent.desktop != nil }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CircleControl(icon: "chevron.left", label: "返回") { dismiss() }
                VStack(alignment: .leading, spacing: 3) {
                    Text("云电脑").font(.system(size: 19, weight: .semibold))
                }
                Spacer()
                CircleControl(icon: "gearshape", label: "云电脑连接设置") { store.navigate(.desktopSettings) }
                    .disabled(store.computerWorking || active)
            }.padding(.horizontal, 16).padding(.vertical, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if configured { viewport }
                    if active { controls }
                    if let error = store.computerError { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Theme.warning).textSelection(.enabled) }
                    if !active {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(configured ? "在手机上接管桌面" : "连接你的云电脑", systemImage: "desktopcomputer").font(.headline)
                            Text(configured ? "打开网页、点击桌面、输入文字。放大画面后可拖动查看细节。" : "配置阿里云 FC 凭证和桌面模板，阿哈会自动准备运行环境。")
                                .font(.subheadline).foregroundStyle(Theme.secondary).lineSpacing(4)
                            Button { if configured { store.startComputer() } else { store.navigate(.desktopSettings) } } label: {
                                HStack { if store.computerWorking { ProgressView().tint(.white) }; Text(store.computerWorking ? "正在启动…" : configured ? "启动云电脑" : "配置云电脑"); Spacer(); Image(systemName: "arrow.right") }.padding(16)
                            }.buttonStyle(.plain).foregroundStyle(.white).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12)).disabled(store.computerWorking || store.busy)
                            if store.computerWorking { Button("取消启动") { Task { await store.endComputer() } }.font(.subheadline) }
                        }.padding(18).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 18))
                    }
                }.padding(16)
            }
        }.background(Theme.canvas).foregroundStyle(Theme.ink)
        .task(id: active) {
            guard active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
                await store.refreshComputer()
            }
        }
        .onDisappear { Task { await store.endComputer() } }
    }
    private var viewport: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(active ? Theme.green : Theme.tertiary).frame(width: 6, height: 6)
                Text(store.computerWorking && !active ? store.deploymentStatus : store.computerStatus).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer()
            }.foregroundStyle(.white.opacity(0.85)).padding(14).background(Color(hex: 0x242320))
            GeometryReader { geometry in
                if let data = store.desktopFrame.flatMap({ Data(base64Encoded: $0.data) }) {
                    let width = geometry.size.width * zoom
                    ScrollView([.horizontal, .vertical]) {
                        ScreenshotImage(data: data).frame(width: width, height: width * 800 / 1280)
                            .contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { event in
                                let x = min(1279, max(0, Int(event.location.x / width * 1280)))
                                let y = min(799, max(0, Int(event.location.y / (width * 800 / 1280) * 800)))
                                Task { await store.computerAction(clickMode, x: x, y: y) }
                            })
                            .accessibilityLabel("云电脑桌面，点击画面操作")
                    }.background(Color(hex: 0x171716))
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "display").font(.system(size: 46, weight: .ultraLight)).foregroundStyle(Theme.secondary)
                        Text(store.computerWorking ? "正在准备你的桌面" : "桌面尚未启动").font(.subheadline).foregroundStyle(Theme.secondary)
                        if store.computerWorking { ProgressView() }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.muted)
                }
            }.frame(height: active ? 280 : 230)
            HStack {
                Text(active ? "1280 × 800 · 定时截图" : "私有沙箱 · Linux").font(.caption2).foregroundStyle(Theme.secondary)
                Spacer()
                if active {
                    Button { zoom = zoom == 1 ? 2.5 : 1 } label: { Label(zoom == 1 ? "放大" : "适应", systemImage: zoom == 1 ? "plus.magnifyingglass" : "arrow.down.right.and.arrow.up.left") }
                        .font(.caption).buttonStyle(.plain)
                }
            }.padding(12).background(Theme.chrome)
        }.clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 0.5))
    }
    private var controls: some View {
        VStack(spacing: 14) {
            HStack {
                Picker("鼠标方式", selection: $clickMode) {
                    Text("单击").tag("click"); Text("双击").tag("double_click"); Text("右键").tag("right_click")
                }.pickerStyle(.segmented)
                Button { Task { await store.refreshComputer() } } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 36) }.buttonStyle(.plain).accessibilityLabel("刷新桌面")
            }
            HStack(spacing: 10) {
                Image(systemName: "globe").foregroundStyle(Theme.secondary)
                TextField("打开网址", text: $address).textFieldStyle(.plain)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Button { Task { await store.computerAction("open_url", text: address) } } label: { Image(systemName: "arrow.right").frame(width: 36, height: 36) }.accessibilityLabel("打开网址")
            }.padding(.horizontal, 12).padding(.vertical, 5).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 10) {
                Image(systemName: "keyboard").foregroundStyle(Theme.secondary)
                TextField("输入到云电脑", text: $typing, axis: .vertical).lineLimit(1...3).textFieldStyle(.plain)
                Button { let text = typing; Task { await store.computerAction("type", text: text); if store.computerError == nil { typing = "" } } } label: { Image(systemName: "arrow.up").frame(width: 36, height: 36) }.disabled(typing.isEmpty).accessibilityLabel("发送键盘输入")
            }.padding(.horizontal, 12).padding(.vertical, 5).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 12))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    key("回车", "Return"); key("退格", "BackSpace"); key("Esc", "Escape"); key("Tab", "Tab"); key("地址栏", "ctrl+l")
                    Button { Task { await store.computerAction("scroll", direction: "up") } } label: { Image(systemName: "arrow.up").frame(width: 44, height: 40) }.background(Theme.chrome, in: RoundedRectangle(cornerRadius: 9)).accessibilityLabel("向上滚动")
                    Button { Task { await store.computerAction("scroll", direction: "down") } } label: { Image(systemName: "arrow.down").frame(width: 44, height: 40) }.background(Theme.chrome, in: RoundedRectangle(cornerRadius: 9)).accessibilityLabel("向下滚动")
                }.buttonStyle(.plain)
            }
            HStack {
                if store.computerWorking { ProgressView().controlSize(.small); Text("正在操作…").font(.caption).foregroundStyle(Theme.secondary) }
                Spacer()
                Button("结束") { Task { await store.endComputer() } }.foregroundStyle(Theme.warning).font(.subheadline)
            }.frame(minHeight: 32)
        }.tint(Theme.ink).disabled(store.computerWorking)
    }
    private func key(_ title: String, _ code: String) -> some View {
        Button(title) { Task { await store.computerAction("press", text: code) } }
            .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 40).background(Theme.chrome, in: RoundedRectangle(cornerRadius: 9))
    }
}
