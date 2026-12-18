import Foundation
import SwiftUI
import Combine
import AppKit
import ApplicationServices

// MARK: - Settings UI State (ObservableObject avoids SwiftUI macro plugin-server dependency)

private final class SettingsUIState: ObservableObject {
    @Published var selectedPane: SettingsPane = .general
    @Published var launchAtLogin: Bool = LoginItem.isEnabled
    @Published var axTrusted: Bool = AXIsProcessTrusted()
    @Published var ddcCount: Int = DDC.shared.supportedDisplayCount
    @Published var showResetConfirm: Bool = false

    func refreshSystemStatus() {
        launchAtLogin = LoginItem.isEnabled
        axTrusted = AXIsProcessTrusted()
        ddcCount = DDC.shared.supportedDisplayCount
    }
}

// MARK: - Settings Window Controller

final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()

    private var window: NSWindow?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.window?.title = L10n.settingsWindowTitle
        }
    }

    func show() {
        if let existing = window {
            existing.title = L10n.settingsWindowTitle
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = SettingsView(settings: Settings.shared, uiState: SettingsUIState())
        let hosting = NSHostingController(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.settingsWindowTitle
        win.titlebarAppearsTransparent = false
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = hosting
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    func windowWillClose(_ notification: Notification) {
        // Release SwiftUI hosting view & backing stores when closed to minimize idle RAM and stop timers
        window?.contentViewController = nil
        window?.delegate = nil
        window = nil
    }
}

// MARK: - Settings Navigation

private enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case gestures
    case zones
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general:  return L10n.tabGeneral
        case .gestures: return L10n.tabGestures
        case .zones:    return L10n.tabEdgeZones
        case .about:    return L10n.tabAbout
        }
    }

    var icon: String {
        switch self {
        case .general:  return "gearshape.fill"
        case .gestures: return "hand.draw.fill"
        case .zones:    return "rectangle.dashed"
        case .about:    return "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general:  return .blue
        case .gestures: return .purple
        case .zones:    return .orange
        case .about:    return .gray
        }
    }
}

// MARK: - Root SettingsView

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject fileprivate var uiState: SettingsUIState

    var body: some View {
        HStack(spacing: 0) {
            // Sidebar
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.16))
                            .frame(width: 32, height: 32)
                        Image(nsImage: Brand.statusBarIcon(paused: false))
                            .renderingMode(.template)
                            .foregroundColor(.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.appName)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(settings.enabled ? L10n.menuActive : L10n.menuPaused)
                            .font(.system(size: 11))
                            .foregroundColor(settings.enabled ? .green : .secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 12)

                ForEach(SettingsPane.allCases) { pane in
                    Button {
                        uiState.selectedPane = pane
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: pane.icon)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(uiState.selectedPane == pane ? .white : pane.tint)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(uiState.selectedPane == pane ? Color.accentColor : pane.tint.opacity(0.14))
                                )
                            Text(pane.title)
                                .font(.system(size: 13, weight: uiState.selectedPane == pane ? .semibold : .regular))
                                .foregroundColor(uiState.selectedPane == pane ? .primary : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(uiState.selectedPane == pane ? Color.primary.opacity(0.08) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(width: 176)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            // Detail Pane
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch uiState.selectedPane {
                    case .general:
                        GeneralPane(settings: settings, uiState: uiState)
                    case .gestures:
                        GesturesPane(settings: settings)
                    case .zones:
                        ZonesPane(settings: settings)
                    case .about:
                        AboutPane(settings: settings, uiState: uiState)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(NSColor.underPageBackgroundColor).opacity(0.45))
        }
        .frame(width: 650, height: 500)
        // Force live redraw when language switches
        .id(settings.language.rawValue)
    }
}

// MARK: - Reusable Settings Card & Rows

private struct SettingsCard<Content: View>: View {
    let header: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(header)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(NSColor.controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
        }
    }
}

private struct ToggleRow: View {
    let icon: String?
    let tint: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    init(icon: String? = nil, tint: Color = .accentColor, title: String, subtitle: String, isOn: Binding<Bool>) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
    }

    var body: some View {
        HStack(spacing: 11) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(tint.opacity(0.14))
                    )
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 9)
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(color.opacity(0.14))
        )
    }
}

// MARK: - General Pane

private struct GeneralPane: View {
    @ObservedObject var settings: Settings
    @ObservedObject var uiState: SettingsUIState

