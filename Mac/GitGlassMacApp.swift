import SwiftUI

@main
struct GitGlassMacApp: App {
    var body: some Scene {
        WindowGroup("GitGlass") {
            ContentView()
                .frame(minWidth: 860, minHeight: 560)
        }
        .defaultSize(width: 1150, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Recargar") {
                    NotificationCenter.default.post(name: .gitGlassReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}

extension Notification.Name {
    static let gitGlassReload = Notification.Name("gitGlassReload")
}
