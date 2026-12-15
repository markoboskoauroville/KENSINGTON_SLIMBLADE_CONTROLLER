import Foundation
import IOKit
import IOKit.hid

/// Watches Kensington devices (vendor 0x047D) with IOHIDManager: is one connected, and did one of its buttons just go down.
/// CGEvents carry no device, so this is how the app tells the trackball from another mouse.
/// v2: on its own thread, so a press is known at once even while the main thread is busy; read through look() from any thread.
final class HIDWatch {
    static let shared = HIDWatch()
    struct Look { let opened: Bool, connected: Bool, recent: Bool }
    private let lock = NSLock()
    private var manager: IOHIDManager?
    private var devices = Set<UnsafeMutableRawPointer>()
    private var isOpen = false, pressedAt = -10.0, started = false
    var onChange: (() -> Void)?

    var opened: Bool { lock.lock(); defer { lock.unlock() }; return isOpen }
    var connected: Int { lock.lock(); defer { lock.unlock() }; return devices.count }
    /// recent: one of the trackball's own buttons went down within the last 0.4 s
    func look() -> Look {
        lock.lock(); defer { lock.unlock() }
        return Look(opened: isOpen, connected: !devices.isEmpty, recent: TapGuard.clock() - pressedAt < 0.4)
    }

    /// safe to call again: without Input Monitoring the manager does not open, and it is tried again once that is given
    func start() {
        lock.lock(); let go = !started && !isOpen; if go { started = true }; lock.unlock()
        guard go else { return }
        let t = Thread { self.run() }
        t.name = "slimblade hid"; t.qualityOfService = .userInteractive; t.start()
    }

    private func run() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, ["VendorID": 0x047D] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(m, { _, _, _, device in
            HIDWatch.shared.device(Unmanaged.passUnretained(device).toOpaque(), true)
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { _, _, _, device in
            HIDWatch.shared.device(Unmanaged.passUnretained(device).toOpaque(), false)
        }, nil)
        IOHIDManagerRegisterInputValueCallback(m, { _, _, _, value in
            if IOHIDElementGetUsagePage(IOHIDValueGetElement(value)) == 9, IOHIDValueGetIntegerValue(value) != 0 { HIDWatch.shared.press() }
        }, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        let ok = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        lock.lock(); isOpen = ok; manager = m; lock.unlock()
        changed()
        guard ok else {
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            lock.lock(); started = false; devices.removeAll(); manager = nil; lock.unlock()
            return
        }
        CFRunLoopRun()
    }
    private func device(_ d: UnsafeMutableRawPointer, _ here: Bool) {
        lock.lock(); if here { devices.insert(d) } else { devices.remove(d) }; lock.unlock()
        changed()
    }
    private func press() { lock.lock(); pressedAt = TapGuard.clock(); lock.unlock() }
    private func changed() { DispatchQueue.main.async { self.onChange?() } }
}
