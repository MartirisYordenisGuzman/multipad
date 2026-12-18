import Foundation
import AppKit
import CoreAudio
import AudioToolbox
import CoreGraphics
import IOKit

// MARK: - Haptic Feedback

enum Haptics {
    static func tick() {
        guard Settings.shared.hapticFeedback else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    static func strong() {
        guard Settings.shared.hapticFeedback else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }

    static func detent() {
        guard Settings.shared.hapticFeedback else { return }
        DispatchQueue.main.async {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }
}

// MARK: - VolumeController (CoreAudio)

final class VolumeController {
    static let shared = VolumeController()

    private var cachedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var cachedDeviceName: String = ""
    private var cachedBaseSymbol: String = "speaker.wave.2.fill"
    private var cachedSupportsVirtualMain: Bool = false
    private let lock = NSLock()

    private init() {
        refreshOutputDevice()
        installDeviceChangeListener()
    }

    private func installDeviceChangeListener() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            DispatchQueue.global(qos: .utility)
        ) { [weak self] _, _ in
            self?.refreshOutputDevice()
        }
    }

    func refreshOutputDevice() {
        let dev = defaultOutputDeviceID()
        let name = deviceName(for: dev)
        let sym = detectSymbol(for: dev, name: name)
        var supportsVirtual = false
        if dev != kAudioObjectUnknown {
            var virtualAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var settable = DarwinBoolean(false)
            if AudioObjectHasProperty(dev, &virtualAddr),
               AudioObjectIsPropertySettable(dev, &virtualAddr, &settable) == noErr,
               settable.boolValue {
                supportsVirtual = true
            }
        }
        lock.lock()
        cachedDeviceID = dev
        cachedDeviceName = name
        cachedBaseSymbol = sym
        cachedSupportsVirtualMain = supportsVirtual
        lock.unlock()
    }

    private func activeDeviceID() -> (id: AudioDeviceID, supportsVirtual: Bool) {
        lock.lock()
        let id = cachedDeviceID
        let virt = cachedSupportsVirtualMain
        lock.unlock()
        if id != kAudioObjectUnknown {
            return (id, virt)
        }
        refreshOutputDevice()
        lock.lock()
        defer { lock.unlock() }
        return (cachedDeviceID, cachedSupportsVirtualMain)
    }

