import Testing
@testable import Fathom

struct AppInfoTests {
    @Test func versionLine() {
        #expect(AppInfo.versionLine(["CFBundleShortVersionString": "0.1", "CFBundleVersion": "42"]) == "Version 0.1 (42)")
        #expect(AppInfo.versionLine([:]) == "Version ? (?)")
    }
}
