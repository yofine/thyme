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
      Watch(visible: phase == .active, manual: active && !store.sharedScreen,
            preparing: store.config.cloud == nil && !active && store.computerWorking, cloud: store.config.cloud)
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
    private var connecting: Bool {
      store.computerWorking || store.preparingCloud ||
        (store.config.cloud != nil && [.checking, .running].contains(store.cloudState))
    }
    private var showsDesktop: Bool {
      active || connecting || (store.config.cloud != nil && store.cloudState == .unavailable)
    }
    var body: some View {
      VStack(spacing: 10) {
        if !fullscreen {
          HStack {
            Text("云电脑").font(.title2.bold())
            Spacer()
            CircleControl(icon: "gearshape", label: "云电脑设置") { store.navigate(.desktopSettings) }
              .disabled((active && !store.sharedScreen) || store.computerWorking)
          }.padding(.leading, 23).padding(.trailing, 12).frame(height: 54)
        }
        if showsDesktop {
          HStack {
            Circle().fill(active ? Theme.accent : Theme.secondary).frame(width: 8, height: 8)
            Text(active ? store.computerStatus : connecting ? "连接中" : "未连接")
            Spacer()
            if active && !store.sharedScreen {
              Button("结束") { Task { await store.endComputer() } }.foregroundStyle(Theme.warning)
            }
          }.font(.subheadline).padding(.horizontal, 26).frame(minHeight: 36)
          let layout =
            wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 10))
          layout {
            viewport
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
              Group {
                if keyboard { keys } else { pad }
              }.disabled(!active).allowsHitTesting(active)
            }.frame(width: wide ? (fullscreen && !keyboard ? 240 : min(340, availableWidth * 0.38)) : nil)
          }
        } else {
          idle
        }
        if let error = store.computerError, active || !connecting {
          Text(error).font(.footnote).foregroundStyle(Theme.warning).padding(.horizontal)
        }
      }.frame(maxHeight: .infinity, alignment: .top).onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        availableWidth = $0
      }.padding(.bottom, 10).task(id: watch) {
        if watch.visible && !watch.preparing { await store.watchComputer() }
      }.onChange(of: active) { _, v in
        if !v && !showsDesktop {
          fullscreen = false
          keyboard = false
        }
      }
      .onChange(of: fullscreen) { _, v in store.immersive = v }
      .onDisappear { store.setDesktopVisible(false); store.immersive = false }
    }
    private var viewport: some View {
      ZStack {
        Theme.accent.opacity(0.07)
        if let frame = store.desktopFrame ?? store.desktopPreview {
          ScrollView([.horizontal, .vertical], showsIndicators: false) {
            GeometryReader { g in
              if let bytes = Data(base64Encoded: frame.data) {
                ScreenshotImage(data: bytes)
                  .overlay {
                    if store.sharedScreen {
                      CursorLayer(cursor: store.desktopCursor, size: g.size)
                    }
                  }.contentShape(Rectangle()).onTapGesture { point in
                  guard active, !store.computerWorking else { return }
                  pointer = CGPoint(x: point.x / g.size.width, y: point.y / g.size.height)
                  click("click", absolute: true)
                }
              }
            }.aspectRatio(CGFloat(frame.width) / CGFloat(max(frame.height, 1)), contentMode: .fit)
              .containerRelativeFrame(.horizontal) { w, _ in
                w * ((zoom ? 2 : 1) * (fullscreen && availableWidth < 720 ? 1.45 : 1))
              }
          }.allowsHitTesting(active).opacity(active ? 1 : 0.45)
        }
        if !active {
          VStack(spacing: 10) {
            if connecting {
              ProgressView().tint(Theme.accent).accessibilityLabel("正在连接桌面")
              if store.computerWorking {
                Button("取消启动") { Task { await store.endComputer() } }
              }
            } else {
              Button(action) { store.startComputer() }
            }
          }.font(.subheadline).padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
      }.aspectRatio(fullscreen && !keyboard && !wide ? 1.05 : 1.6, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .accessibilityIdentifier("desktopViewport")
        .padding(.horizontal, fullscreen ? 0 : 19)
    }
    private var status: String {
      guard store.config.cloud != nil, !store.computerWorking, store.computerStatus != "待断开"
      else { return store.computerStatus }
      if store.preparingCloud { return store.deploymentStatus }
      switch store.cloudState {
      case .checking: return "正在连接云电脑…"
      case .running: return "正在加载桌面…"
      case .paused: return "已休眠"
      case .unavailable: return "暂时无法获取状态"
      case .absent: return "未启动"
      }
    }
    private var action: String {
      if !store.config.hasDesktop { return "配置云电脑" }
      if store.config.cloud == nil && !store.config.hasModel { return "配置模型" }
      switch store.cloudState {
      case .paused: return "唤醒云电脑"
      case .unavailable: return "重新连接"
      default: return "启动云电脑"
      }
    }
    var idle: some View {
      VStack(spacing: 20) {
        Spacer()
        Image(systemName: "cloud").font(.system(size: 52, weight: .light)).foregroundStyle(
          Theme.accent)
        Text(status).font(.title3.bold())
        if store.computerStatus == "待断开" {
          Button("重试断开") { Task { await store.endComputer() } }
        } else {
          Button {
            store.startComputer()
          } label: {
            Text(action).primaryAction()
          }.frame(maxWidth: 205)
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
            move: { dx, dy in
              if store.sharedScreen { store.movePointer(dx, dy) }
              else {
                pointer.x = max(0, min(1, pointer.x + CGFloat(dx) / 1020))
                pointer.y = max(0, min(1, pointer.y + CGFloat(dy) / 645))
              }
            }, end: { store.flushMovement() }, tap: { click("click") },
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
    func click(_ mode: String, absolute: Bool = false) {
      if store.sharedScreen && !absolute {
        store.tapPointer(right: mode == "right_click")
        return
      }
      guard let frame = store.desktopFrame else { return }
      let x = Int(pointer.x * CGFloat(frame.width - 1))
      let y = Int(pointer.y * CGFloat(frame.height - 1))
      Task { await store.computerAction(mode, x: x, y: y) }
    }
  }
  private struct CursorLayer: View {
    @ObservedObject var cursor: DesktopCursor
    let size: CGSize
    var body: some View {
      if let p = cursor.point {
        // Anchor the tip, not the center, to the same pixel used by X11 for clicks.
        Path { path in
          path.move(to: .zero)
          for point in [CGPoint(x: 1, y: 16), CGPoint(x: 5, y: 12), CGPoint(x: 8, y: 19),
                        CGPoint(x: 11, y: 17.5), CGPoint(x: 8, y: 11), CGPoint(x: 14, y: 11)] {
            path.addLine(to: point)
          }
          path.closeSubpath()
        }.fill(.black).stroke(.white, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
          .frame(width: size.width, height: size.height, alignment: .topLeading)
          .offset(x: p.x * size.width / 1280, y: p.y * size.height / 800)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
  }
  struct Trackpad: UIViewRepresentable {
    let move: (Int, Int) -> Void
    let end: () -> Void
    let tap: () -> Void
    let scroll: (String) -> Void
    func makeCoordinator() -> Handler { Handler(self) }
    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.pad = self }
    func makeUIView(context: Context) -> UIView {
      let v = UIView()
      v.isMultipleTouchEnabled = true
      v.accessibilityIdentifier = "desktopPad"
      let handler = context.coordinator
      let pan = UIPanGestureRecognizer(target: handler, action: #selector(Handler.pan))
      v.addGestureRecognizer(pan)
      let one = UITapGestureRecognizer(target: handler, action: #selector(Handler.tap))
      v.addGestureRecognizer(one)
      return v
    }
    class Handler: NSObject {
      var pad: Trackpad
      init(_ pad: Trackpad) { self.pad = pad }
      @objc func tap(_ t: UITapGestureRecognizer) {
        pad.tap()
      }
      private var fingers = 0
      private var remainder = CGPoint.zero
      @objc func pan(_ t: UIPanGestureRecognizer) {
        let d = t.translation(in: t.view)
        t.setTranslation(.zero, in: t.view)
        let finished = t.state == .ended || t.state == .cancelled || t.state == .failed
        defer {
          if finished {
            pad.end()
            fingers = 0
            remainder = .zero
          }
        }
        guard t.state != .cancelled, t.state != .failed else { return }
        let count = finished ? fingers : t.numberOfTouches
        if count != fingers {
          let wasMoving = fingers != 0
          fingers = count
          remainder = .zero
          if wasMoving { return }
        }
        if count == 2 {
          remainder.y += d.y
          if abs(remainder.y) >= 30 {
            pad.scroll(remainder.y < 0 ? "down" : "up")
            remainder.y = 0
          }
        } else if count == 1 {
          remainder.x += d.x * 3
          remainder.y += d.y * 3
          let dx = remainder.x.rounded(), dy = remainder.y.rounded()
          remainder.x -= dx
          remainder.y -= dy
          pad.move(Int(dx), Int(dy))
        }
      }
    }
  }
#endif
