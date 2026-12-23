import SwiftUI

@main
struct YuFanApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}

enum AppTab: Hashable {
    case today, weight, settings
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("themeMode") private var themeMode: String = "system"
    @State private var selectedTab: AppTab = .today

    private var preferredScheme: ColorScheme? {
        switch themeMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                NavigationStack {
                    HomeView(selectedTab: $selectedTab)
                        .toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("今日", systemImage: "house.fill") }
                .tag(AppTab.today)

                NavigationStack {
                    WeightView()
                        .toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("体重", systemImage: "scalemass.fill") }
                .tag(AppTab.weight)

                NavigationStack {
                    SettingsView()
                        .toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
            }
            .tint(Theme.pinkDark)
            .toolbarBackground(Theme.surface, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)

            if !model.isOnboarded {
                OnboardingView(editing: false)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(preferredScheme)
        .onOpenURL { url in
            if url.scheme?.lowercased() == "yufan" { selectedTab = .today }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { model.syncWidgetNow() }
            if phase == .active {
                model.refreshAppleWatchIfEnabled()
                model.processPendingAi()
            }
        }
        .onAppear { model.refreshAppleWatchIfEnabled() }
        .alert("网络已恢复，AI 已处理待补记录", isPresented: Binding(
            get: { model.autoFillNotice != nil },
            set: { if !$0 { model.autoFillNotice = nil } }
        )) {
            Button("知道了") { model.autoFillNotice = nil }
        } message: {
            Text(model.autoFillNotice ?? "")
        }
    }
}
