import Foundation
import AppKit
import CoreGraphics

enum EdgeControl: Equatable {
    case volume
    case brightness
    case keyboard
    case appSwitch
}

final class GestureEngine {
    static let shared = GestureEngine()

    private let lock = NSLock()

    // Per-touch state
    private var activeID: Int32?
    private var control: EdgeControl?
    private var eligible: Bool = false
    private var horizontal: Bool = false
    private var armed: Bool = false
    private var flickFired: Bool = false
    private var frozen: Bool = false

    private var startSlide: Float = 0
    private var lastSlide: Float = 0
    private var startPerp: Float = 0
    private var maxTravel: Float = 0
    private var startTime: Double = 0
    private var lastTime: Double = 0
    private var savedCursor: CGPoint = .zero

    // Slider tracking
    private var level: Float = 0
    private var lastWrittenLevel: Float = -1
    private var unmutedThisDrag: Bool = false
    private var accum: Float = 0
    private var lastDetentIndex: Int = -1
    private var activeDisplayID: CGDirectDisplayID = CGMainDisplayID()
    private var activeDisplayName: String = ""
    private var unsupportedDisplay: Bool = false

    // Double-tap state
    private var lastTapTime: Double = 0
    private var lastTapControl: EdgeControl?
    private var volSavedBeforePreset: Float?
    private var briSavedBeforePreset: Float?

    // Gesture Guard constants (matching Haptiker v1.1.1+ tuning)
    private let activationDelay: Double = 0.10     // 100 ms minimum contact filter
    private let tapMaxDuration: Double = 0.24
    private let tapMaxTravel: Float = 0.035
    private let doubleTapWindow: Double = 0.36
    private let accelGain: Float = 0.35

    private init() {}

    func processFrame(touches: UnsafeBufferPointer<MTTouch>, timestamp: Double) {
        let settings = Settings.shared
        if !settings.enabled || AppSwitcher.shared.isOpen {
            lock.lock()
            if activeID != nil { resetGesture() }
            lock.unlock()
            return
        }

        // Zero-allocation single-pass scan for active touches
        var activeCount = 0
        var singleTouch: MTTouch?
        for i in 0..<touches.count {
            let t = touches[i]
            if t.isTouching {
                activeCount += 1
                if activeCount == 1 {
                    singleTouch = t
                } else {
                    break
                }
            }
        }

        lock.lock()
        defer { lock.unlock() }

        // STRICT GUARD: Multi-finger touches (scroll, pinch, swipe) always cancel edge gestures
        if activeCount > 1 {
            if activeID != nil { resetGesture() }
            return
        }

        // Touch ended (0 fingers)
        if activeCount == 0 {
            if activeID != nil {
                handleTouchEnded(timestamp: timestamp)
            }
            return
        }

        let touch = singleTouch!
        let x = touch.normalized.position.x
        let y = touch.normalized.position.y

        // New finger landed
        if activeID == nil {
            beginTouch(touch: touch, x: x, y: y, timestamp: timestamp)
            return
        }

        // Different finger ID appeared seamlessly
        if activeID != touch.identifier {
            resetGesture()
            beginTouch(touch: touch, x: x, y: y, timestamp: timestamp)
            return
        }

        guard eligible, let ctrl = control else { return }

        let slide = horizontal ? x : y
        let perp = horizontal ? y : x
        let dt = max(0.001, timestamp - lastTime)
        let elapsed = timestamp - startTime
        let travelFromStart = abs(slide - startSlide)
        maxTravel = max(maxTravel, travelFromStart)

        let edgeW = settings.edgeWidth.normalizedWidth

        // Before arming: check edge drift guard
        if !armed {
            let perpDrift = abs(perp - startPerp)
            if perpDrift > edgeW * 1.75 {
                // Finger moved into center of trackpad -> normal pointing, not edge slider
                eligible = false
                return
            }

            // Bottom-edge App Switcher flick detection
            if ctrl == .appSwitch {
                if !flickFired && travelFromStart >= 0.075 {
                    flickFired = true
                    armed = true
                    let forward = (slide - startSlide) > 0
                    AppSwitcher.shared.flick(forward: forward)
                }
                lastSlide = slide
                lastTime = timestamp
                return
            }

            // Slider arming guard: require BOTH >= 100 ms contact AND >= engageDistance
            let engageDist = settings.activationLevel.engageDistance
            if elapsed >= activationDelay && travelFromStart >= engageDist {
                armSlider(ctrl: ctrl, currentSlide: slide)
            } else {
                lastSlide = slide
                lastTime = timestamp
                return
            }
        }

        // Already armed
        if ctrl == .appSwitch {
            lastSlide = slide
            lastTime = timestamp
            return
        }

        // Freeze cursor while adjusting slider
        if settings.freezeCursor && frozen {
            CGWarpMouseCursorPosition(savedCursor)
        }

        let rawDelta = slide - lastSlide
        lastSlide = slide
        lastTime = timestamp

        guard abs(rawDelta) > 0.0001 else { return }

        // Velocity-assisted acceleration + fine control (setting or Shift key)
        let speed = abs(rawDelta) / Float(dt)
        let fineActive = settings.fineControl || isShiftHeld()
        let baseSensitivity: Float = fineActive ? 0.45 : 1.15
        let accel = fineActive ? 1.0 : min(1.85, 1.0 + speed * accelGain)
        let delta = rawDelta * baseSensitivity * accel

        applySliderDelta(ctrl: ctrl, delta: delta)
    }

