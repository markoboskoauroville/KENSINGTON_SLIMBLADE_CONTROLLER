import AppKit
import CoreGraphics

private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    Controller.shared.handle(type, event) ? nil : Unmanaged.passUnretained(event)
}

/// The CGEventTap: sees every mouse button, swallows the mapped ones and runs their action.
final class Controller {
    static let shared = Controller()
    var tap: CFMachPort?
    private var source: CFRunLoopSource?
    var learning: Int?
    private var swallowed: [Int: ButtonAction] = [:]   // raw button -> action, while it is held

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
                                    .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: tapCallback, userInfo: nil) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private func deviceOK() -> Bool {
        let m = Model.shared
        guard m.s.onlyKensington, HIDWatch.shared.opened else { return true }
        guard HIDWatch.shared.connected > 0 else { return false }
        if HIDWatch.shared.recentPress() { return true }
        // the HID report may arrive a moment after the CGEvent: give the run loop 30 ms to deliver it
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.03))
        return HIDWatch.shared.recentPress()
    }

    /// true = swallow the event
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == magic { return false }
        let btn: Int
        let down: Bool, up: Bool
        switch type {
        case .leftMouseDown: btn = 0; down = true; up = false
        case .leftMouseUp: btn = 0; down = false; up = true
        case .leftMouseDragged: btn = 0; down = false; up = false
        case .rightMouseDown: btn = 1; down = true; up = false
        case .rightMouseUp: btn = 1; down = false; up = true
        case .rightMouseDragged: btn = 1; down = false; up = false
        case .otherMouseDown: btn = Int(event.getIntegerValueField(.mouseEventButtonNumber)); down = true; up = false
        case .otherMouseUp: btn = Int(event.getIntegerValueField(.mouseEventButtonNumber)); down = false; up = true
        default: btn = Int(event.getIntegerValueField(.mouseEventButtonNumber)); down = false; up = false
        }
        let m = Model.shared

        if let slot = learning {
            if down {
                _ = slot
                let kens = deviceSeen()
                swallowed[btn] = ButtonAction()
                m.lastPress = "raw button \(btn) learned"
                m.learned(raw: btn, kensington: kens)
            } else if up {
                swallowed[btn] = nil
            }
            return true      // every press is eaten while learning, so it clicks nothing
        }

        if down {
            let k = deviceSeen()
            m.lastPress = "raw button \(btn), " + (HIDWatch.shared.opened ? (k ? "from the Kensington" : "not from a Kensington") : "device unknown")
            guard m.s.enabled, let slot = m.s.slots.first(where: { $0.raw == btn }), slot.action.kind != .none else { return false }
            guard deviceOK() else { return false }
            swallowed[btn] = slot.action
            if slot.action.kind == .middleClick { Actions.middle(down: true, at: event.location) }
            else { Actions.run(slot.action) }
            return true
        }
        if let a = swallowed[btn] {
            if up {
                swallowed[btn] = nil
                if a.kind == .middleClick { Actions.middle(down: false, at: event.location) }
            }
            return true
        }
        return false
    }

    private func deviceSeen() -> Bool {
        guard HIDWatch.shared.opened else { return false }
        if HIDWatch.shared.recentPress() { return true }
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.03))
        return HIDWatch.shared.recentPress()
    }
}
