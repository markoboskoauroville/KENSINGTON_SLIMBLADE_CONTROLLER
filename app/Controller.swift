import AppKit
import CoreGraphics

/// The event taps: they see the mouse buttons, swallow the mapped ones and have their action run on the main thread.
/// v2 (15.12.2026, MANTRA_MANIFEST modules/input-taps.md): own threads (TapGuard), nothing in the callback that can wait.
/// v1 ran a nested run loop of 30 ms on the main thread inside the callback: every click of the Mac waited for it.
final class Controller {
    static let shared = Controller()
    /// how long a press may wait for the trackball's own report before it is given back (another mouse made it)
    static let deviceWait = 0.02

    private enum Held {
        case learn                       // eaten while learning
        case action(ButtonAction)        // ours
        case pending(ButtonAction, [CGEvent])   // whose press is it: the trackball's report has not come yet
        case pass                        // given back: its drags and its release go through
    }
    private struct Plan { var enabled = false, onlyKensington = true, learning: Int?, actions: [Int: ButtonAction] = [:] }
    private let lock = NSLock()
    private var plan = Plan()
    private var held: [Int: Held] = [:]
    private let order = DispatchQueue(label: "slimblade.pending", qos: .userInteractive)

    // buttons 2 and up always; left and right only while one of them has a job or is being learned: until then his ordinary
    // clicks do not pass through this app at all
    private lazy var others = make("slimblade buttons", [.otherMouseDown, .otherMouseUp, .otherMouseDragged])
    private lazy var clicks = make("slimblade clicks", [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged])
    private func make(_ name: String, _ types: [CGEventType]) -> TapGuard {
        TapGuard(name, types: types, log: { NSLog("[slimblade] %@", $0) }, onGap: { [weak self] in self?.forget() }) { [weak self] type, e in
            self?.handle(type, e) ?? false
        }
    }

    var running: Bool { others.made }
    /// nil = not learning. Main thread.
    var learning: Int? { didSet { publish() } }

    /// main thread; again every 1.5 s until Accessibility is given
    func start() {
        guard !running, AXIsProcessTrusted(), others.start() else { return }
        _ = clicks.start()
        publish()
    }
    /// main thread: what the taps decide from, whenever the settings or the learning change
    func publish() {
        let s = Model.shared.s
        var a: [Int: ButtonAction] = [:]
        // the left click always clicks: an action on it would leave the Mac without a click
        for slot in s.slots where slot.action.kind != .none && slot.raw != 0 && a[slot.raw] == nil { a[slot.raw] = slot.action }
        lock.lock(); plan = Plan(enabled: s.enabled, onlyKensington: s.onlyKensington, learning: learning, actions: a); lock.unlock()
        guard running else { return }
        others.enable(learning != nil || (s.enabled && a.keys.contains { $0 > 1 }))
        clicks.enable(learning != nil || (s.enabled && a[1] != nil))
    }
    private func forget() { lock.lock(); held.removeAll(); lock.unlock() }

    /// On a tap's thread. true = swallowed.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == magic { return false }
        let btn: Int, down: Bool, up: Bool
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: down = true; up = false
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: down = false; up = true
        default: down = false; up = false
        }
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged: btn = 0
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: btn = 1
        default: btn = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        }
        let hid = HIDWatch.shared.look()
        let at = event.location
        lock.lock(); defer { lock.unlock() }

        if down {
            if let slot = plan.learning {
                // the left click works while the others are learned, so CANCEL can be clicked
                if btn == 0 && slot != 0 { return false }
                held[btn] = .learn
                DispatchQueue.main.asyncAfter(deadline: .now() + Controller.deviceWait) { self.learned(btn) }
                return true
            }
            guard plan.enabled, let a = plan.actions[btn] else { note(btn, hid); return false }
            if !plan.onlyKensington || !hid.opened || hid.recent { take(btn, a, at); note(btn, hid); return true }
            guard hid.connected, let copy = event.copy() else { note(btn, hid); return false }
            // the trackball's report may arrive a moment after the click: this one press waits, nothing else does
            held[btn] = .pending(a, [copy])
            order.asyncAfter(deadline: .now() + Controller.deviceWait) { self.decide(btn) }
            return true
        }
        switch held[btn] {
        case nil: return false
        case .learn?:
            if up { held[btn] = nil }
            return true
        case .action(let a)?:
            if up { held[btn] = nil; if a.kind == .middleClick { Actions.middle(down: false, at: at) } }
            return true
        case .pending(let a, let events)?:
            if let c = event.copy() { held[btn] = .pending(a, events + [c]) }
            return true
        case .pass?:
            if up { held[btn] = nil }
            return false
        }
    }

    /// with the lock held: the press is ours
    private func take(_ btn: Int, _ a: ButtonAction, _ at: CGPoint) {
        held[btn] = .action(a)
        if a.kind == .middleClick { Actions.middle(down: true, at: at) }
        else { DispatchQueue.main.async { Actions.run(a) } }
    }

    /// 20 ms later: the trackball said it pressed, or the press belongs to another mouse and is given back, in order
    private func decide(_ btn: Int) {
        let hid = HIDWatch.shared.look()
        lock.lock(); defer { lock.unlock() }
        guard case .pending(let a, let events)? = held[btn] else { return }
        let released = events.contains { $0.type == .otherMouseUp || $0.type == .rightMouseUp }
        if hid.recent {
            if released {
                held[btn] = nil
                DispatchQueue.main.async { Actions.run(a) }          // middle click: down and up at once
            } else { take(btn, a, events[0].location) }
        } else {
            held[btn] = released ? nil : .pass
            for e in events { e.setIntegerValueField(.eventSourceUserData, value: magic); e.post(tap: .cgSessionEventTap) }
        }
        note(btn, hid)
    }

    private func learned(_ btn: Int) {
        let hid = HIDWatch.shared.look()
        Model.shared.lastPress = Controller.words(btn, hid)
        guard learning != nil else { return }
        Model.shared.learned(raw: btn, kensington: hid.recent)
    }
    private func note(_ btn: Int, _ hid: HIDWatch.Look) {
        DispatchQueue.main.async { Model.shared.lastPress = Controller.words(btn, hid) }
    }
    static func words(_ btn: Int, _ hid: HIDWatch.Look) -> String {
        "raw button \(btn), " + (hid.opened ? (hid.recent ? "from the Kensington" : "not from a Kensington") : "device unknown")
    }
}