    // MARK: - Touch Lifecycle

    private func beginTouch(touch: MTTouch, x: Float, y: Float, timestamp: Double) {
        activeID = touch.identifier
        startTime = timestamp
        lastTime = timestamp
        maxTravel = 0
        armed = false
        flickFired = false
        frozen = false
        eligible = false
        control = nil

        let settings = Settings.shared
        guard isActivationKeySatisfied(settings.activationKey) else { return }

        let w = settings.edgeWidth.normalizedWidth
        let sideYMax: Float = settings.bottomQuarterOnly ? 0.28 : 0.94
        let sideYMin: Float = 0.05

        // Classify edge strictly from initial touch-down position
        if x >= (1.0 - w) && y >= sideYMin && y <= sideYMax {
            let ctrl: EdgeControl = settings.swapSides ? .brightness : .volume
            if isControlEnabled(ctrl) {
                control = ctrl
                horizontal = false
                eligible = true
            }
        } else if x <= w && y >= sideYMin && y <= sideYMax {
            let ctrl: EdgeControl = settings.swapSides ? .volume : .brightness
            if isControlEnabled(ctrl) {
                control = ctrl
                horizontal = false
                eligible = true
            }
        } else if y >= (1.0 - w) && x >= 0.09 && x <= 0.91 {
            if isControlEnabled(.keyboard) && KeyboardBacklight.shared.isAvailable {
                control = .keyboard
                horizontal = true
                eligible = true
            }
        } else if y <= w && x >= 0.12 && x <= 0.88 {
            if isControlEnabled(.appSwitch) {
                control = .appSwitch
                horizontal = true
                eligible = true
            }
        }

        if eligible {
            startSlide = horizontal ? x : y
            lastSlide = startSlide
            startPerp = horizontal ? y : x
        }
    }

    private func armSlider(ctrl: EdgeControl, currentSlide: Float) {
        armed = true
        lastSlide = currentSlide
        accum = 0
        lastWrittenLevel = -1
        unmutedThisDrag = false
        unsupportedDisplay = false

        if Settings.shared.freezeCursor {
            if let loc = CGEvent(source: nil)?.location {
                savedCursor = loc
                frozen = true
            }
        }

        switch ctrl {
        case .volume:
            level = VolumeController.shared.getVolume()
            unmutedThisDrag = !VolumeController.shared.isMuted()
        case .brightness:
            let disp = BrightnessController.shared.displayUnderCursor()
            activeDisplayID = disp.id
            activeDisplayName = disp.name
            if let cur = BrightnessController.shared.getBrightness(for: disp.id) {
                level = cur
            } else {
                unsupportedDisplay = true
                level = 0
                HUD.shared.show(
                    symbol: "sun.max.fill",
                    level: 0,
                    title: activeDisplayName,
                    subtitle: L10n.unsupportedDisplayHUD,
                    isUnavailable: true
                )
            }
        case .keyboard:
            KeyboardBacklight.shared.disableAutoBrightnessForManualControl()
            level = KeyboardBacklight.shared.getBrightness()
        case .appSwitch:
            break
        }

        lastDetentIndex = detentBucket(for: level)
        Haptics.tick()
    }

