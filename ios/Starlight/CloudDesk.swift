#if os(iOS)
  import SwiftUI
  struct CloudDesk: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.scenePhase) private var phase
    private struct Watch: Equatable {
      let visible, manual, preparing: Bool
      let cloud: CloudSandboxConfig?
    }
    private var watch: Watch {
      Watch(visible: phase == .active, manual: active,
            preparing: !active && (store.computerWorking || store.preparingCloud), cloud: store.config.cloud)
    }
    @State var keyboard = false
    @State var fullscreen = false
    @State var zoom = false
    @State var pointer = CGPoint(x: 0.5, y: 0.5)
    @State var typing = ""
    @State var address = ""
    @FocusState var focus: Bool
    @State private var availableWidth: CGFloat = 0
    var wide: Bool { availableWidth >= 720 }
    var active: Bool { store.desktopFrame != nil }
    var body: some View {
      VStack(spacing: 10) {
        if !fullscreen {
          HStack {
            Text("云电脑").font(.title2.bold())
            Spacer()
            CircleControl(icon: "gearshape", label: "云电脑设置") { store.navigate(.desktopSettings) }
              .disabled(active || store.computerWorking)
          }.padding(.leading, 23).padding(.trailing, 12).frame(height: 54)
        }
        if let frame = store.desktopFrame {
          HStack {
            Circle().fill(Theme.accent).frame(width: 8, height: 8)
            Text(store.computerStatus)
            Spacer()
            Button("结束") { Task { await store.endComputer() } }.foregroundStyle(Theme.warning)
          }.font(.subheadline).padding(.horizontal, 26).frame(minHeight: 36)
          let layout =
            wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 10))
          layout {
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
              GeometryReader { g in
                if let bytes = Data(base64Encoded: frame.data) {
                  ScreenshotImage(data: bytes).overlay(alignment: .topLeading) {
                    Image(systemName: "cursorarrow").foregroundStyle(.black).shadow(
                      color: .white, radius: 1
                    )
                    .offset(x: pointer.x * g.size.width, y: pointer.y * g.size.height)
                    .allowsHitTesting(false)
                  }.contentShape(Rectangle()).onTapGesture { point in
                    pointer = CGPoint(x: point.x / g.size.width, y: point.y / g.size.height)
                    click("click")
                  }
                }
              }.aspectRatio(CGFloat(frame.width) / CGFloat(max(frame.height, 1)), contentMode: .fit)
                .containerRelativeFrame(.horizontal) { w, _ in
                  w * ((zoom ? 2 : 1) * (fullscreen && availableWidth < 720 ? 1.45 : 1))
                }
            }.aspectRatio(
              fullscreen && !keyboard && availableWidth < 720 ? 1.05 : 1.6, contentMode: .fit
            ).clipShape(
              RoundedRectangle(cornerRadius: 17)
            ).accessibilityIdentifier("desktopViewport")
              .padding(.horizontal, fullscreen ? 0 : 19)
            VStack(spacing: 10) {
              HStack {
                tool("cursorarrow", "触控板") {
                  keyboard = false
                  focus = false
                }
                tool("keyboard", "键盘") {
                  keyboard.toggle()
                  focus = keyboard
                }
                tool(zoom ? "minus.magnifyingglass" : "plus.magnifyingglass", "缩放") {
                  zoom.toggle()
                }
                tool(
                  fullscreen
                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                  "全屏"
                ) { fullscreen.toggle() }
              }
              if keyboard { keys } else { pad }
            }.frame(width: wide ? (fullscreen && !keyboard ? 240 : min(340, availableWidth * 0.38)) : nil)
          }
        } else {
          idle
        }
        if let error = store.computerError {
          Text(error).font(.footnote).foregroundStyle(Theme.warning).padding(.horizontal)
        }
      }.frame(maxHeight: .infinity, alignment: .top).onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        availableWidth = $0
      }.padding(.bottom, 10).task(id: watch) {
        if watch.visible && !watch.preparing { await store.watchComputer() }
      }.onChange(of: active) { _, v in
        if !v {
          fullscreen = false
          keyboard = false
        }
      }
      .onChange(of: fullscreen) { _, v in store.immersive = v }
      .onDisappear { store.immersive = false }
    }
    private var status: String {
      guard store.config.cloud != nil, !store.computerWorking, store.computerStatus != "待断开"
      else { return store.computerStatus }
      if store.preparingCloud { return store.deploymentStatus }
      switch store.cloudState {
      case .checking: return "正在连接云电脑…"
      case .running: return "运行中"
      case .paused: return "已休眠"
      case .unavailable: return "暂时无法获取状态"
      case .absent: return "未启动"
      }
    }
    private var action: String {
      if !store.config.hasDesktop { return "配置云电脑" }
      if !store.config.hasModel { return "配置模型" }
      switch store.cloudState {
      case .running: return "接管云电脑"
      case .paused: return "唤醒云电脑"
      case .unavailable: return "重新连接"
      default: return "启动云电脑"
      }
    }
    var idle: some View {
      VStack(spacing: 20) {
        Spacer()
        if store.cloudState == .running, let image = store.desktopPreview ?? store.screenshot {
          ScreenshotImage(data: image).aspectRatio(1.6, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 17)).padding(.horizontal, 19)
            .accessibilityLabel("云电脑预览")
        } else {
          Image(systemName: "cloud").font(.system(size: 52, weight: .light)).foregroundStyle(
            Theme.accent)
        }
        Text(status).font(.title3.bold())
        if store.computerWorking {
          ProgressView()
          Button("取消启动") { Task { await store.endComputer() } }
        } else if store.preparingCloud || (store.config.cloud != nil && store.cloudState == .checking) {
          ProgressView()
        } else if store.computerStatus == "待断开" {
          Button("重试断开") { Task { await store.endComputer() } }
        } else {
          Button {
            store.startComputer()
          } label: {
            Text(action).primaryAction()
          }.frame(maxWidth: 205).disabled(store.activeWork)
        }
        Spacer()
        Spacer()
      }
    }
    func tool(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
      CircleControl(icon: icon, label: title, action: action).background(
        Theme.accent.opacity(
          (title == "触控板" && !keyboard) || (title == "键盘" && keyboard) ? 0.1 : 0), in: Circle()
      ).frame(maxWidth: .infinity)
    }
    var pad: some View {
      VStack(spacing: 0) {
        ZStack {
          VStack(spacing: 10) {
            Image(systemName: "hand.draw").font(.title2)
            Text("单指移动光标，双指滚动").font(.footnote)
          }.foregroundStyle(Theme.accent)
          Trackpad(
            point: $pointer, tap: { click($0) },
            scroll: { dir in Task { await store.computerAction("scroll", direction: dir) } })
        }.frame(minHeight: 60)
        Divider()
        HStack {
          Button("左键") { click("click") }.frame(maxWidth: .infinity)
          Divider().frame(height: 24)
          Button("右键") { click("right_click") }.frame(maxWidth: .infinity)
        }.frame(height: 47).font(.subheadline)
      }.frame(maxHeight: 238).lens(0.36, radius: 23).padding(.horizontal, 19).disabled(
        store.computerWorking)
    }
    var keys: some View {
      ScrollView {
        VStack {
          HStack {
            TextField(
              "输入到云电脑", text: $typing, prompt: Text("输入到云电脑").foregroundColor(Theme.secondary)
            ).focused($focus)
            Button("发送") {
              Task {
                await store.computerAction("type", text: typing)
                if store.computerError == nil { typing = "" }
              }
            }
          }.padding().panel()
          HStack {
            TextField("打开网址", text: $address, prompt: Text("打开网址").foregroundColor(Theme.secondary))
              .textInputAutocapitalization(.never).keyboardType(.URL)
            Button("打开") { Task { await store.computerAction("open_url", text: address) } }
          }.padding().panel()
          HStack {
            ForEach(["Return", "BackSpace", "Escape", "Tab", "ctrl+l"], id: \.self) { key in
              Button(key) { Task { await store.computerAction("press", text: key) } }.font(.caption)
                .frame(minHeight: 40)
            }
          }
        }.padding(.horizontal, 14)
      }.disabled(store.computerWorking)
    }
    func click(_ mode: String) {
      guard let frame = store.desktopFrame else { return }
      let x = Int(pointer.x * CGFloat(frame.width - 1))
      let y = Int(pointer.y * CGFloat(frame.height - 1))
      Task { await store.computerAction(mode, x: x, y: y) }
    }
  }
  struct Trackpad: UIViewRepresentable {
    @Binding var point: CGPoint
    let tap: (String) -> Void
    let scroll: (String) -> Void
    func makeCoordinator() -> Handler { Handler(self) }
    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.pad = self }
    func makeUIView(context: Context) -> UIView {
      let v = UIView()
      v.isMultipleTouchEnabled = true
      let handler = context.coordinator
      let pan = UIPanGestureRecognizer(target: handler, action: #selector(Handler.pan))
      v.addGestureRecognizer(pan)
      let one = UITapGestureRecognizer(target: handler, action: #selector(Handler.tap))
      let two = UITapGestureRecognizer(target: handler, action: #selector(Handler.tap))
      two.numberOfTapsRequired = 2
      one.require(toFail: two)
      v.addGestureRecognizer(one)
      v.addGestureRecognizer(two)
      return v
    }
    class Handler: NSObject {
      var pad: Trackpad
      init(_ pad: Trackpad) { self.pad = pad }
      @objc func tap(_ t: UITapGestureRecognizer) {
        pad.tap(t.numberOfTapsRequired == 1 ? "click" : "double_click")
      }
      @objc func pan(_ t: UIPanGestureRecognizer) {
        let d = t.translation(in: t.view)
        if t.numberOfTouches == 2 {
          if abs(d.y) < 30 { return }
          pad.scroll(d.y < 0 ? "down" : "up")
        } else if t.numberOfTouches == 1 {
          let p = pad.point
          pad.point = CGPoint(
            x: max(0, min(1, p.x + d.x / 340)), y: max(0, min(1, p.y + d.y / 215)))
        }
        t.setTranslation(.zero, in: t.view)
      }
    }
  }
#endif
