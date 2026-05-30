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
        .defaultSize(width: 1000, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Capture") {
                Button("Pause / Resume") {
                    PrivacyManager.shared.isPaused.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }
        }
    }
}

// MARK: - App Delegate (menu bar icon)

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var captureEngine: CaptureEngine { CaptureEngine.shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        NSApp.setActivationPolicy(.regular)
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem?.button else { return }
        button.image = NSImage(systemSymbolName: "eye.circle.fill", accessibilityDescription: "Rewind")
        button.image?.isTemplate = true

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Rewind", action: #selector(openMainWindow), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Pause Capture", action: #selector(togglePause), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Rewind", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    @objc private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }

    @objc private func togglePause() {
        PrivacyManager.shared.isPaused.toggle()
        if let item = statusItem?.menu?.item(at: 2) {
            item.title = PrivacyManager.shared.isPaused ? "Resume Capture" : "Pause Capture"
        }
    }
}