    private func applySliderDelta(ctrl: EdgeControl, delta: Float) {
        if ctrl == .brightness && unsupportedDisplay {
            return
        }

        let settings = Settings.shared
        let prevLevel = level
        let minBound: Float = (ctrl == .brightness)
            ? BrightnessController.shared.minimumBrightness(for: activeDisplayID)
            : 0.0

        if let stepInc = settings.steps.increment {
            accum += delta
            if abs(accum) >= stepInc {
                let count = floor(abs(accum) / stepInc)
                let signedStep = (accum > 0 ? 1 : -1) * count * stepInc
                accum -= signedStep
                let rawNew = max(minBound, min(1, level + signedStep))
                level = max(minBound, min(1, round(rawNew / stepInc) * stepInc))
            } else {
                return
            }
        } else {
            level = max(minBound, min(1, level + delta))
        }

        // Bound haptic bump
        let hitMin = (level <= minBound + 0.001 && prevLevel > minBound + 0.001)
        let hitMax = (level >= 0.999 && prevLevel < 0.999)
        let newBucket = detentBucket(for: level)
        if hitMin || hitMax {
            Haptics.detent()
        } else if settings.steps.increment != nil {
            if abs(level - prevLevel) > 0.0005 {
                Haptics.tick()
            }
        } else if newBucket != lastDetentIndex {
            Haptics.tick()
        }
        lastDetentIndex = newBucket

        // Skip redundant hardware IPC & HUD redraws if quantized value hasn't moved meaningfully
        if lastWrittenLevel >= 0 && abs(level - lastWrittenLevel) < 0.002 && !hitMin && !hitMax {
            return
        }
        lastWrittenLevel = level

        switch ctrl {
        case .volume:
            if !unmutedThisDrag && level > 0.001 {
                VolumeController.shared.setMuted(false)
                unmutedThisDrag = true
            }
            VolumeController.shared.setVolume(level, unmuteIfNeeded: false)
            let muted = !unmutedThisDrag || level <= 0.001
            let sym = VolumeController.shared.symbol(for: level, muted: muted)
            HUD.shared.show(
                symbol: sym,
                level: muted ? 0 : level,
                title: VolumeController.shared.currentOutputName,
                subtitle: nil,
                isMuted: muted
            )

        case .brightness:
            BrightnessController.shared.setBrightness(level, for: activeDisplayID)
            let sym = level < 0.35 ? "sun.min.fill" : "sun.max.fill"
            HUD.shared.show(
                symbol: sym,
                level: level,
                title: activeDisplayName,
                subtitle: nil
            )

        case .keyboard:
            let effective: Float = level <= 0.005 ? 0.0 : (level >= 0.995 ? 1.0 : level)
            level = effective
            KeyboardBacklight.shared.setBrightness(effective)
            let isOff = effective <= 0.005
            let sym = isOff ? "light.min" : "keyboard.fill"
            HUD.shared.show(
                symbol: sym,
                level: effective,
                title: L10n.keyboardBacklightHUD,
                subtitle: isOff ? L10n.menuOff : nil
            )

        case .appSwitch:
            break
        }
    }

    private func handleTouchEnded(timestamp: Double) {
        let wasEligible = eligible
        let wasArmed = armed
        let ctrl = control
        let duration = timestamp - startTime
        let travel = maxTravel

        resetGesture()

        guard wasEligible, !wasArmed, let ctrl = ctrl else { return }
        guard duration <= tapMaxDuration && travel <= tapMaxTravel else { return }

        // Check double-tap window
        if lastTapControl == ctrl && (timestamp - lastTapTime) <= doubleTapWindow {
            lastTapControl = nil
            lastTapTime = 0
            executeDoubleTap(for: ctrl)
        } else {
            lastTapControl = ctrl
            lastTapTime = timestamp
        }
    }

    // MARK: - Double-Tap Presets

