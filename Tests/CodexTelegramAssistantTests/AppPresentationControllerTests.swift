import AppKit
import Testing
@testable import CodexTelegramAssistant

@MainActor
@Suite(.serialized)
struct AppPresentationControllerTests {
    @Test
    func closingMainWindowSwitchesToAccessoryPolicy() {
        let application = ApplicationActivationSpy()
        let notificationCenter = NotificationCenter()
        let controller = AppPresentationController(
            application: application,
            notificationCenter: notificationCenter
        )
        let window = NSWindow()

        controller.observeMainWindow(window)
        notificationCenter.post(name: NSWindow.willCloseNotification, object: window)

        #expect(application.activationPolicies == [.accessory])
        #expect(application.activationCount == 0)
    }

    @Test
    func openingMainWindowRestoresRegularPolicyBeforeActivation() {
        let application = ApplicationActivationSpy()
        let controller = AppPresentationController(application: application)
        var didOpenWindow = false

        controller.openMainWindow {
            didOpenWindow = true
            application.events.append(.windowOpened)
        }

        #expect(didOpenWindow)
        #expect(application.activationPolicies == [.regular])
        #expect(application.activationCount == 1)
        #expect(application.events == [.policyChanged(.regular), .windowOpened, .activated])
    }
}

@MainActor
private final class ApplicationActivationSpy: ApplicationActivationManaging {
    enum Event: Equatable {
        case policyChanged(NSApplication.ActivationPolicy)
        case windowOpened
        case activated
    }

    var activationPolicies: [NSApplication.ActivationPolicy] = []
    var activationCount = 0
    var events: [Event] = []

    func setActivationPolicy(_ activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        activationPolicies.append(activationPolicy)
        events.append(.policyChanged(activationPolicy))
        return true
    }

    func activate(ignoringOtherApps flag: Bool) {
        activationCount += 1
        events.append(.activated)
    }
}
