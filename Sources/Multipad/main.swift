import Foundation
import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var menu = NSMenu()
    private var titleView = MenuTitleView()
    private var headerView = MenuHeaderView()
    private var tilesView = MenuTilesView()

    private var liveTimer: Timer?
    private var axPollTimer: Timer?
    private var monitorStarted = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Warm up only core lightweight singletons (overlays stay lazy until shown)
        _ = Settings.shared
        _ = VolumeController.shared
        _ = BrightnessController.shared
        _ = DDC.shared
        _ = KeyboardBacklight.shared
        _ = AppSwitcher.shared

        syncActivationPolicy()
        setupStatusBar()
        observeNotifications()
        startTrackingOrRequestAccessibility()

        // Open Control Panel on launch so it's immediately discoverable
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            SettingsWindow.shared.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.shared.show()
        return true
    }

    private func syncActivationPolicy() {
        let policy: NSApplication.ActivationPolicy = Settings.shared.showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MultitouchMonitor.shared.stop()
        AppSwitcher.shared.cancelSwitcher()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        DDC.shared.refreshDisplays()
    }

    // MARK: - Status Bar & Menu

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon()
        menu.delegate = self
        rebuildMenu()
        statusItem.menu = menu
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        button.image = Brand.statusBarIcon(paused: !Settings.shared.enabled)
        button.toolTip = L10n.appName
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        // Title + Master toggle
        let titleItem = NSMenuItem()
        titleView.refresh()
        titleItem.view = titleView
        menu.addItem(titleItem)

        // Accessibility warning banner if missing
        if !AXIsProcessTrusted() {
            menu.addItem(.separator())
            let axItem = NSMenuItem(
                title: L10n.menuNoAccessibility,
                action: #selector(openAccessibilitySettings),
                keyEquivalent: ""
            )
            axItem.target = self
            axItem.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(axItem)
        }

        menu.addItem(.separator())

        // Live Volume + Brightness level bars
        let headerItem = NSMenuItem()
        headerView.refresh()
        headerItem.view = headerView
        menu.addItem(headerItem)

        menu.addItem(.separator())

        // 4 Quick Edge Toggle Tiles
        let tilesItem = NSMenuItem()
        tilesView.refresh()
        tilesItem.view = tilesView
        menu.addItem(tilesItem)

        menu.addItem(.separator())

        // Show/Hide Edge Zones Overlay
        let zonesTitle = Settings.shared.showEdgeZonesOverlay ? L10n.menuHideZones : L10n.menuShowZones
        let zonesItem = NSMenuItem(title: zonesTitle, action: #selector(toggleEdgeZones), keyEquivalent: "")
        zonesItem.target = self
        zonesItem.image = NSImage(systemSymbolName: "rectangle.dashed", accessibilityDescription: nil)
        menu.addItem(zonesItem)

        // Settings
        let settingsItem = NSMenuItem(title: L10n.menuSettings, action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        // Quit
        let quitItem = NSMenuItem(title: L10n.menuQuit, action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
        liveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.headerView.refresh()
            self?.titleView.refresh()
            self?.tilesView.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        liveTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        liveTimer?.invalidate()
        liveTimer = nil
    }

    // MARK: - Actions

    @objc private func toggleEdgeZones() {
        Settings.shared.showEdgeZonesOverlay.toggle()
    }

    @objc private func openSettings() {
        SettingsWindow.shared.show()
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Observers & Accessibility

    private func observeNotifications() {
        NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncActivationPolicy()
            self?.updateStatusIcon()
            self?.titleView.refresh()
            self?.tilesView.refresh()
            if Settings.shared.showEdgeZonesOverlay {
                EdgeOverlay.shared.syncVisibilityAndRedraw()
            }
        }
    }

    private func startTrackingOrRequestAccessibility() {
        // Start multitouch edge listener right away (MultitouchSupport works immediately on local trackpads)
        startMultitouchIfNeeded()

        if !AXIsProcessTrusted() {
            NSLog("[Multipad] waiting for Accessibility permission…")
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)

            axPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
                if AXIsProcessTrusted() {
                    timer.invalidate()
                    self?.axPollTimer = nil
                    NSLog("[Multipad] Accessibility permission granted")
                    self?.rebuildMenu()
                    MultitouchMonitor.shared.restartDevices(delay: 0.2)
                }
            }
        }
    }

    private func startMultitouchIfNeeded() {
        guard !monitorStarted else { return }
        monitorStarted = true
        MultitouchMonitor.shared.onFrame = { touches, timestamp in
            GestureEngine.shared.processFrame(touches: touches, timestamp: timestamp)
        }
        MultitouchMonitor.shared.start()
    }
}

// MARK: - Application Entry Point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
