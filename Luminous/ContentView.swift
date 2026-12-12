import SwiftUI

enum AppTab: Hashable, CaseIterable, Identifiable {
    case profile
    case repositories
    case activity
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .profile: "Perfil"
        case .repositories: "Repos"
        case .activity: "Actividad"
        case .settings: "Ajustes"
        }
    }

    var systemImage: String {
        switch self {
        case .profile: "person.crop.circle"
        case .repositories: "book.closed"
        case .activity: "waveform.path.ecg"
        case .settings: "gearshape.fill"
        }
    }
}

struct ContentView: View {
    @State private var model = AppModel()
    @State private var favorites = FavoritesStore()
    @State private var selection: AppTab = .profile

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            List(AppTab.allCases, selection: $selection) { tab in
                Label(tab.title, systemImage: tab.systemImage)
                    .tag(tab)
            }
            .navigationTitle("GitGlass")
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            detail
        }
        .frame(minWidth: 860, minHeight: 560)
        .containerBackground(for: .window) { AppBackground() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .environment(model)
        .environment(favorites)
        .task { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .gitGlassReload)) { _ in
            Task { await model.reload() }
        }
        #else
        TabView(selection: $selection) {
            ProfileView()
                .tabItem { Label(AppTab.profile.title, systemImage: AppTab.profile.systemImage) }
                .tag(AppTab.profile)

            RepositoriesView()
                .tabItem { Label(AppTab.repositories.title, systemImage: AppTab.repositories.systemImage) }
                .tag(AppTab.repositories)

            ActivityView()
                .tabItem { Label(AppTab.activity.title, systemImage: AppTab.activity.systemImage) }
                .tag(AppTab.activity)

            SettingsView()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.systemImage) }
                .tag(AppTab.settings)
        }
        .environment(model)
        .environment(favorites)
        .task { await model.load() }
        #endif
    }

    #if os(macOS)
    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .profile:
            ProfileView()
        case .repositories:
            RepositoriesView()
        case .activity:
            ActivityView()
        case .settings:
            SettingsView()
        }
    }
    #endif
}

#if DEBUG
#Preview {
    ContentView()
}
#endif