    private func defaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : AudioDeviceID(kAudioObjectUnknown)
    }

    private func deviceName(for deviceID: AudioDeviceID) -> String {
        guard deviceID != kAudioObjectUnknown else { return "" }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &nameRef)
        if status == noErr, let cfStr = nameRef?.takeRetainedValue() {
            return cfStr as String
        }
        return ""
    }

    private func transportType(for deviceID: AudioDeviceID) -> UInt32 {
        guard deviceID != kAudioObjectUnknown else { return 0 }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &transport)
        return transport
    }

    private func dataSourceID(for deviceID: AudioDeviceID) -> UInt32 {
        guard deviceID != kAudioObjectUnknown else { return 0 }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var source: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &source)
        return source
    }

    private func detectSymbol(for deviceID: AudioDeviceID, name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        if lower.contains("headphone") || lower.contains("earphone") || lower.contains("bose") || lower.contains("sony wh") || lower.contains("auricular") {
            return "headphones"
        }
        if lower.contains("homepod") { return "homepod.fill" }

        let transport = transportType(for: deviceID)
        if transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort {
            return "display"
        }
        if transport == kAudioDeviceTransportTypeAirPlay {
            return "airplayaudio"
        }
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
            return "headphones"
        }

        // Check built-in headphone jack data source ('hdpn')
        let src = dataSourceID(for: deviceID)
        if src == 0x6864706E { // 'hdpn'
            return "headphones"
        }
        return "speaker.wave.2.fill"
    }

    var currentOutputName: String {
        lock.lock()
        let n = cachedDeviceName
        lock.unlock()
        return n.isEmpty ? L10n.menuVolume : n
    }

    func symbol(for level: Float, muted: Bool) -> String {
        if muted || level <= 0.001 {
            return "speaker.slash.fill"
        }
        lock.lock()
        let base = cachedBaseSymbol
        lock.unlock()
        if base != "speaker.wave.2.fill" {
            return base
        }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    func getVolume() -> Float {
        let (dev, supportsVirtual) = activeDeviceID()
        guard dev != kAudioObjectUnknown else { return 0 }

        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)

        if supportsVirtual {
            var virtualAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(dev, &virtualAddr, 0, nil, &size, &vol) == noErr {
                return max(0, min(1, vol))
            }
        }

        // Fallback: master channel (0), then stereo channels
        for channel: UInt32 in [0, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(dev, &addr),
               AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr {
                return max(0, min(1, vol))
            }
        }
        return 0
    }

    @discardableResult
    func setVolume(_ value: Float, unmuteIfNeeded: Bool = true) -> Bool {
        let (dev, supportsVirtual) = activeDeviceID()
        guard dev != kAudioObjectUnknown else { return false }

        var clamped = Float32(max(0, min(1, value)))
        let size = UInt32(MemoryLayout<Float32>.size)

        if supportsVirtual {
            var virtualAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectSetPropertyData(dev, &virtualAddr, 0, nil, size, &clamped) == noErr {
                if unmuteIfNeeded && clamped > 0.001 && isMuted() {
                    setMuted(false)
                }
                return true
            }
        }

        // Fallback: master or stereo channels
        var wrote = false
        for channel: UInt32 in [0, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var isSettable = DarwinBoolean(false)
            if AudioObjectHasProperty(dev, &addr),
               AudioObjectIsPropertySettable(dev, &addr, &isSettable) == noErr,
               isSettable.boolValue {
                if AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &clamped) == noErr {
                    wrote = true
                    if channel == 0 { break }
                }
            }
        }
        if wrote && unmuteIfNeeded && clamped > 0.001 && isMuted() {
            setMuted(false)
        }
        return wrote
    }

    func isMuted() -> Bool {
        let (dev, _) = activeDeviceID()
        guard dev != kAudioObjectUnknown else { return false }

        for channel: UInt32 in [0, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(dev, &addr) {
                var muted: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &muted) == noErr {
                    return muted != 0
                }
            }
        }
        return getVolume() <= 0.001
    }

    @discardableResult
    func setMuted(_ mute: Bool) -> Bool {
        let (dev, _) = activeDeviceID()
        guard dev != kAudioObjectUnknown else { return false }

        var val: UInt32 = mute ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var wrote = false

        for channel: UInt32 in [0, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var isSettable = DarwinBoolean(false)
            if AudioObjectHasProperty(dev, &addr),
               AudioObjectIsPropertySettable(dev, &addr, &isSettable) == noErr,
               isSettable.boolValue {
                if AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &val) == noErr {
                    wrote = true
                    if channel == 0 { break }
                }
            }
        }
        return wrote
    }
}

// MARK: - DDC/CI Controller (Apple Silicon External Monitors)

final class DDC {
    static let shared = DDC()

    private typealias IOAVServiceCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?
    private typealias IOAVServiceReadI2CFn = @convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias IOAVServiceWriteI2CFn = @convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias CoreDisplayInfoFn = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    private var avCreate: IOAVServiceCreateWithServiceFn?
    private var avRead: IOAVServiceReadI2CFn?
    private var avWrite: IOAVServiceWriteI2CFn?
    private var displayInfoFn: CoreDisplayInfoFn?

    private let queue = DispatchQueue(label: "com.multipad.ddc", qos: .userInteractive)
    private let lock = NSLock()

    private var services: [CGDirectDisplayID: AnyObject] = [:]
    private var cachedLevels: [CGDirectDisplayID: Float] = [:]
    private var maxValues: [CGDirectDisplayID: Int] = [:]
    private var pendingTargets: [CGDirectDisplayID: Float] = [:]
    private var writeTimers: [CGDirectDisplayID: DispatchWorkItem] = [:]
    private var lastWriteTime: [CGDirectDisplayID: CFAbsoluteTime] = [:]
    private let writeInterval: CFAbsoluteTime = 0.055

    var isSupported: Bool {
        avCreate != nil && avRead != nil && avWrite != nil
    }

