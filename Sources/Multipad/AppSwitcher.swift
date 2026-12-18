import Foundation
import AppKit
import CoreGraphics

// MARK: - AppSwitcher

final class AppSwitcher {
    static let shared = AppSwitcher()

    private var recent: [NSRunningApplication] = []
    private var session: [NSRunningApplication] = []
    private var index: Int = 0
    private var lastStepTime: CFAbsoluteTime = 0
    private let sessionWindow: CFAbsoluteTime = 1.6

    // Interactive switcher overlay state
    private(set) var isOpen: Bool = false
    private var scrollTap: CFMachPort?
    private var scrollRunLoopSource: CFRunLoopSource?
    private var scrollAccum: CGFloat = 0
    private let scrollStep: CGFloat = 28.0
    private var commitWork: DispatchWorkItem?
    private let settleDelay: TimeInterval = 0.55
    private let idleDelay: TimeInterval = 3.0

    private init() {
        seedRecentApps()
        observeActivations()
    }

    private func seedRecentApps() {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        recent = running
        if let front = NSWorkspace.shared.frontmostApplication,
           front.activationPolicy == .regular {
            promote(front)
        }
    }

    private func observeActivations() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            self?.promote(app)
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.recent.removeAll { $0.processIdentifier == app.processIdentifier }
        }
    }

    private func promote(_ app: NSRunningApplication) {
        // Don't scramble order while an interactive flick session is still fresh
        if isOpen { return }
        recent.removeAll { $0.processIdentifier == app.processIdentifier || $0.isTerminated }
        recent.insert(app, at: 0)
    }

    private func currentApps() -> [NSRunningApplication] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        let runningPIDs = Set(running.map { $0.processIdentifier })
        var ordered = recent.filter { runningPIDs.contains($0.processIdentifier) && !$0.isTerminated }
        let existingPIDs = Set(ordered.map { $0.processIdentifier })
        for app in running where !existingPIDs.contains(app.processIdentifier) {
            ordered.append(app)
        }
        recent = ordered
        return ordered
    }

    // MARK: - Bottom-edge Flick Switch

    func flick(forward: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.isOpen {
                self.stepSelection(delta: forward ? 1 : -1)
                return
            }

            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastStepTime > self.sessionWindow || self.session.isEmpty {
                self.session = self.currentApps()
                self.index = 0
            }
            guard self.session.count >= 2 else {
                Haptics.detent()
                return
            }

            let nextIndex = forward
                ? min(self.session.count - 1, self.index + 1)
                : max(0, self.index - 1)

            if nextIndex == self.index {
                Haptics.detent()
                return
            }

            self.index = nextIndex
            self.lastStepTime = now
            let target = self.session[nextIndex]
            self.activate(target)
            Haptics.tick()
            FlickToast.shared.show(app: target, forward: forward)
        }
    }

    // MARK: - Double-Tap Interactive Switcher

    func openSwitcher() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.isOpen {
                self.commitAndClose()
                return
            }
            let apps = self.currentApps()
            guard !apps.isEmpty else { return }

            self.session = apps
            self.index = apps.count > 1 ? 1 : 0
            self.isOpen = true
            self.scrollAccum = 0

            SwitcherOverlay.shared.show(apps: apps, selectedIndex: self.index)
            self.installScrollTap()
            self.scheduleCommit(after: self.idleDelay)
        }
    }

    func cancelSwitcher() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isOpen else { return }
            self.cleanupSwitcher()
        }
    }

    func commitAndClose() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isOpen else { return }
            let target = (self.index >= 0 && self.index < self.session.count) ? self.session[self.index] : nil
            self.cleanupSwitcher()
            if let app = target {
                self.activate(app)
                self.promote(app)
                Haptics.tick()
            }
        }
    }

    private func cleanupSwitcher() {
        commitWork?.cancel()
        commitWork = nil
        removeScrollTap()
        isOpen = false
        SwitcherOverlay.shared.hide()
    }

    private func scheduleCommit(after delay: TimeInterval) {
        commitWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.commitAndClose()
        }
        commitWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func stepSelection(delta: Int) {
        guard isOpen, !session.isEmpty else { return }
        let next = max(0, min(session.count - 1, index + delta))
        if next == index {
            Haptics.detent()
            SwitcherOverlay.shared.bump(atEnd: delta > 0)
        } else {
            index = next
            Haptics.tick()
            SwitcherOverlay.shared.updateSelection(index)
        }
        scheduleCommit(after: settleDelay)
    }

    private func activate(_ app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        app.activate(options: [.activateIgnoringOtherApps])
    }

    // MARK: - CGEventTap for Scroll-to-Pick

    private func installScrollTap() {
        removeScrollTap()
        let mask: CGEventMask =
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: switcherEventTapCallback,
            userInfo: refcon
        ) else {
            NSLog("[Multipad] scroll tap unavailable (check Accessibility permission)")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        scrollTap = tap
        scrollRunLoopSource = source
    }

    private func removeScrollTap() {
        if let tap = scrollTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            scrollTap = nil
        }
        if let src = scrollRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            scrollRunLoopSource = nil
        }
    }

    fileprivate func handleTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = scrollTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard isOpen else { return Unmanaged.passUnretained(event) }

        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 53 { // Escape
                cancelSwitcher()
                return nil
            } else if keyCode == 36 || keyCode == 76 { // Return / Enter
                commitAndClose()
                return nil
            } else if keyCode == 124 { // Right arrow
                stepSelection(delta: 1)
                return nil
            } else if keyCode == 123 { // Left arrow
                stepSelection(delta: -1)
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown {
            commitAndClose()
            return nil
        }

        if type == .scrollWheel {
            // Read both horizontal and vertical delta so scrolling in any natural direction works smoothly
            let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
            let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            let dominant = abs(dx) >= abs(dy) ? -dx : -dy

            // Respect trackpad natural scrolling direction
            let inverted = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? true
            let signed = inverted ? dominant : -dominant

            scrollAccum += CGFloat(signed)
            if abs(scrollAccum) >= scrollStep {
                let step = scrollAccum > 0 ? 1 : -1
                scrollAccum = 0
                stepSelection(delta: step)
            } else if abs(signed) > 0.5 {
                scheduleCommit(after: settleDelay)
            }
            return nil // Consume scroll while switcher is open
        }

        return Unmanaged.passUnretained(event)
    }
}

private func switcherEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let switcher = Unmanaged<AppSwitcher>.fromOpaque(refcon).takeUnretainedValue()
    return switcher.handleTapEvent(type: type, event: event)
}
