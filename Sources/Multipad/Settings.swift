import Foundation
import Combine
import ServiceManagement

enum EdgeWidthOption: Int, CaseIterable, Identifiable {
    case narrow = 0
    case normal = 1
    case wide = 2

    var id: Int { rawValue }

    /// Normalized edge zone thickness (0..1 of trackpad dimension)
    var normalizedWidth: Float {
        switch self {
        case .narrow: return 0.065
        case .normal: return 0.095
        case .wide:   return 0.135
        }
    }

    var title: String {
        switch self {
        case .narrow: return L10n.widthNarrow
        case .normal: return L10n.widthNormal
        case .wide:   return L10n.widthWide
        }
    }
}

enum EdgeSensitivity: Int, CaseIterable, Identifiable {
    case low = 0
    case medium = 1
    case high = 2

    var id: Int { rawValue }

    /// Minimum normalized slide distance before gesture engages
    var engageDistance: Float {
        switch self {
        case .low:    return 0.075
        case .medium: return 0.045
        case .high:   return 0.025
        }
    }

    var title: String {
        switch self {
        case .low:    return L10n.sensitivityLow
        case .medium: return L10n.sensitivityMedium
        case .high:   return L10n.sensitivityHigh
        }
    }
}

enum StepSizeOption: Int, CaseIterable, Identifiable {
    case smooth = 0
    case one = 1
    case five = 5
    case ten = 10

    var id: Int { rawValue }

    var increment: Float? {
        switch self {
        case .smooth: return nil
        case .one:    return 0.01
        case .five:   return 0.05
        case .ten:    return 0.10
        }
    }

    var title: String {
        switch self {
        case .smooth: return L10n.stepSmooth
        case .one:    return "1%"
        case .five:   return "5%"
        case .ten:    return "10%"
        }
    }
}

enum ActivationKeyOption: Int, CaseIterable, Identifiable {
    case off = 0
    case fn = 1
    case leftOption = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off:        return L10n.keyOff
        case .fn:         return L10n.keyFn
        case .leftOption: return L10n.keyLeftOption
        }
    }
}

enum VolumeTapAction: Int, CaseIterable, Identifiable {
    case off = 0
    case mute = 1
    case preset25 = 2
    case preset50 = 3
    case custom = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off:      return L10n.tapOff
        case .mute:     return L10n.tapMute
        case .preset25: return L10n.tap25Prev
        case .preset50: return L10n.tap50Prev
        case .custom:   return L10n.tapCustomPrev
        }
    }
}

