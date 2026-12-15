#if os(iOS)
  import SwiftUI

  enum Season {
    static let names = ["春", "夏", "秋", "冬"]
    static let tones: [UInt32] = [0x405E43, 0x22584F, 0x884932, 0x485975]
    static func current(_ value: Int) -> Int {
      (0...3).contains(value)
        ? value : (Calendar.current.component(.month, from: Date()) % 12 + 9) % 12 / 3
    }
  }
  struct Light: View {
    @AppStorage("season") var season = 0
    var intensity: Double = 1
    var body: some View {
      let i = Season.current(season)
      Image("Light\(i)").resizable()
        .overlay(
          LinearGradient(
            colors: [
              Color(hex: [0xFBFBF5, 0xF9FBF7, 0xFDFAF4, 0xFAFAFD][i]).opacity(
                intensity == 1 ? 0 : 0.87), .white.opacity(1 - intensity),
            ], startPoint: .init(x: 0.5, y: 0.60), endPoint: .bottom)
        )
        .ignoresSafeArea().accessibilityHidden(true)
    }
  }
  struct Wordmark: View {
    let size: CGFloat
    var body: some View {
      (Text("thy").font(.custom("AvenirNext-Medium", fixedSize: size))
        + Text("me").font(.custom("AvenirNext-DemiBold", fixedSize: size)))
        .tracking(-size * 0.043).foregroundStyle(Color(hex: 0x34372C))
    }
  }
  struct Herb: View {
    var stage: Int
    var size: CGFloat
    var body: some View {
      Image("Herb\(stage)").resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
  }
  extension View {
    @ViewBuilder func lens(_ opacity: Double = 0.32, radius: CGFloat = 32) -> some View {
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      if #available(iOS 26, *) {
        self.background {
          shape.fill(
            LinearGradient(
              colors: [.white.opacity(min(0.95, opacity + 0.16)), .white.opacity(opacity)],
              startPoint: .top, endPoint: .bottom)
          )
          .background { Color.clear.glassEffect(.clear, in: shape).opacity(0.24) }
          .shadow(color: Color(hex: 0x223723).opacity(0.105), radius: 10, y: 4)
        }
        .overlay(shape.strokeBorder(.white.opacity(0.84), lineWidth: 1.1).allowsHitTesting(false))
      } else {
        self.background(.ultraThinMaterial, in: shape).background(
          .white.opacity(opacity), in: shape
        )
        .overlay(shape.stroke(.white.opacity(0.8))).shadow(
          color: .black.opacity(0.07), radius: 12, y: 4)
      }
    }
    func pageAction<Control: View>(@ViewBuilder control: () -> Control) -> some View {
      overlay(alignment: .top) {
        control().frame(maxWidth: 560, alignment: .trailing)
      }
    }
    func panel() -> some View {
      self.padding(.horizontal, 18).background(
        .white.opacity(0.74), in: RoundedRectangle(cornerRadius: 22))
    }
    func primaryAction() -> some View {
      font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).frame(minHeight: 54)
        .background(Theme.accent, in: Capsule())
    }
  }
  struct SheetClose: View {
    var label: String
    let action: () -> Void
    var body: some View {
      Button(action: action) {
        Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(
          Theme.ink
        ).frame(width: 28, height: 28).background(Theme.ink.opacity(0.09), in: Circle()).frame(
          width: 44, height: 44)
      }.accessibilityLabel(label)
    }
  }
  struct Page<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) var dismiss
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
      self.title = title
      self.content = content
    }
    var body: some View {
      VStack(spacing: 0) {
        HStack {
          CircleControl(icon: "chevron.left", label: "返回") { dismiss() }
          Spacer()
        }
        .padding(.horizontal, 12).frame(minHeight: 54)
        .overlay {
          Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 78)
        }
        VStack(spacing: 0) { content() }.frame(
          maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }.frame(maxWidth: 560).frame(maxWidth: .infinity).background(Light(intensity: 0.78)).toolbar(
        .hidden, for: .navigationBar)
    }
  }
  struct ThymeTabs: View {
    static let barHeight: CGFloat = 51 + 2 * 5 + 14 + 9
    @EnvironmentObject var store: AppStore
    @AppStorage("season") var season = 0
    var body: some View {
      HStack(spacing: 6) {
        ForEach(0..<3, id: \.self) { i in
          let selected = store.tab == i
          let base = ["bubble.left", "Pot", "cloud"][i]
          Button {
            store.tab = i
            store.navigationPath = []
          } label: {
            Group {
              if i == 1 {
                Image(selected ? "PotFill" : "Pot").resizable().renderingMode(.template).frame(
                  width: 26, height: 26)
              } else {
                Image(systemName: base + (selected ? ".fill" : "")).font(.system(size: 21))
              }
            }.foregroundStyle(
              selected
                ? Color(hex: i == 1 ? 0x415C43 : Season.tones[Season.current(season)]) : Theme.ink
            )
            .frame(width: 68, height: 51).contentShape(Capsule())
            .background(.white.opacity(selected ? 0.68 : 0), in: Capsule()).overlay(
              Capsule().strokeBorder(.white.opacity(selected ? 0.76 : 0), lineWidth: 0.65))
          }.accessibilityLabel(["对话", "记忆", "云电脑"][i]).accessibilityIdentifier("tab\(i)")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }.padding(.horizontal, 6).padding(.vertical, 5).lens(0.23).padding(.top, 14).padding(
        .bottom, 9)
    }
  }
  struct RootView: View {
    @EnvironmentObject var store: AppStore
    var serviceAccess: (any ServiceAccess)? = nil
    @State private var stream = ReplyStream()
    @State private var menuVisible = false
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.scenePhase) var phase
    @State private var fullHeight: CGFloat = 0
    @StateObject private var garden = Garden()
    @AppStorage("season") var season = 0
    var body: some View {
      NavigationStack(path: $store.navigationPath) {
        GeometryReader { visible in
          let covered = max(0, fullHeight - visible.size.height)
          let tabs = store.immersive ? 0 : max(0, ThymeTabs.barHeight - covered)
          VStack(spacing: 0) {
            Group {
              switch store.tab {
              case 1: GardenView()
              case 2: CloudDesk()
              default:
                Messages(menuVisible: $menuVisible, stream: stream)
                  .id(store.activeID).frame(maxWidth: 680)
              }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if tabs > 0 {
              ThymeTabs().frame(maxWidth: .infinity).frame(height: tabs, alignment: .top)
                .opacity(tabs / ThymeTabs.barHeight).overlay {
                  if menuVisible {
                    Color(hex: 0x1D251B).opacity(0.24).ignoresSafeArea(edges: .bottom)
                      .onTapGesture { menuVisible = false }
                  }
                }
            }
          }
        }.background {
          GeometryReader { window in
            Color.clear.onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: {
              fullHeight = $0
            }
          }.ignoresSafeArea(.keyboard)
        }.background(
          Light(
            intensity: store.tab == 1
              || (store.tab == 0 && store.messages.isEmpty && store.pendingPrompt == nil)
              ? 1 : 0.66
          )
          .overlay {
            if store.tab == 1 {
              LinearGradient(
                colors: [.clear, .white.opacity(0.28)], startPoint: .init(x: 0.5, y: 0.54),
                endPoint: .init(x: 0.5, y: 0.74)
              ).ignoresSafeArea()
            } else if store.tab == 0 && (!store.messages.isEmpty || store.pendingPrompt != nil)
            {
              LinearGradient(
                colors: [
                  Color(hex: 0xC1CFC2).opacity(0.19), Color(hex: 0xF2ECCF).opacity(0.05),
                ], startPoint: .top, endPoint: .bottom
              ).ignoresSafeArea()
            }
          })
          .allowsHitTesting(!store.showingHistory)
          .accessibilityHidden(store.showingHistory)
          .overlay {
            // Only the history page slides. The transcript keeps its viewport
            // and doesn't inherit the transition when a new chat is selected.
            ZStack {
              if store.showingHistory {
                ChatHistory().frame(maxWidth: 560).frame(maxWidth: .infinity)
                  .background(Light(intensity: 0.78))
                  .transition(.move(edge: .leading))
              }
            }.animation(reduced ? nil : .easeInOut(duration: 0.24), value: store.showingHistory)
          }
          .toolbar(.hidden, for: .navigationBar)
          .navigationDestination(for: AppRoute.self) { route in
            Group {
              switch route {
              case .settings: Preferences()
              case .diagnostics: DiagnosticLogView()
              case .desktopSettings, .modelSettings: ConnectionForm()
              case .connectors: Services(access: serviceAccess)
              case .look: Appearance()
              case .icons: Icons()
              case .growth: Growth()
              case .memory(let id): MemoryPage(id: id)
              case .computer: CloudDesk()
              default: EmptyView()
              }
            }.toolbar(.hidden, for: .navigationBar)
          }
      }.foregroundStyle(Theme.ink).tint(Theme.accent).buttonStyle(.plain)
        .sheet(isPresented: $store.importAttachment) {
          AttachmentDrawer().presentationDragIndicator(
            .visible)
        }
        .onChange(of: phase) { _, p in if p == .active { garden.syncIcon() } }
        .onChange(of: garden.stage) { _, _ in garden.syncIcon() }
        .onAppear { store.memory = garden }
        .task { garden.syncIcon() }
        .alert(
          "提示",
          isPresented: Binding(
            get: { garden.problem != nil }, set: { if !$0 { garden.problem = nil } })
        ) {
          Button("好") {}
        } message: {
          Text(garden.problem ?? "")
        }
        .environmentObject(garden)
    }
  }
#endif
