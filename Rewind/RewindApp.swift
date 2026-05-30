import SwiftUI
import AppKit

@main
struct RewindApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Rewind") {
            ContentView()
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1020, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Capture") {
                Button(PrivacyManager.shared.isPaused ? "Resume Capture" : "Pause Capture") {
                    PrivacyManager.shared.toggle()
                    Task { await CaptureEngine.shared.checkPermission() }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }

            CommandGroup(after: .windowSize) {
                Button("Search") {}
                    .keyboardShortcut("f", modifiers: .command)
            }
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var observation: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMenuBarIcon()
        observeCaptureState()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        CaptureEngine.shared.stopCapture()
    }

    // MARK: - Menu Bar

    private func setupMenuBarIcon() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateMenuBarIcon()
        rebuildMenu()
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem?.button else { return }
        let paused = PrivacyManager.shared.isPaused
        let name = paused ? "eye.slash.circle.fill" : "eye.circle.fill"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: "Rewind")
        button.image?.isTemplate = true
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let paused = PrivacyManager.shared.isPaused

        let openItem = NSMenuItem(title: "Open Rewind", action: #selector(openMainWindow), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let pauseTitle = paused ? "Resume Capture" : "Pause Capture"
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        pauseItem.image = NSImage(systemSymbolName: paused ? "play.circle" : "pause.circle",
                                  accessibilityDescription: nil)
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Quit Rewind", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem?.menu = menu
    }

    private func observeCaptureState() {
        observation = Task { @MainActor in
            var lastPaused = PrivacyManager.shared.isPaused
            while true {
                let paused = PrivacyManager.shared.isPaused
                if paused != lastPaused {
                    lastPaused = paused
                    updateMenuBarIcon()
                    rebuildMenu()
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: - Actions

    @objc private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.isVisible || $0.isMiniaturized }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            for window in NSApp.windows { window.makeKeyAndOrderFront(nil) }
        }
    }

    @objc private func togglePause() {
        PrivacyManager.shared.toggle()
        updateMenuBarIcon()
        rebuildMenu()
    }

    @objc private func openSettings() {
        openMainWindow()
        // Post notification that ContentView can observe to open settings sheet
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }
}

extension Notification.Name {
    static let openSettings = Notification.Name("com.rewind.openSettings")
}