    var supportedDisplayCount: Int {
        lock.lock()
        let count = services.count
        lock.unlock()
        return count
    }

    private init() {
        loadSymbols()
        if isSupported {
            NSLog("[Multipad] native DDC available — external monitors enabled")
            refreshDisplays()
        }
    }

    private func loadSymbols() {
        if let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) {
            if let p = dlsym(iokit, "IOAVServiceCreateWithService") {
                avCreate = unsafeBitCast(p, to: IOAVServiceCreateWithServiceFn.self)
            }
            if let p = dlsym(iokit, "IOAVServiceReadI2C") {
                avRead = unsafeBitCast(p, to: IOAVServiceReadI2CFn.self)
            }
            if let p = dlsym(iokit, "IOAVServiceWriteI2C") {
                avWrite = unsafeBitCast(p, to: IOAVServiceWriteI2CFn.self)
            }
        }
        if let cd = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY) {
            if let p = dlsym(cd, "CoreDisplay_DisplayCreateInfoDictionary") {
                displayInfoFn = unsafeBitCast(p, to: CoreDisplayInfoFn.self)
            }
        }
    }

    func refreshDisplays() {
        guard isSupported else { return }
        queue.async { [weak self] in
            self?.discoverDisplays()
        }
    }

    private func discoverDisplays() {
        guard let avCreate = avCreate else { return }

        // 1. Collect all online external CGDirectDisplayIDs
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetOnlineDisplayList(displayCount, &displays, &displayCount)

        let externalDisplays = displays.filter { CGDisplayIsBuiltin($0) == 0 }
        if externalDisplays.isEmpty {
            lock.lock()
            services.removeAll()
            lock.unlock()
            return
        }

        // Map displayID -> IODisplayLocation string
        var displayLocations: [CGDirectDisplayID: String] = [:]
        if let infoFn = displayInfoFn {
            for id in externalDisplays {
                if let dict = infoFn(id)?.takeRetainedValue() as? [String: Any],
                   let loc = dict["IODisplayLocation"] as? String {
                    displayLocations[id] = loc
                }
            }
        }

        // 2. Collect external DCPAVServiceProxy services
        var proxies: [(path: String, service: AnyObject)] = []
        if let matching = IOServiceMatching("DCPAVServiceProxy") {
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                var entry = IOIteratorNext(iterator)
                while entry != 0 {
                    defer {
                        IOObjectRelease(entry)
                        entry = IOIteratorNext(iterator)
                    }
                    // Skip embedded/internal panel
                    if let locProp = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                       locProp == "Embedded" {
                        continue
                    }
                    var pathBuf = [CChar](repeating: 0, count: 512)
                    let pathResult = IORegistryEntryGetPath(entry, kIOServicePlane, &pathBuf)
                    let path = pathResult == KERN_SUCCESS ? String(cString: pathBuf) : ""

                    if let av = avCreate(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                        proxies.append((path: path, service: av))
                    }
                }
            }
        }

        // 3. Match displays to DCPAVServiceProxy entries
        var newServices: [CGDirectDisplayID: AnyObject] = [:]
        var usedProxyIndices = Set<Int>()

        for id in externalDisplays {
            if let dispLoc = displayLocations[id],
               let node = extractDispNode(from: dispLoc) {
                for (i, proxy) in proxies.enumerated() where !usedProxyIndices.contains(i) {
                    if proxy.path.contains(node) {
                        newServices[id] = proxy.service
                        usedProxyIndices.insert(i)
                        break
                    }
                }
            }
        }

        // Fallback matching by order for remaining unmatched external displays
        for id in externalDisplays where newServices[id] == nil {
            if let i = proxies.indices.first(where: { !usedProxyIndices.contains($0) }) {
                newServices[id] = proxies[i].service
                usedProxyIndices.insert(i)
            }
        }

        // Probe brightness for each matched display
        var verified: [CGDirectDisplayID: AnyObject] = [:]
        var newLevels: [CGDirectDisplayID: Float] = [:]
        var newMax: [CGDirectDisplayID: Int] = [:]

        for (id, svc) in newServices {
            if let (cur, mx) = readBrightnessSync(service: svc) {
                verified[id] = svc
                let maxVal = max(mx, 100)
                newMax[id] = maxVal
                newLevels[id] = max(0, min(1, Float(cur) / Float(maxVal)))
                NSLog("[Multipad] display %u DDC brightness %d/%d", id, cur, maxVal)
            } else {
                NSLog("[Multipad] DDC read failed for display %u", id)
            }
        }

        lock.lock()
        services = verified
        for (id, lvl) in newLevels { cachedLevels[id] = lvl }
        for (id, mx) in newMax { maxValues[id] = mx }
        lock.unlock()
    }

    private func extractDispNode(from path: String) -> String? {
        for part in path.split(separator: "/") {
            let s = String(part)
            if s.hasPrefix("disp") {
                return s.split(separator: "@").first.map(String.init) ?? s
            }
        }
        return nil
    }

    func supports(displayID: CGDirectDisplayID) -> Bool {
        lock.lock()
        let ok = services[displayID] != nil
        lock.unlock()
        return ok
    }

    func getBrightness(displayID: CGDirectDisplayID) -> Float? {
        lock.lock()
        let cached = cachedLevels[displayID]
        let svc = services[displayID]
        lock.unlock()
        if let c = cached { return c }
        guard let svc = svc else { return nil }
        var result: Float?
        queue.sync {
            if let (cur, mx) = self.readBrightnessSync(service: svc) {
                let maxVal = max(mx, 100)
                let norm = max(0, min(1, Float(cur) / Float(maxVal)))
                self.lock.lock()
                self.maxValues[displayID] = maxVal
                self.cachedLevels[displayID] = norm
                self.lock.unlock()
                result = norm
            }
        }
        return result
    }

    func setBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        let clamped = max(0, min(1, value))
        lock.lock()
        guard services[displayID] != nil else {
            lock.unlock()
            return false
        }
        cachedLevels[displayID] = clamped
        pendingTargets[displayID] = clamped
        let last = lastWriteTime[displayID] ?? 0
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - last

        if elapsed >= writeInterval {
            writeTimers[displayID]?.cancel()
            writeTimers[displayID] = nil
            lastWriteTime[displayID] = now
            let target = clamped
            pendingTargets[displayID] = nil
            lock.unlock()
            queue.async { [weak self] in
                self?.writeBrightnessSync(target, displayID: displayID)
            }
        } else if writeTimers[displayID] == nil {
            let delay = writeInterval - elapsed
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                self.writeTimers[displayID] = nil
                guard let target = self.pendingTargets.removeValue(forKey: displayID) else {
                    self.lock.unlock()
                    return
                }
                self.lastWriteTime[displayID] = CFAbsoluteTimeGetCurrent()
                self.lock.unlock()
                self.writeBrightnessSync(target, displayID: displayID)
            }
            writeTimers[displayID] = item
            lock.unlock()
            queue.asyncAfter(deadline: .now() + delay, execute: item)
        } else {
            lock.unlock()
        }
        return true
    }

    private func readBrightnessSync(service: AnyObject) -> (Int, Int)? {
        guard let avWrite = avWrite, let avRead = avRead else { return nil }

        // DDC/CI Get VCP Feature 0x10 (Luminance / Brightness)
        var cmd: [UInt8] = [0x82, 0x01, 0x10, 0x00]
        cmd[3] = 0x6E ^ 0x51 ^ cmd[0] ^ cmd[1] ^ cmd[2]

        for _ in 0..<2 {
            let wres = cmd.withUnsafeMutableBytes { ptr in
                avWrite(service, 0x37, 0x51, ptr.baseAddress!, UInt32(ptr.count))
            }
            if wres != KERN_SUCCESS {
                usleep(20_000)
                continue
            }
            usleep(40_000)

            var reply = [UInt8](repeating: 0, count: 12)
            let rres = reply.withUnsafeMutableBytes { ptr in
                avRead(service, 0x37, 0x00, ptr.baseAddress!, UInt32(ptr.count))
            }
            if rres == KERN_SUCCESS && reply[2] == 0x02 && reply[4] == 0x10 {
                let maxVal = (Int(reply[6]) << 8) | Int(reply[7])
                let curVal = (Int(reply[8]) << 8) | Int(reply[9])
                if maxVal > 0 {
                    return (curVal, maxVal)
                }
            }
            usleep(20_000)
        }
        return nil
    }

    private func writeBrightnessSync(_ normalized: Float, displayID: CGDirectDisplayID) {
        guard let avWrite = avWrite else { return }
        lock.lock()
        guard let svc = services[displayID] else {
            lock.unlock()
            return
        }
        let maxVal = maxValues[displayID] ?? 100
        lock.unlock()

        let raw = Int(round(normalized * Float(maxVal)))
        let hi = UInt8((raw >> 8) & 0xFF)
        let lo = UInt8(raw & 0xFF)

        var cmd: [UInt8] = [0x84, 0x03, 0x10, hi, lo, 0x00]
        cmd[5] = 0x6E ^ 0x51 ^ cmd[0] ^ cmd[1] ^ cmd[2] ^ cmd[3] ^ cmd[4]

        // Write twice with short gap for DDC reliability across monitors
        for i in 0..<2 {
            _ = cmd.withUnsafeMutableBytes { ptr in
                avWrite(svc, 0x37, 0x51, ptr.baseAddress!, UInt32(ptr.count))
            }
            if i == 0 { usleep(10_000) }
        }
    }
}

