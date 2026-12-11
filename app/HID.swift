import Foundation
import IOKit
import IOKit.hid

/// Watches Kensington devices (vendor 0x047D) with IOHIDManager: is one connected, and did one of its buttons just go down.
/// CGEvents carry no device, so this is how the app tells the trackball from another mouse.
final class HIDWatch {
    static let shared = HIDWatch()
    private var manager: IOHIDManager?
    private var devices = Set<UnsafeMutableRawPointer>()
    private(set) var opened = false
    var connected: Int { devices.count }
    private(set) var lastPress = Date.distantPast
    private(set) var lastUsage = 0
    var onChange: (() -> Void)?

    func recentPress(within s: Double = 0.4) -> Bool { Date().timeIntervalSince(lastPress) < s }

    func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, ["VendorID": 0x047D] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(m, { _, _, _, device in
            HIDWatch.shared.devices.insert(Unmanaged.passUnretained(device).toOpaque())
            HIDWatch.shared.onChange?()
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { _, _, _, device in
            HIDWatch.shared.devices.remove(Unmanaged.passUnretained(device).toOpaque())
            HIDWatch.shared.onChange?()
        }, nil)
        IOHIDManagerRegisterInputValueCallback(m, { _, _, _, value in
            let el = IOHIDValueGetElement(value)
            if IOHIDElementGetUsagePage(el) == 9, IOHIDValueGetIntegerValue(value) != 0 {
                HIDWatch.shared.lastPress = Date()
                HIDWatch.shared.lastUsage = Int(IOHIDElementGetUsage(el))
            }
        }, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        opened = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        manager = m
        onChange?()
    }
}
