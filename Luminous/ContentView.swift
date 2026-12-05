import SwiftUI

enum AppTab: Hashable {
    case profile
    case repositories
    case activity
    case settings
}

struct ContentView: View {
    @State private var model = AppModel()
    @State private var favorites = FavoritesStore()
    @State private var selection: AppTab = .profile

    var body: some View {
        // El fondo vive aquí, a nivel de ventana: así el contenedor de navegación no lo
        // reescala cuando el título grande colapsa (era lo que hacía "moverse" la foto).
        ZStack {
            AppBackground()

            TabView(selection: $selection) {
                ProfileView()
                    .tabItem { Label("Perfil", systemImage: "person.crop.circle") }
                    .tag(AppTab.profile)

                RepositoriesView()
                    .tabItem { Label("Repos", systemImage: "book.closed") }
                    .tag(AppTab.repositories)

                ActivityView()
                    .tabItem { Label("Actividad", systemImage: "waveform.path.ecg") }
                    .tag(AppTab.activity)

                SettingsView()
                    .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
                    .tag(AppTab.settings)
            }
            .environment(model)
            .environment(favorites)
            .task { await model.load() }
        }
    }
}

#Preview {
    ContentView()
}
