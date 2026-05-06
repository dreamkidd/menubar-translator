import SwiftUI

@main
struct NibApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        MenuBarExtra("Nib", systemImage: "globe") {
            MenuBarContentView(appModel: appModel)
                .frame(width: 360)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(appModel: appModel)
                .frame(width: 420, height: 320)
        }
    }
}