    let statusTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        SettingsCard(header: L10n.sectionEdgeGestures) {
            ToggleRow(
                icon: "speaker.wave.2.fill",
                tint: .blue,
                title: L10n.volumeTitle,
                subtitle: L10n.volumeSubtitle(swapped: settings.swapSides),
                isOn: $settings.volumeEnabled
            )
            Divider()
            ToggleRow(
                icon: "sun.max.fill",
                tint: .orange,
                title: L10n.brightnessTitle,
                subtitle: L10n.brightnessSubtitle(swapped: settings.swapSides),
                isOn: $settings.brightnessEnabled
            )
            Divider()
            ToggleRow(
                icon: "keyboard",
                tint: .purple,
                title: L10n.keyboardTitle,
                subtitle: L10n.keyboardSubtitle,
                isOn: $settings.keyboardEnabled
            )
            Divider()
            ToggleRow(
                icon: "rectangle.stack",
                tint: .green,
                title: L10n.appSwitchTitle,
                subtitle: L10n.appSwitchSubtitle,
                isOn: $settings.appSwitchEnabled
            )
        }

        SettingsCard(header: L10n.sectionStartup) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.launchAtLogin)
                        .font(.system(size: 13, weight: .medium))
                    if !LoginItem.isSupported {
                        Text(L10n.requiresMacOS13)
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { uiState.launchAtLogin },
                    set: { newVal in
                        LoginItem.setEnabled(newVal)
                        uiState.launchAtLogin = LoginItem.isEnabled
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!LoginItem.isSupported)
            }
            .padding(.vertical, 9)

            Divider()

            ToggleRow(
                title: L10n.showInDockTitle,
                subtitle: L10n.showInDockSubtitle,
                isOn: $settings.showInDock
            )

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.languageLabel)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.languageSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 175)
            }
            .padding(.vertical, 9)
        }

        SettingsCard(header: L10n.sectionPermissions) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.accessibilityTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.accessibilitySubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if uiState.axTrusted {
                    StatusPill(text: L10n.statusGranted, color: .green)
                } else {
                    Button(L10n.openSettings) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 9)

            Divider()

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.externalDisplaysTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.externalDisplaysSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !DDC.shared.isSupported {
                    StatusPill(text: L10n.ddcNotSupported, color: .secondary)
                } else if uiState.ddcCount > 0 {
                    StatusPill(text: L10n.ddcDetectedCount(uiState.ddcCount), color: .green)
                } else {
                    StatusPill(text: L10n.ddcNoneConnected, color: .secondary)
                }
            }
            .padding(.vertical, 9)
        }
        .onReceive(statusTimer) { _ in
            uiState.refreshSystemStatus()
        }
    }
}

// MARK: - Gestures Pane