    private func executeDoubleTap(for ctrl: EdgeControl) {
        let settings = Settings.shared

        switch ctrl {
        case .volume:
            let action = settings.volumeTapAction
            guard action != .off else { return }
            Haptics.strong()

            switch action {
            case .off:
                break
            case .mute:
                let currentlyMuted = VolumeController.shared.isMuted()
                let newMuted = !currentlyMuted
                VolumeController.shared.setMuted(newMuted)
                let curVol = VolumeController.shared.getVolume()
                let sym = VolumeController.shared.symbol(for: curVol, muted: newMuted)
                HUD.shared.show(
                    symbol: sym,
                    level: newMuted ? 0 : curVol,
                    title: VolumeController.shared.currentOutputName,
                    subtitle: newMuted ? L10n.menuMuted : nil,
                    isMuted: newMuted
                )

            case .preset25:
                toggleVolumePreset(target: 0.25)
            case .preset50:
                toggleVolumePreset(target: 0.50)
            case .custom:
                toggleVolumePreset(target: max(0, min(1, settings.volumeCustomLevel)))
            }

        case .brightness:
            let action = settings.brightnessTapAction
            guard action != .off else { return }
            let disp = BrightnessController.shared.displayUnderCursor()
            guard let cur = BrightnessController.shared.getBrightness(for: disp.id) else {
                HUD.shared.show(
                    symbol: "sun.max.fill",
                    level: 0,
                    title: disp.name,
                    subtitle: L10n.unsupportedDisplayHUD,
                    isUnavailable: true
                )
                return
            }
            Haptics.strong()

            switch action {
            case .off:
                break
            case .max:
                toggleBrightnessPreset(target: 1.0, current: cur, displayID: disp.id, displayName: disp.name)
            case .min:
                let floorVal = BrightnessController.shared.minimumBrightness(for: disp.id)
                toggleBrightnessPreset(target: floorVal, current: cur, displayID: disp.id, displayName: disp.name)
            case .custom:
                let floorVal = BrightnessController.shared.minimumBrightness(for: disp.id)
                toggleBrightnessPreset(target: max(floorVal, min(1, settings.brightnessCustomLevel)), current: cur, displayID: disp.id, displayName: disp.name)
            }

        case .appSwitch:
            Haptics.strong()
            AppSwitcher.shared.openSwitcher()

        case .keyboard:
            break
        }
    }

    private func toggleVolumePreset(target: Float) {
        let cur = VolumeController.shared.getVolume()
        let next: Float
        if abs(cur - target) < 0.03, let saved = volSavedBeforePreset {
            next = saved
            volSavedBeforePreset = nil
        } else {
            volSavedBeforePreset = cur
            next = target
        }
        VolumeController.shared.setMuted(false)
        VolumeController.shared.setVolume(next)
        let sym = VolumeController.shared.symbol(for: next, muted: false)
        HUD.shared.show(
            symbol: sym,
            level: next,
            title: VolumeController.shared.currentOutputName,
            subtitle: nil
        )
    }

    private func toggleBrightnessPreset(target: Float, current: Float, displayID: CGDirectDisplayID, displayName: String) {
        let next: Float
        if abs(current - target) < 0.04, let saved = briSavedBeforePreset {
            next = saved
            briSavedBeforePreset = nil
        } else {
            briSavedBeforePreset = current
            next = target
        }
        BrightnessController.shared.setBrightness(next, for: displayID)
        let sym = next < 0.35 ? "sun.min.fill" : "sun.max.fill"
        HUD.shared.show(symbol: sym, level: next, title: displayName, subtitle: nil)
    }

    // MARK: - Helpers

    private func resetGesture() {
        activeID = nil
        control = nil
        eligible = false
        armed = false
        flickFired = false
        frozen = false
        accum = 0
    }

    private func detentBucket(for val: Float) -> Int {
        Int(round(val * 20.0)) // Tick every 5% in smooth mode
    }

    private func isControlEnabled(_ ctrl: EdgeControl) -> Bool {
        let s = Settings.shared
        switch ctrl {
        case .volume:     return s.volumeEnabled
        case .brightness: return s.brightnessEnabled
        case .keyboard:   return s.keyboardEnabled
        case .appSwitch:  return s.appSwitchEnabled
        }
    }

    private func isShiftHeld() -> Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskShift)
    }

    private func isActivationKeySatisfied(_ option: ActivationKeyOption) -> Bool {
        switch option {
        case .off:
            return true
        case .fn:
            return CGEventSource.flagsState(.combinedSessionState).contains(.maskSecondaryFn)
        case .leftOption:
            // Virtual keyCode 58 = Left Option (kVK_Option)
            return CGEventSource.keyState(.combinedSessionState, key: 58)
        }
    }
}
