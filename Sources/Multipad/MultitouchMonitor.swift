import Foundation
import AppKit
import IOKit

// MARK: - MultitouchSupport C Structs

struct MTPoint {
    var x: Float
    var y: Float
}

struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32        // 3 = makeTouch, 4 = touching, 5 = breakTouch
    var fingerID: Int32
    var handID: Int32
    var normalized: MTVector // position.x: 0 (left)..1 (right), position.y: 0 (bottom)..1 (top)
    var size: Float
    var pressure: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var unknown1: Int32
    var unknown2: Int32
    var density: Float

    var isTouching: Bool {
        state == 3 || state == 4
    }
}

// MARK: - MultitouchMonitor

final class MultitouchMonitor {
    static let shared = MultitouchMonitor()

    private typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias MTContactCallbackFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias MTRegisterCallbackFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallbackFn) -> Void
    private typealias MTDeviceStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias MTDeviceStopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private var fnCreateList: MTDeviceCreateListFn?
    private var fnRegister: MTRegisterCallbackFn?
    private var fnStart: MTDeviceStartFn?
    private var fnStop: MTDeviceStopFn?

    private let lock = NSLock()
    private var activeDevices: [UnsafeMutableRawPointer] = []
    private var notifyPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var isSleeping = false
    private var pendingRestart: DispatchWorkItem?
    private var isRunning = false

    var onFrame: ((UnsafeBufferPointer<MTTouch>, Double) -> Void)?

    private init() {
        loadFramework()
        setupSleepWakeObservers()
    }

    private func loadFramework() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY) else {
            NSLog("[Multipad] MultitouchSupport framework unavailable")
            return
        }
        if let p = dlsym(handle, "MTDeviceCreateList") {
            fnCreateList = unsafeBitCast(p, to: MTDeviceCreateListFn.self)
        }
        if let p = dlsym(handle, "MTRegisterContactFrameCallback") {
            fnRegister = unsafeBitCast(p, to: MTRegisterCallbackFn.self)
        }
        if let p = dlsym(handle, "MTDeviceStart") {
            fnStart = unsafeBitCast(p, to: MTDeviceStartFn.self)
        }
        if let p = dlsym(handle, "MTDeviceStop") {
            fnStop = unsafeBitCast(p, to: MTDeviceStopFn.self)
        }
    }

    func start() {
        lock.lock()
        let already = isRunning
        isRunning = true
        lock.unlock()
        if !already {
            setupHotPlugMonitor()
        }
        attachAllDevices()
    }

    func stop() {
        lock.lock()
        isRunning = false
        pendingRestart?.cancel()
        pendingRestart = nil
        lock.unlock()
        detachAllDevices()
        teardownHotPlugMonitor()
    }

    func restartDevices(delay: TimeInterval = 0.35) {
        lock.lock()
        guard isRunning && !isSleeping else {
            lock.unlock()
            return
        }
        pendingRestart?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            let shouldRun = self.isRunning && !self.isSleeping
            self.pendingRestart = nil
            self.lock.unlock()
            guard shouldRun else { return }
            self.detachAllDevices()
            self.attachAllDevices()
        }
        pendingRestart = item
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func attachAllDevices() {
        guard let createList = fnCreateList, let register = fnRegister, let start = fnStart else {
            NSLog("[Multipad] MTDeviceCreateList unavailable")
            return
        }
        detachAllDevices()

        guard let cfArray = createList()?.takeRetainedValue() else {
            return
        }
        let count = CFArrayGetCount(cfArray)
        var attached: [UnsafeMutableRawPointer] = []

        for i in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfArray, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: rawPtr)
            // Retain the CF/MTDevice object while monitored
            _ = Unmanaged<AnyObject>.fromOpaque(dev).retain()
            register(dev, mtContactCallback)
            start(dev, 0)
            attached.append(dev)
        }

        lock.lock()
        activeDevices = attached
        lock.unlock()
        NSLog("[Multipad] monitoring %d multitouch device(s)", attached.count)
    }

    private func detachAllDevices() {
        lock.lock()
        let devices = activeDevices
        activeDevices.removeAll()
        lock.unlock()

        for dev in devices {
            fnStop?(dev)
            Unmanaged<AnyObject>.fromOpaque(dev).release()
        }
    }

    fileprivate func handleFrame(touchesPtr: UnsafeMutablePointer<MTTouch>?, count: Int32, timestamp: Double) {
        guard let handler = onFrame else { return }
        let n = max(0, Int(count))
        let buffer = UnsafeBufferPointer(start: touchesPtr, count: n)
        handler(buffer, timestamp)
    }

    // MARK: - Sleep / Wake Resilience

    private func setupSleepWakeObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.lock.lock()
            self.isSleeping = true
            self.pendingRestart?.cancel()
            self.pendingRestart = nil
            self.lock.unlock()
            self.detachAllDevices()
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.lock.lock()
            self.isSleeping = false
            self.lock.unlock()
            // Wait briefly for HID/Bluetooth Magic Trackpads to re-enumerate cleanly
            self.restartDevices(delay: 1.0)
        }
    }

    // MARK: - Hot-Plug Monitor (Magic Trackpad connect/disconnect)

    private func setupHotPlugMonitor() {
        guard notifyPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        for notifType in [kIOMatchedNotification, kIOTerminatedNotification] {
            guard let matching = IOServiceMatching("AppleMultitouchDevice") else { continue }
            var iter: io_iterator_t = 0
            let kr = IOServiceAddMatchingNotification(
                port,
                notifType,
                matching,
                ioKitDeviceCallback,
                selfPtr,
                &iter
            )
            if kr == KERN_SUCCESS {
                // Drain initial iterator to arm notifications
                drainIterator(iter)
                iterators.append(iter)
            }
        }
    }

    private func teardownHotPlugMonitor() {
        for iter in iterators {
            IOObjectRelease(iter)
        }
        iterators.removeAll()
        if let port = notifyPort {
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
    }
}

private func drainIterator(_ iterator: io_iterator_t) {
    var obj = IOIteratorNext(iterator)
    while obj != 0 {
        IOObjectRelease(obj)
        obj = IOIteratorNext(iterator)
    }
}

private func ioKitDeviceCallback(refcon: UnsafeMutableRawPointer?, iterator: io_iterator_t) {
    drainIterator(iterator)
    guard let refcon = refcon else { return }
    let monitor = Unmanaged<MultitouchMonitor>.fromOpaque(refcon).takeUnretainedValue()
    monitor.restartDevices(delay: 0.45)
}

private func mtContactCallback(
    device: UnsafeMutableRawPointer?,
    touches: UnsafeMutableRawPointer?,
    numTouches: Int32,
    timestamp: Double,
    frame: Int32
) -> Int32 {
    let typed = touches?.assumingMemoryBound(to: MTTouch.self)
    MultitouchMonitor.shared.handleFrame(touchesPtr: typed, count: numTouches, timestamp: timestamp)
    return 0
}
