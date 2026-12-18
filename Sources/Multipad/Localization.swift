import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "system"
    case english = "en"
    case spanish = "es"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system:
            return L10n.isSpanishSystem ? "Automático (Sistema)" : "System Default"
        case .english:
            return "English"
        case .spanish:
            return "Español"
        }
    }
}

enum L10n {
    static var isSpanishSystem: Bool {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("es")
    }

    static var effectiveIsSpanish: Bool {
        switch Settings.shared.language {
        case .system: return isSpanishSystem
        case .english: return false
        case .spanish: return true
        }
    }

    static func t(_ en: String, _ es: String) -> String {
        effectiveIsSpanish ? es : en
    }

    // MARK: - General / Brand
    static var appName: String { "Multipad" }
    static var tagline: String {
        t(
            "Volume and brightness at your fingertips — slide along the trackpad edges.",
            "Volumen y brillo en tus dedos — desliza por los bordes del trackpad."
        )
    }

    // MARK: - Menu Bar
    static var menuActive: String { t("Active", "Activo") }
    static var menuPaused: String { t("Paused", "Pausado") }
    static var menuVolume: String { t("Volume", "Volumen") }
    static var menuBrightness: String { t("Brightness", "Brillo") }
    static var menuKeyboard: String { t("Keyboard", "Teclado") }
    static var menuAppSwitch: String { t("Apps", "Apps") }
    static var menuShowZones: String { t("Show Edge Zones", "Mostrar zonas de borde") }
    static var menuHideZones: String { t("Hide Edge Zones", "Ocultar zonas de borde") }
    static var menuSettings: String { t("Open Control Panel…", "Abrir panel de control…") }
    static var menuQuit: String { t("Quit Multipad", "Salir de Multipad") }
    static var menuNoAccessibility: String {
        t("Accessibility permission needed", "Se requiere permiso de Accesibilidad")
    }
    static var menuMuted: String { t("Muted", "Silenciado") }
    static var menuOff: String { t("Off", "Apagado") }
    static var menuUnavailable: String { t("Unavailable", "No disponible") }

    // MARK: - Settings Tabs
    static var settingsWindowTitle: String { t("Multipad Control Panel", "Panel de control de Multipad") }
    static var tabGeneral: String { t("General", "General") }
    static var tabGestures: String { t("Gestures", "Gestos") }
    static var tabEdgeZones: String { t("Edge Zones", "Zonas de borde") }
    static var tabAbout: String { t("About", "Acerca de") }

    // MARK: - General Pane
    static var sectionEdgeGestures: String { t("Edge Gestures", "Gestos en bordes") }
    static var volumeTitle: String { t("Volume", "Volumen") }
    static var brightnessTitle: String { t("Brightness", "Brillo") }
    static var keyboardTitle: String { t("Keyboard backlight", "Luz del teclado") }
    static var appSwitchTitle: String { t("App switcher", "Selector de apps") }

    static func volumeSubtitle(swapped: Bool) -> String {
        swapped
            ? t("Slide along the left edge", "Desliza por el borde izquierdo")
            : t("Slide along the right edge", "Desliza por el borde derecho")
    }

    static func brightnessSubtitle(swapped: Bool) -> String {
        swapped
            ? t("Slide along the right edge", "Desliza por el borde derecho")
            : t("Slide along the left edge", "Desliza por el borde izquierdo")
    }

    static var keyboardSubtitle: String {
        t("Slide along the top edge", "Desliza por el borde superior")
    }

    static var appSwitchSubtitle: String {
        t(
            "Flick the bottom edge to switch · double-tap for the switcher",
            "Desliza rápido el borde inferior para cambiar · doble toque para el selector"
        )
    }

    static var sectionStartup: String { t("Startup & Language", "Inicio e idioma") }
    static var launchAtLogin: String { t("Launch at login", "Abrir al iniciar sesión") }
    static var requiresMacOS13: String { t("Requires macOS 13", "Requiere macOS 13") }
    static var showInDockTitle: String { t("Show icon in Dock", "Mostrar ícono en el Dock") }
    static var showInDockSubtitle: String {
        t("Click the Dock icon anytime to open this panel", "Haz clic en el Dock para abrir este panel en cualquier momento")
    }
    static var languageLabel: String { t("Language", "Idioma") }
    static var languageSubtitle: String { t("Interface language", "Idioma de la interfaz") }

    static var sectionPermissions: String { t("Permissions & Displays", "Permisos y pantallas") }
    static var accessibilityTitle: String { t("Accessibility", "Accesibilidad") }
    static var accessibilitySubtitle: String {
        t("Needed to read trackpad touches and freeze cursor", "Necesario para gestos, congelar cursor y selector de apps")
    }
    static var statusGranted: String { t("Granted", "Concedido") }
    static var statusRequired: String { t("Required", "Requerido") }
    static var openSettings: String { t("Open Settings…", "Abrir Ajustes…") }
    static var externalDisplaysTitle: String { t("External displays", "Pantallas externas") }
    static var externalDisplaysSubtitle: String { t("Brightness via DDC/CI", "Brillo mediante DDC/CI") }
    static var ddcNotSupported: String { t("Not supported on this Mac", "No compatible en este Mac") }
    static var ddcNoneConnected: String { t("No DDC display detected", "Sin pantalla DDC detectada") }
    static func ddcDetectedCount(_ count: Int) -> String {
        if count == 1 {
            return t("1 external display ready", "1 pantalla externa lista")
        }
        return t("\(count) external displays ready", "\(count) pantallas externas listas")
    }

