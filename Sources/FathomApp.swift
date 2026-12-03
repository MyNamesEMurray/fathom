import SwiftUI

@main
struct FathomApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        ContentUnavailableView("Fathom", systemImage: "cube.transparent", description: Text(AppInfo.versionLine(Bundle.main.infoDictionary ?? [:])))
    }
}

enum AppInfo {
    static func versionLine(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}