private struct GesturesPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        SettingsCard(header: L10n.sectionActivationKey) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.activationKeyTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.activationKeySubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $settings.activationKey) {
                    ForEach(ActivationKeyOption.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
            }
            .padding(.vertical, 10)
        }

        SettingsCard(header: L10n.sectionFeel) {
            ToggleRow(
                title: L10n.hapticTitle,
                subtitle: L10n.hapticSubtitle,
                isOn: $settings.hapticFeedback
            )
            Divider()
            ToggleRow(
                title: L10n.fineControlTitle,
                subtitle: L10n.fineControlSubtitle,
                isOn: $settings.fineControl
            )
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.stepSizeTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.stepSizeSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $settings.steps) {
                    ForEach(StepSizeOption.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }
            .padding(.vertical, 10)
            Divider()
            ToggleRow(
                title: L10n.freezeCursorTitle,
                subtitle: L10n.freezeCursorSubtitle,
                isOn: $settings.freezeCursor
            )
        }

        SettingsCard(header: L10n.sectionTaps) {
            HStack {
                Text(L10n.doubleTapVolumeTitle)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Picker("", selection: $settings.volumeTapAction) {
                    ForEach(VolumeTapAction.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .labelsHidden()
                .frame(width: 185)
            }
            .padding(.vertical, 9)

            if settings.volumeTapAction == .custom {
                HStack(spacing: 10) {
                    Text(L10n.customVolumeTitle)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Slider(value: $settings.volumeCustomLevel, in: 0.05...1.0, step: 0.05)
                    Text("\(Int(round(settings.volumeCustomLevel * 100)))%")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
                .padding(.bottom, 10)
            }

            Divider()

            HStack {
                Text(L10n.doubleTapBrightnessTitle)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Picker("", selection: $settings.brightnessTapAction) {
                    ForEach(BrightnessTapAction.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .labelsHidden()
                .frame(width: 185)
            }
            .padding(.vertical, 9)

            if settings.brightnessTapAction == .custom {
                HStack(spacing: 10) {
                    Text(L10n.customBrightnessTitle)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Slider(value: $settings.brightnessCustomLevel, in: 0.10...1.0, step: 0.05)
                    Text("\(Int(round(settings.brightnessCustomLevel * 100)))%")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
                .padding(.bottom, 10)
            }
        }
    }
}

// MARK: - Edge Zones Pane + Live PadPreview

private struct PadPreview: View {
    @ObservedObject var settings: Settings

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let edgeFrac = CGFloat(settings.edgeWidth.normalizedWidth)
            let sideW = max(18, w * edgeFrac)
            let horzH = max(18, h * edgeFrac)
            let sideH = settings.bottomQuarterOnly ? h * 0.26 : h * 0.84
            let sideYOffset = settings.bottomQuarterOnly ? (h - sideH - 10) : (h - sideH) / 2

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.primary.opacity(0.18), lineWidth: 1.2)
                    )

                // Left Edge
                let leftIsVol = settings.swapSides
                let leftEnabled = leftIsVol ? settings.volumeEnabled : settings.brightnessEnabled
                if leftEnabled {
                    zonePill(color: leftIsVol ? .blue : .orange, symbol: leftIsVol ? "speaker.wave.2.fill" : "sun.max.fill")
                        .frame(width: sideW, height: sideH)
                        .position(x: 6 + sideW / 2, y: sideYOffset + sideH / 2)
                }

                // Right Edge
                let rightIsBri = settings.swapSides
                let rightEnabled = rightIsBri ? settings.brightnessEnabled : settings.volumeEnabled
                if rightEnabled {
                    zonePill(color: rightIsBri ? .orange : .blue, symbol: rightIsBri ? "sun.max.fill" : "speaker.wave.2.fill")
                        .frame(width: sideW, height: sideH)
                        .position(x: w - 6 - sideW / 2, y: sideYOffset + sideH / 2)
                }

                // Top Edge (Keyboard)
                if settings.keyboardEnabled {
                    zonePill(color: .purple, symbol: "keyboard")
                        .frame(width: w * 0.68, height: horzH)
                        .position(x: w / 2, y: 6 + horzH / 2)
                }

                // Bottom Edge (App Switcher)
                if settings.appSwitchEnabled {
                    zonePill(color: .green, symbol: "rectangle.stack")
                        .frame(width: w * 0.64, height: horzH)
                        .position(x: w / 2, y: h - 6 - horzH / 2)
                }
            }
        }
        .frame(height: 156)
        .animation(.easeInOut(duration: 0.18), value: settings.edgeWidth)
        .animation(.easeInOut(duration: 0.18), value: settings.bottomQuarterOnly)
        .animation(.easeInOut(duration: 0.18), value: settings.swapSides)
    }

    private func zonePill(color: Color, symbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(color.opacity(0.85), lineWidth: 1.2)
                )
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
        }
    }
}

private struct ZonesPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        PadPreview(settings: settings)
            .padding(.horizontal, 36)

        SettingsCard(header: L10n.sectionZones) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.edgeWidthTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.edgeWidthSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $settings.edgeWidth) {
                    ForEach(EdgeWidthOption.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
            }
            .padding(.vertical, 10)

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.edgeSensitivityTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(L10n.edgeSensitivitySubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $settings.activationLevel) {
                    ForEach(EdgeSensitivity.allCases) { opt in
                        Text(opt.title).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
            }
            .padding(.vertical, 10)

            Divider()

            ToggleRow(
                title: L10n.swapSidesTitle,
                subtitle: L10n.swapSidesSubtitle,
                isOn: $settings.swapSides
            )

            Divider()

            ToggleRow(
                title: L10n.bottomQuarterTitle,
                subtitle: L10n.bottomQuarterSubtitle,
                isOn: $settings.bottomQuarterOnly
            )

            Divider()

            ToggleRow(
                title: L10n.showZonesOnScreen,
                subtitle: L10n.zoneOverlayTitle,
                isOn: $settings.showEdgeZonesOverlay
            )
        }
    }
}

// MARK: - About Pane

private struct AboutPane: View {
    @ObservedObject var settings: Settings
    @ObservedObject var uiState: SettingsUIState

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 16)

            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            }

            VStack(spacing: 5) {
                Text(L10n.appName)
                    .font(.system(size: 20, weight: .bold))
                Text("\(L10n.versionLabel) \(appVersion)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            Text(L10n.tagline)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            HStack(spacing: 8) {
                StatusPill(text: "English", color: .blue)
                StatusPill(text: "Español", color: .orange)
            }
            .padding(.top, 2)

            Divider()
                .padding(.vertical, 8)
                .frame(maxWidth: 280)

            Button(role: .destructive) {
                uiState.showResetConfirm = true
            } label: {
                Text(L10n.resetToDefaults)
            }
            .controlSize(.regular)
            .alert(L10n.resetConfirmTitle, isPresented: $uiState.showResetConfirm) {
                Button(L10n.cancel, role: .cancel) {}
                Button(L10n.reset, role: .destructive) {
                    settings.resetToDefaults()
                }
            } message: {
                Text(L10n.resetConfirmMessage)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