    // MARK: - Gestures Pane
    static var sectionActivationKey: String { t("Activation Key", "Tecla de activación") }
    static var activationKeyTitle: String { t("Require modifier key", "Requerir tecla modificadora") }
    static var activationKeySubtitle: String {
        t("Gestures only start while the chosen key is held", "Los gestos solo inician mientras se mantiene pulsada")
    }
    static var keyOff: String { t("Off", "Desactivada") }
    static var keyFn: String { "fn" }
    static var keyLeftOption: String { t("Left ⌥", "⌥ Izq.") }

    static var sectionFeel: String { t("Feel", "Sensación") }
    static var hapticTitle: String { t("Haptic feedback", "Respuesta háptica") }
    static var hapticSubtitle: String {
        t("Tick the trackpad as values change", "Pulso táctil en el trackpad al cambiar valores")
    }
    static var fineControlTitle: String { t("Fine control", "Control fino") }
    static var fineControlSubtitle: String {
        t(
            "Smaller steps for precise adjustments · hold ⇧ while sliding",
            "Pasos más precisos · mantén ⇧ al deslizar"
        )
    }
    static var stepSizeTitle: String { t("Step size", "Tamaño de paso") }
    static var stepSizeSubtitle: String {
        t("Snap levels to fixed increments", "Ajustar niveles en incrementos fijos")
    }
    static var stepSmooth: String { t("Smooth", "Fluido") }
    static var freezeCursorTitle: String { t("Freeze cursor", "Congelar cursor") }
    static var freezeCursorSubtitle: String {
        t("Freeze cursor while adjusting", "Mantiene fijo el puntero mientras ajustas")
    }

    static var sectionTaps: String { t("Taps", "Toques") }
    static var doubleTapVolumeTitle: String { t("Double-tap volume edge", "Doble toque en borde de volumen") }
    static var doubleTapBrightnessTitle: String { t("Double-tap brightness edge", "Doble toque en borde de brillo") }
    static var customVolumeTitle: String { t("Custom volume", "Volumen personalizado") }
    static var customBrightnessTitle: String { t("Custom brightness", "Brillo personalizado") }

    static var tapOff: String { t("Off", "Desactivado") }
    static var tapMute: String { t("Mute", "Silenciar") }
    static var tap25Prev: String { t("25% ↔ previous", "25% ↔ anterior") }
    static var tap50Prev: String { t("50% ↔ previous", "50% ↔ anterior") }
    static var tapCustomPrev: String { t("Custom ↔ previous", "Personalizado ↔ anterior") }
    static var tapMaxPrev: String { t("Max ↔ previous", "Máx ↔ anterior") }
    static var tapMinPrev: String { t("Min ↔ previous", "Mín ↔ anterior") }

    // MARK: - Edge Zones Pane
    static var sectionZones: String { t("Zones", "Zonas") }
    static var edgeWidthTitle: String { t("Edge width", "Ancho de borde") }
    static var edgeWidthSubtitle: String {
        t("How far in from each side counts", "Qué tan hacia adentro cuenta cada borde")
    }
    static var widthNarrow: String { t("Narrow", "Estrecho") }
    static var widthNormal: String { t("Normal", "Normal") }
    static var widthWide: String { t("Wide", "Ancho") }

    static var edgeSensitivityTitle: String { t("Edge sensitivity", "Sensibilidad de borde") }
    static var edgeSensitivitySubtitle: String {
        t("How far you slide before it engages", "Cuánto debes deslizar antes de activarse")
    }
    static var sensitivityLow: String { t("Low", "Baja") }
    static var sensitivityMedium: String { t("Medium", "Media") }
    static var sensitivityHigh: String { t("High", "Alta") }

    static var swapSidesTitle: String { t("Swap sides", "Intercambiar lados") }
    static var swapSidesSubtitle: String {
        t("Brightness right, volume left", "Brillo a la derecha, volumen a la izquierda")
    }
    static var bottomQuarterTitle: String { t("Bottom quarter only", "Solo cuarto inferior") }
    static var bottomQuarterSubtitle: String {
        t("Restrict side sliders to the lower quarter", "Limita los bordes laterales al cuarto inferior")
    }
    static var showZonesOnScreen: String { t("Show zones on screen", "Mostrar zonas en pantalla") }

    // MARK: - About Pane
    static var versionLabel: String { t("Version", "Versión") }
    static var resetToDefaults: String { t("Reset to Defaults", "Restablecer valores") }
    static var resetConfirmTitle: String { t("Reset all settings?", "¿Restablecer toda la configuración?") }
    static var resetConfirmMessage: String {
        t(
            "This restores all Multipad preferences to their default values.",
            "Esto restaurará todas las preferencias de Multipad a sus valores por defecto."
        )
    }
    static var cancel: String { t("Cancel", "Cancelar") }
    static var reset: String { t("Reset", "Restablecer") }

    // MARK: - Overlays / Switcher
    static var flickHint: String {
        t("Flick → previous app · ← back", "Desliza → app anterior · ← volver")
    }
    static var switcherHint: String {
        t("Scroll to pick · pause to switch", "Desplaza para elegir · pausa para cambiar")
    }
    static var zoneOverlayTitle: String { t("Active Trackpad Edge Zones", "Zonas activas del trackpad") }
    static var zoneOverlaySub: String {
        t("Click menu bar → Hide Edge Zones to dismiss", "Barra de menú → Ocultar zonas de borde para cerrar")
    }
    static var builtInDisplay: String { t("Built-in Display", "Pantalla integrada") }
    static var externalDisplay: String { t("External Display", "Pantalla externa") }
    static var keyboardBacklightHUD: String { t("Keyboard", "Teclado") }
    static var unsupportedDisplayHUD: String { t("No DDC Support", "Sin soporte DDC") }
}
