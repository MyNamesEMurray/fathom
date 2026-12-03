import SwiftUI

@main
struct FathomApp: App {
    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
    }
}

enum AppInfo {
    static func versionLine(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}
