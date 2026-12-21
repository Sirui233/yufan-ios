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
    }
}