// MARK: - BrightnessController (DisplayServices + DDC)

final class BrightnessController {
    static let shared = BrightnessController()

    /// Safe minimum brightness floor for built-in displays so the screen never goes completely black
    static let minBuiltinBrightness: Float = 0.06

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private var dsGet: GetBrightnessFn?
    private var dsSet: SetBrightnessFn?

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
            if let p = dlsym(handle, "DisplayServicesGetBrightness") {
                dsGet = unsafeBitCast(p, to: GetBrightnessFn.self)
            }
            if let p = dlsym(handle, "DisplayServicesSetBrightness") {
                dsSet = unsafeBitCast(p, to: SetBrightnessFn.self)
            }
        }
    }

    func minimumBrightness(for displayID: CGDirectDisplayID) -> Float {
        CGDisplayIsBuiltin(displayID) != 0 ? Self.minBuiltinBrightness : 0.05
    }

    /// Returns the display currently under the mouse cursor
    func displayUnderCursor() -> (id: CGDirectDisplayID, name: String, isBuiltin: Bool) {
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            if screen.frame.contains(mouse) {
                if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                    let id = CGDirectDisplayID(num.uint32Value)
                    let builtin = CGDisplayIsBuiltin(id) != 0
                    let name = screen.localizedName.isEmpty
                        ? (builtin ? L10n.builtInDisplay : L10n.externalDisplay)
                        : screen.localizedName
                    return (id, name, builtin)
                }
            }
        }
        let mainID = CGMainDisplayID()
        let builtin = CGDisplayIsBuiltin(mainID) != 0
        return (mainID, builtin ? L10n.builtInDisplay : L10n.externalDisplay, builtin)
    }

    func getBrightness(for displayID: CGDirectDisplayID? = nil) -> Float? {
        let id = displayID ?? displayUnderCursor().id
        if CGDisplayIsBuiltin(id) != 0 {
            guard let fn = dsGet else { return nil }
            var val: Float = 0
            if fn(id, &val) == 0 {
                return max(Self.minBuiltinBrightness, min(1, val))
            }
            return nil
        } else {
            return DDC.shared.getBrightness(displayID: id)
        }
    }

    @discardableResult
    func setBrightness(_ value: Float, for displayID: CGDirectDisplayID? = nil) -> Bool {
        let id = displayID ?? displayUnderCursor().id
        let floorVal = minimumBrightness(for: id)
        let clamped = max(floorVal, min(1, value))
        if CGDisplayIsBuiltin(id) != 0 {
            guard let fn = dsSet else { return false }
            return fn(id, clamped) == 0
        } else {
            return DDC.shared.setBrightness(clamped, displayID: id)
        }
    }
}

