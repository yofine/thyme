import SwiftUI

@main struct StarlightApp: App {
  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var store = AppStore()
  var body: some Scene {
    WindowGroup {
      Group {
        #if DEBUG && targetEnvironment(simulator) && os(iOS)
          if ChatStorage.fixture != nil
            && ProcessInfo.processInfo.arguments.contains("-layoutProbe")
          {
            LayoutProbe()
          } else {
            RootView()
          }
        #else
          RootView()
        #endif
      }.onChange(of: scenePhase, initial: true) { _, phase in store.sceneChanged(phase) }.environmentObject(store)
        .environment(\.locale, Locale(identifier: "zh_CN")).preferredColorScheme(.light)
        #if os(macOS)
          .frame(minWidth: 390, idealWidth: 420, minHeight: 700, idealHeight: 850)
        #endif
    }
    #if os(macOS)
      .defaultSize(width: 420, height: 850)
    #endif
  }
}

#if DEBUG && targetEnvironment(simulator) && os(iOS)
  /// Exercise window resizing in an isolated UI test when the Duo runtime is unavailable.
  private struct LayoutProbe: View {
    @State private var size = CGSize(width: 466, height: 678)
    var body: some View {
      VStack(spacing: 16) {
        RootView().frame(width: size.width, height: size.height).clipped()
          .accessibilityElement(children: .contain).accessibilityIdentifier("viewport")
        HStack {
          Button("Outer") { size = CGSize(width: 466, height: 678) }
          Button("Wide") { size = CGSize(width: 890, height: 626) }
          Button("Upright") { size = CGSize(width: 626, height: 890) }
          Button("Split") { size = CGSize(width: 345, height: 625) }
        }.buttonStyle(.bordered)
      }
    }
  }
#endif
