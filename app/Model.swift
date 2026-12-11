import AppKit
import ServiceManagement

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case none, prevDesktop, nextDesktop, missionControl, appExpose, showDesktop, launchpad
    case back, forward, middleClick, shortcut, openApp, playPause
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "None (pass through)"
        case .prevDesktop: return "Previous desktop (Space)"
        case .nextDesktop: return "Next desktop (Space)"
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .showDesktop: return "Show Desktop"
        case .launchpad: return "Launchpad"
        case .back: return "Back"
        case .forward: return "Forward"
        case .middleClick: return "Middle click"
        case .shortcut: return "Keyboard shortcut (recorded)"
        case .openApp: return "Open an app"
        case .playPause: return "Play / Pause media"
        }
    }
}

struct ButtonAction: Codable, Equatable {
    var kind: ActionKind = .none
    var keyCode: Int = 0
    var flags: UInt64 = 0
    var shortcutLabel: String = ""
    var appPath: String = ""
}

struct ButtonSlot: Codable, Equatable {
    var raw: Int
    var action: ButtonAction
}

struct Config: Codable, Equatable {
    var enabled = true
    var onlyKensington = true
    var learned = false
    var slots: [ButtonSlot] = Config.defaultSlots

    // Raw macOS button numbers (0 left, 1 right, 2 middle, 3 and up the others). A GUESS from the usual HID order of the
    // SlimBlade Pro (lower-left = left click, lower-right = right click, the two upper ones the next numbers); the real
    // numbers come from LEARN. Marko's numbering is clockwise from the left: 1 lower-left, 2 upper-left, 3 upper-right, 4 lower-right.
    static var defaultSlots: [ButtonSlot] {
        [ButtonSlot(raw: 0, action: ButtonAction()),
         ButtonSlot(raw: 2, action: ButtonAction(kind: .prevDesktop)),
         ButtonSlot(raw: 3, action: ButtonAction(kind: .nextDesktop)),
         ButtonSlot(raw: 1, action: ButtonAction())]
    }
}

let buttonNames = ["Button 1 · lower-left", "Button 2 · upper-left", "Button 3 · upper-right", "Button 4 · lower-right"]
let buttonShort = ["lower-left", "upper-left", "upper-right", "lower-right"]

final class Model: ObservableObject {
    static let shared = Model()

    @Published var s: Config { didSet { if s != oldValue { save() } } }
    @Published var accessibility = false
    @Published var inputMonitoring = false
    @Published var tapRunning = false
    @Published var kensingtonConnected = false
    @Published var hidOpen = false
    @Published var spacesProblem: String? = nil
    @Published var learningSlot: Int? = nil
    @Published var learnAll = false
    @Published var recordingSlot: Int? = nil
    @Published var message = ""
    @Published var lastPress = "no button pressed yet"
    @Published var loginEnabled = false

