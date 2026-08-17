import AppKit
import SwiftUI

@MainActor
protocol ApplicationActivationManaging: AnyObject {
    @discardableResult
    func setActivationPolicy(_ activationPolicy: NSApplication.ActivationPolicy) -> Bool

    func activate(ignoringOtherApps flag: Bool)
}

extension NSApplication: ApplicationActivationManaging {}

@MainActor
final class AppPresentationController: ObservableObject {
    private let application: ApplicationActivationManaging
    private let notificationCenter: NotificationCenter
    private weak var mainWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?

    convenience init() {
        self.init(application: NSApplication.shared)
    }

    init(
        application: ApplicationActivationManaging,
        notificationCenter: NotificationCenter = .default
    ) {
        self.application = application
        self.notificationCenter = notificationCenter
    }

    func observeMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }

        if let closeObserver {
            notificationCenter.removeObserver(closeObserver)
        }

        mainWindow = window
        closeObserver = notificationCenter.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.mainWindowWillClose()
            }
        }
    }

    func closeMainWindow() {
        mainWindow?.performClose(nil)
    }

    func openMainWindow(_ openWindow: () -> Void) {
        application.setActivationPolicy(.regular)
        openWindow()
        application.activate(ignoringOtherApps: true)
    }

    private func mainWindowWillClose() {
        application.setActivationPolicy(.accessory)
    }
}

struct MainWindowObserver: NSViewRepresentable {
    let onWindowAvailable: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowObservingView {
        WindowObservingView(onWindowAvailable: onWindowAvailable)
    }

    func updateNSView(_ nsView: WindowObservingView, context: Context) {
        nsView.onWindowAvailable = onWindowAvailable
        nsView.notifyIfWindowIsAvailable()
    }
}

final class WindowObservingView: NSView {
    var onWindowAvailable: @MainActor (NSWindow) -> Void

    init(onWindowAvailable: @escaping @MainActor (NSWindow) -> Void) {
        self.onWindowAvailable = onWindowAvailable
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        notifyIfWindowIsAvailable()
    }

    func notifyIfWindowIsAvailable() {
        guard let window else { return }
        onWindowAvailable(window)
    }
}
