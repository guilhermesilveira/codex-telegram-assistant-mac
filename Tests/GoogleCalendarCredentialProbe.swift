import Foundation
@testable import CodexTelegramAssistant

@main
enum GoogleCalendarCredentialProbe {
    static func main() async throws {
        let service = GoogleCalendarService(
            credentialURL: AppPaths().googleCalendarCredentialFile
        )
        let email = try await service.validateCredentials()
        guard email.contains("@"), email.hasSuffix(".iam.gserviceaccount.com") else {
            throw GoogleCalendarError.invalidCredentials
        }
        print("Google Calendar service account credential probe passed")
    }
}