    static var file: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Slimblade Controller")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("config.json")
    }

    init() {
        if let data = try? Data(contentsOf: Model.file), let c = try? JSONDecoder().decode(Config.self, from: data), c.slots.count == 4 {
            s = c
        } else {
            s = Config()
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }

    func save() {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? e.encode(s) { try? data.write(to: Model.file, options: .atomic) }
    }

    func resetDefaults() {
        let keep = s.enabled
        s = Config(); s.enabled = keep
        message = "Back to the defaults. The raw button numbers are a guess until you press Learn."
    }

    func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { message = "Launch at login: \(error.localizedDescription)" }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }

    // MARK: status

    func refreshStatus() {
        accessibility = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        tapRunning = Controller.shared.tap != nil
        kensingtonConnected = HIDWatch.shared.connected > 0
        hidOpen = HIDWatch.shared.opened
        spacesProblem = Model.checkSpacesShortcuts()
    }

    var statusLine: String {
        if !accessibility { return "Accessibility is off: the buttons cannot be taken over yet." }
        if !tapRunning { return "Waiting for the mouse tap to start (Input Monitoring may be needed)." }
        if !s.enabled { return "Switched off: every button works as it did." }
        return kensingtonConnected ? "Running. Kensington trackball found." : "Running. No Kensington trackball connected right now."
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        _ = CGRequestListenEventAccess()
    }

    /// Reads com.apple.symbolichotkeys: 79 = Move left a space, 81 = Move right a space (default Ctrl+Left / Ctrl+Right).
    static func checkSpacesShortcuts() -> String? {
        guard let d = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any] else { return nil }
        var bad: [String] = []
        for (id, name, key) in [("79", "Move left a space", 123), ("81", "Move right a space", 124)] {
            guard let e = d[id] as? [String: Any] else { continue }
            if let en = e["enabled"] as? NSNumber, !en.boolValue { bad.append("\"\(name)\" is switched off"); continue }
            if let v = e["value"] as? [String: Any], let p = v["parameters"] as? [Any], p.count > 1,
               let code = (p[1] as? NSNumber)?.intValue, code != key {
                bad.append("\"\(name)\" is set to other keys than Ctrl + arrow")
            }
        }
        return bad.isEmpty ? nil : bad.joined(separator: "; ") + ". Switch it on, with Ctrl + Left / Ctrl + Right, in System Settings > Keyboard > Keyboard Shortcuts > Mission Control."
    }

    // MARK: learn

    func startLearn(_ slot: Int, all: Bool = false) {
        guard Controller.shared.tap != nil else { message = "Learn needs the mouse tap: switch Accessibility and Input Monitoring on first (status above)."; return }
        recordingSlot = nil
        learningSlot = slot; learnAll = all
        message = "Press the physical button you call \(slot + 1) (\(buttonShort[slot])) on the trackball. Learning stops after 20 seconds."
        Controller.shared.learning = slot
        let me = slot
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if self?.learningSlot == me, Controller.shared.learning == me { self?.cancelLearn(why: "Learning timed out.") }
        }
    }

    func cancelLearn(why: String = "Learning cancelled.") {
        Controller.shared.learning = nil; learningSlot = nil; learnAll = false; message = why
    }

    func learned(raw: Int, kensington: Bool) {
        guard let slot = learningSlot else { return }
        if let other = s.slots.firstIndex(where: { $0.raw == raw }), other != slot {
            message = "Raw button \(raw) is already button \(other + 1). Press the physical button you call \(slot + 1) (\(buttonShort[slot]))."
            return
        }
        s.slots[slot].raw = raw
        s.learned = true
        let who = HIDWatch.shared.opened ? (kensington ? " (the Kensington trackball confirmed)" : " (no Kensington press seen: another mouse?)") : ""
        let all = learnAll
        Controller.shared.learning = nil; learningSlot = nil
        if all && slot < 3 {
            message = "Button \(slot + 1) = raw \(raw)\(who). Next."
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.startLearn(slot + 1, all: true) }
        } else {
            learnAll = false
            message = "Button \(slot + 1) (\(buttonShort[slot])) = raw mouse button \(raw)\(who)."
        }
    }

    // MARK: shortcut recording

    private var monitor: Any?
    func startRecording(_ slot: Int) {
        cancelLearn(why: "")
        recordingSlot = slot
        message = "Press the key combination now (Esc cancels)."
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self = self, let slot = self.recordingSlot else { return e }
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 && mods.isEmpty { self.stopRecording(); self.message = "Recording cancelled."; return nil }
            var a = self.s.slots[slot].action
            a.kind = .shortcut; a.keyCode = Int(e.keyCode); a.flags = UInt64(mods.rawValue)
            a.shortcutLabel = Model.label(mods, e)
            self.s.slots[slot].action = a
            self.stopRecording(); self.message = "Recorded \(a.shortcutLabel) for button \(slot + 1)."
            return nil
        }
    }
    func stopRecording() {
        recordingSlot = nil
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }

    static func label(_ mods: NSEvent.ModifierFlags, _ e: NSEvent) -> String {
        var t = ""
        if mods.contains(.control) { t += "⌃" }
        if mods.contains(.option) { t += "⌥" }
        if mods.contains(.shift) { t += "⇧" }
        if mods.contains(.command) { t += "⌘" }
        let names: [UInt16: String] = [123: "←", 124: "→", 125: "↓", 126: "↑", 49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Esc",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        return t + (names[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "key \(e.keyCode)").uppercased())
    }

    func chooseApp(_ slot: Int) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.canChooseDirectories = false; p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url {
            s.slots[slot].action.kind = .openApp
            s.slots[slot].action.appPath = u.path
        }
    }
}