// MARK: - KeyboardBacklight (CoreBrightness via Direct IMP Dispatch)

final class KeyboardBacklight {
    static let shared = KeyboardBacklight()

    private typealias GetBrightnessIMP = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetBrightnessIMP = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias SetBrightnessFadeIMP = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool
    private typealias EnableAutoIMP = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool
    private typealias CopyIDsIMP = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?

    private var client: NSObject?
    private var getIMP: GetBrightnessIMP?
    private var setIMP: SetBrightnessIMP?
    private var setFadeIMP: SetBrightnessFadeIMP?
    private var enableAutoIMP: EnableAutoIMP?
    private var copyIDsIMP: CopyIDsIMP?

    private let selGet = NSSelectorFromString("brightnessForKeyboard:")
    private let selSet = NSSelectorFromString("setBrightness:forKeyboard:")
    private let selSetFade = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
    private let selEnableAuto = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
    private let selCopyIDs = NSSelectorFromString("copyKeyboardBacklightIDs")

    private var keyboardID: UInt64 = 1
    private var cachedLevel: Float = 0

    var isAvailable: Bool {
        client != nil && (setIMP != nil || setFadeIMP != nil)
    }

    private init() {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            return
        }
        let instance = cls.init()
        client = instance

        if instance.responds(to: selGet),
           let imp = class_getMethodImplementation(cls, selGet) {
            getIMP = unsafeBitCast(imp, to: GetBrightnessIMP.self)
        }
        if instance.responds(to: selSet),
           let imp = class_getMethodImplementation(cls, selSet) {
            setIMP = unsafeBitCast(imp, to: SetBrightnessIMP.self)
        }
        if instance.responds(to: selSetFade),
           let imp = class_getMethodImplementation(cls, selSetFade) {
            setFadeIMP = unsafeBitCast(imp, to: SetBrightnessFadeIMP.self)
        }
        if instance.responds(to: selEnableAuto),
           let imp = class_getMethodImplementation(cls, selEnableAuto) {
            enableAutoIMP = unsafeBitCast(imp, to: EnableAutoIMP.self)
        }
        if instance.responds(to: selCopyIDs),
           let imp = class_getMethodImplementation(cls, selCopyIDs) {
            copyIDsIMP = unsafeBitCast(imp, to: CopyIDsIMP.self)
        }

