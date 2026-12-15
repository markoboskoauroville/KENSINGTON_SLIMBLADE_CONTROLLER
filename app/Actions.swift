import AppKit
import CoreGraphics

let magic: Int64 = 0x534C4D42   // "SLMB": marks the events this app posts so its own tap lets them through

enum Actions {
    static func key(_ code: Int, _ flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: magic)
            e.post(tap: .cghidEventTap)
        }
    }

    static func media(_ k: Int) {
        for down in [true, false] {
            let f = down ? 0xa00 : 0xb00
            if let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(f)),
                                          timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (k << 16) | f, data2: -1) {
                e.cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }

    static func middle(down: Bool, at p: CGPoint) {
        guard let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: down ? .otherMouseDown : .otherMouseUp,
                              mouseCursorPosition: p, mouseButton: .center) else { return }
        e.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        e.setIntegerValueField(.eventSourceUserData, value: magic)
        e.post(tap: .cghidEventTap)
    }

    static func open(_ path: String, _ args: [String] = []) {
        let u = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return }
        let c = NSWorkspace.OpenConfiguration(); c.arguments = args
        NSWorkspace.shared.openApplication(at: u, configuration: c, completionHandler: nil)
    }

    /// Runs an action once (the press). Middle click is handled by the tap (down and up), see Controller.
    static func run(_ a: ButtonAction) {
        let mc = "/System/Applications/Mission Control.app"
        switch a.kind {
        case .none: break
        case .prevDesktop: if let k = Spaces.key(Spaces.left) { key(k.code, k.flags) }
        case .nextDesktop: if let k = Spaces.key(Spaces.right) { key(k.code, k.flags) }
        case .missionControl: open(mc)
        // Mission Control's own arguments: no keyboard shortcut needed (Marko's F11 and Ctrl+Down are switched off)
        case .showDesktop: open(mc, ["1"])
        case .appExpose: open(mc, ["2"])
        case .launchpad:
            if FileManager.default.fileExists(atPath: "/System/Applications/Launchpad.app") { open("/System/Applications/Launchpad.app") }
            else { open("/System/Applications/Apps.app") }
        case .back: key(33, .maskCommand)
        case .forward: key(30, .maskCommand)
        case .middleClick:
            let p = CGEvent(source: nil)?.location ?? .zero
            middle(down: true, at: p); middle(down: false, at: p)
        case .shortcut: key(a.keyCode, CGEventFlags(rawValue: a.flags))
        case .openApp: open(a.appPath)
        case .playPause: media(16)
        }
    }
}
