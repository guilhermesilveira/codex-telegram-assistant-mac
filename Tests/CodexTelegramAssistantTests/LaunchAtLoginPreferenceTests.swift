import Foundation
import Testing
@testable import CodexTelegramAssistant

@Suite(.serialized)
struct LaunchAtLoginPreferenceTests {
    @Test
    func defaultsToEnabledAndPersistsAnExplicitChoice() throws {
        let suiteName = "LaunchAtLoginPreferenceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(LaunchAtLoginPreference.isEnabled(in: defaults))

        LaunchAtLoginPreference.setEnabled(false, in: defaults)
        #expect(!LaunchAtLoginPreference.isEnabled(in: defaults))

        LaunchAtLoginPreference.setEnabled(true, in: defaults)
        #expect(LaunchAtLoginPreference.isEnabled(in: defaults))
    }
}