        resolveKeyboardID()
        if isAvailable {
            NSLog("[Multipad] keyboard backlight control available (keyboardID=%llu)", keyboardID)
        }
    }

    private func resolveKeyboardID() {
        guard let c = client, let fn = copyIDsIMP else { return }
        if let raw = fn(c, selCopyIDs)?.takeRetainedValue() as? [NSNumber],
           let first = raw.first {
            keyboardID = first.uint64Value
        } else {
            keyboardID = 1
        }
    }

    func getBrightness() -> Float {
        guard let c = client, let fn = getIMP else { return cachedLevel }
        var val = fn(c, selGet, keyboardID)
        if val.isNaN || val < 0 {
            resolveKeyboardID()
            val = fn(c, selGet, keyboardID)
        }
        if val.isNaN || val < 0 {
            return cachedLevel
        }
        let clamped = max(0, min(1, val))
        cachedLevel = clamped
        return clamped
    }

    func disableAutoBrightnessForManualControl() {
        guard let c = client, let autoFn = enableAutoIMP else { return }
        _ = autoFn(c, selEnableAuto, false, keyboardID)
    }

    @discardableResult
    func setBrightness(_ value: Float) -> Bool {
        guard let c = client else { return false }
        let clamped: Float = value <= 0.005 ? 0.0 : (value >= 0.995 ? 1.0 : value)
        cachedLevel = clamped

        if let fadeFn = setFadeIMP {
            if fadeFn(c, selSetFade, clamped, 0, true, keyboardID) {
                return true
            }
        }
        if let setFn = setIMP {
            if setFn(c, selSet, clamped, keyboardID) {
                return true
            }
            // Retry once after re-resolving keyboard ID
            resolveKeyboardID()
            return setFn(c, selSet, clamped, keyboardID)
        }
        return false
    }
}