enum BrightnessTapAction: Int, CaseIterable, Identifiable {
    case off = 0
    case max = 1
    case min = 2
    case custom = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off:    return L10n.tapOff
        case .max:    return L10n.tapMaxPrev
        case .min:    return L10n.tapMinPrev
        case .custom: return L10n.tapCustomPrev
        }
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    static let didChangeNotification = Notification.Name("com.multipad.settingsDidChange")

    private let d = UserDefaults.standard
    private var isResetting = false

    private enum Keys {
        static let enabled = "enabled"
        static let volumeEnabled = "volumeEnabled"
        static let brightnessEnabled = "brightnessEnabled"
        static let keyboardEnabled = "keyboardEnabled"
        static let appSwitchEnabled = "appSwitchEnabled"

        static let swapSides = "swapSides"
        static let bottomQuarterOnly = "bottomQuarterOnly"
        static let edgeWidth = "edgeWidth"
        static let activationLevel = "activationLevel"

        static let hapticFeedback = "hapticFeedback"
        static let fineControl = "fineControl"
        static let steps = "steps"
        static let freezeCursor = "freezeCursor"
        static let activationKey = "activationKey"

        static let volumeTapAction = "volumeTapAction"
        static let volumeCustomLevel = "volumeCustomLevel"
        static let brightnessTapAction = "brightnessTapAction"
        static let brightnessCustomLevel = "brightnessCustomLevel"

        static let language = "appLanguage"
        static let showInDock = "showInDock"
    }

    @Published var enabled: Bool { didSet { save(enabled, Keys.enabled) } }
    @Published var volumeEnabled: Bool { didSet { save(volumeEnabled, Keys.volumeEnabled) } }
    @Published var brightnessEnabled: Bool { didSet { save(brightnessEnabled, Keys.brightnessEnabled) } }
    @Published var keyboardEnabled: Bool { didSet { save(keyboardEnabled, Keys.keyboardEnabled) } }
    @Published var appSwitchEnabled: Bool { didSet { save(appSwitchEnabled, Keys.appSwitchEnabled) } }

    @Published var swapSides: Bool { didSet { save(swapSides, Keys.swapSides) } }
    @Published var bottomQuarterOnly: Bool { didSet { save(bottomQuarterOnly, Keys.bottomQuarterOnly) } }
    @Published var edgeWidth: EdgeWidthOption { didSet { save(edgeWidth.rawValue, Keys.edgeWidth) } }
    @Published var activationLevel: EdgeSensitivity { didSet { save(activationLevel.rawValue, Keys.activationLevel) } }

    @Published var hapticFeedback: Bool { didSet { save(hapticFeedback, Keys.hapticFeedback) } }
    @Published var fineControl: Bool { didSet { save(fineControl, Keys.fineControl) } }
    @Published var steps: StepSizeOption { didSet { save(steps.rawValue, Keys.steps) } }
    @Published var freezeCursor: Bool { didSet { save(freezeCursor, Keys.freezeCursor) } }
    @Published var activationKey: ActivationKeyOption { didSet { save(activationKey.rawValue, Keys.activationKey) } }

    @Published var volumeTapAction: VolumeTapAction { didSet { save(volumeTapAction.rawValue, Keys.volumeTapAction) } }
    @Published var volumeCustomLevel: Float { didSet { save(volumeCustomLevel, Keys.volumeCustomLevel) } }
    @Published var brightnessTapAction: BrightnessTapAction { didSet { save(brightnessTapAction.rawValue, Keys.brightnessTapAction) } }
    @Published var brightnessCustomLevel: Float { didSet { save(brightnessCustomLevel, Keys.brightnessCustomLevel) } }

    @Published var language: AppLanguage { didSet { save(language.rawValue, Keys.language) } }
    @Published var showInDock: Bool { didSet { save(showInDock, Keys.showInDock) } }

    /// Runtime-only state (not persisted)
    @Published var showEdgeZonesOverlay: Bool = false {
        didSet {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    private init() {
        d.register(defaults: [
            Keys.enabled: true,
            Keys.volumeEnabled: true,
            Keys.brightnessEnabled: true,
            Keys.keyboardEnabled: true,
            Keys.appSwitchEnabled: false,
            Keys.swapSides: false,
            Keys.bottomQuarterOnly: false,
            Keys.edgeWidth: EdgeWidthOption.normal.rawValue,
            Keys.activationLevel: EdgeSensitivity.medium.rawValue,
            Keys.hapticFeedback: true,
            Keys.fineControl: false,
            Keys.steps: StepSizeOption.smooth.rawValue,
            Keys.freezeCursor: true,
            Keys.activationKey: ActivationKeyOption.off.rawValue,
            Keys.volumeTapAction: VolumeTapAction.mute.rawValue,
            Keys.volumeCustomLevel: Float(0.30),
            Keys.brightnessTapAction: BrightnessTapAction.off.rawValue,
            Keys.brightnessCustomLevel: Float(0.50),
            Keys.language: AppLanguage.system.rawValue,
            Keys.showInDock: false
        ])

        self.enabled = d.bool(forKey: Keys.enabled)
        self.volumeEnabled = d.bool(forKey: Keys.volumeEnabled)
        self.brightnessEnabled = d.bool(forKey: Keys.brightnessEnabled)
        self.keyboardEnabled = d.bool(forKey: Keys.keyboardEnabled)
        self.appSwitchEnabled = d.bool(forKey: Keys.appSwitchEnabled)

        self.swapSides = d.bool(forKey: Keys.swapSides)
        self.bottomQuarterOnly = d.bool(forKey: Keys.bottomQuarterOnly)
        self.edgeWidth = EdgeWidthOption(rawValue: d.integer(forKey: Keys.edgeWidth)) ?? .normal
        self.activationLevel = EdgeSensitivity(rawValue: d.integer(forKey: Keys.activationLevel)) ?? .medium

        self.hapticFeedback = d.bool(forKey: Keys.hapticFeedback)
        self.fineControl = d.bool(forKey: Keys.fineControl)
        self.steps = StepSizeOption(rawValue: d.integer(forKey: Keys.steps)) ?? .smooth
        self.freezeCursor = d.bool(forKey: Keys.freezeCursor)
        self.activationKey = ActivationKeyOption(rawValue: d.integer(forKey: Keys.activationKey)) ?? .off

        self.volumeTapAction = VolumeTapAction(rawValue: d.integer(forKey: Keys.volumeTapAction)) ?? .mute
        self.volumeCustomLevel = d.float(forKey: Keys.volumeCustomLevel)
        self.brightnessTapAction = BrightnessTapAction(rawValue: d.integer(forKey: Keys.brightnessTapAction)) ?? .off
        self.brightnessCustomLevel = d.float(forKey: Keys.brightnessCustomLevel)

        self.language = AppLanguage(rawValue: d.string(forKey: Keys.language) ?? "system") ?? .system
        self.showInDock = d.bool(forKey: Keys.showInDock)
    }

    private func save(_ value: Any, _ key: String) {
        guard !isResetting else { return }
        d.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func resetToDefaults() {
        isResetting = true
        enabled = true
        volumeEnabled = true
        brightnessEnabled = true
        keyboardEnabled = true
        appSwitchEnabled = false
        swapSides = false
        bottomQuarterOnly = false
        edgeWidth = .normal
        activationLevel = .medium
        hapticFeedback = true
        fineControl = false
        steps = .smooth
        freezeCursor = true
        activationKey = .off
        volumeTapAction = .mute
        volumeCustomLevel = 0.30
        brightnessTapAction = .off
        brightnessCustomLevel = 0.50
        language = .system
        showInDock = false
        isResetting = false

        let allKeys = [
            Keys.enabled, Keys.volumeEnabled, Keys.brightnessEnabled,
            Keys.keyboardEnabled, Keys.appSwitchEnabled, Keys.swapSides,
            Keys.bottomQuarterOnly, Keys.edgeWidth, Keys.activationLevel,
            Keys.hapticFeedback, Keys.fineControl, Keys.steps,
            Keys.freezeCursor, Keys.activationKey, Keys.volumeTapAction,
            Keys.volumeCustomLevel, Keys.brightnessTapAction, Keys.brightnessCustomLevel,
            Keys.language, Keys.showInDock
        ]
        for k in allKeys {
            d.removeObject(forKey: k)
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}

enum LoginItem {
    static var isSupported: Bool {
        if #available(macOS 13.0, *) { return true }
        return false
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    static func setEnabled(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("[Multipad] login item toggle failed: %@", error.localizedDescription)
            }
        }
    }
}
