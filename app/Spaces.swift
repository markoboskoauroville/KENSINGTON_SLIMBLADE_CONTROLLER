import CoreGraphics
import Foundation

/// The keys that move between desktops, as macOS has them now (com.apple.symbolichotkeys 79 and 81). Marko's are ⌘1 and ⌘2,
/// not the default Ctrl + arrow, so v1's Ctrl + arrow did nothing (15.12.2026).
enum Spaces {
    static let left = 79, right = 81
    /// nil = the shortcut is switched off
    static func key(_ id: Int) -> (code: Int, flags: CGEventFlags)? {
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        let all = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        return parse(all?[String(id)] as? [String: Any], id)
    }
    /// pure: the entry, or macOS's default when there is none
    static func parse(_ e: [String: Any]?, _ id: Int) -> (code: Int, flags: CGEventFlags)? {
        let fallback = (code: id == left ? 123 : 124, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad] as CGEventFlags)
        guard let e = e else { return fallback }
        if let on = e["enabled"] as? NSNumber, !on.boolValue { return nil }
        guard let v = e["value"] as? [String: Any], let p = v["parameters"] as? [Any], p.count > 2,
              let code = (p[1] as? NSNumber)?.intValue, let f = (p[2] as? NSNumber)?.uint64Value, code != 65535 else { return fallback }
        return (code, CGEventFlags(rawValue: f))
    }
    static func words(_ id: Int) -> String {
        guard let k = key(id) else { return "off" }
        var t = ""
        if k.flags.contains(.maskControl) { t += "⌃" }; if k.flags.contains(.maskAlternate) { t += "⌥" }
        if k.flags.contains(.maskShift) { t += "⇧" }; if k.flags.contains(.maskCommand) { t += "⌘" }
        let names = [123: "←", 124: "→", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5"]
        return t + (names[k.code] ?? "key \(k.code)")
    }
}
