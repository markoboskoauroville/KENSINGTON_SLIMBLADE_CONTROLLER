import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var m = Model.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Slimblade Controller").font(.title2.bold())
                    Spacer()
                    Text("v\(VERSION)").foregroundStyle(.secondary)
                }
                statusBox
                if !m.s.learned {
                    box(color: .orange) {
                        Text("First step: tell the app which physical button is which. Press Learn all, then press the trackball buttons 1 to 4 when asked. Until then the raw button numbers below are only a guess.")
                            .font(.callout)
                    }
                }
                switches
                HStack {
                    Button(m.learnAll ? "Learning…" : "Learn all buttons (1 to 4)") { m.startLearn(0, all: true) }
                        .disabled(m.learningSlot != nil)
                    if m.learningSlot != nil { Button("Cancel") { m.cancelLearn() } }
                    Spacer()
                    Button("Reset to defaults") { m.resetDefaults() }
                }
                Text("Numbering: clockwise from the left, as you hold the trackball: 1 lower-left, 2 upper-left, 3 upper-right, 4 lower-right.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(0..<4, id: \.self) { i in SlotRow(i: i) }
                if !m.message.isEmpty { Text(m.message).font(.callout).foregroundStyle(.blue) }
                spacesBox
                Text("Last press seen: \(m.lastPress)").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Check for updates") { Updater.checkAtStart(delay: 0, manual: true) }
                    Spacer()
                }
                Text("© 2026 Mantra Productions").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.vertical, 16)
            }
            .padding(20)
        }
        .frame(minWidth: 560, minHeight: 640)
    }

    func box<C: View>(color: Color, @ViewBuilder _ c: () -> C) -> some View {
        c().padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.15)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    var statusBox: some View {
        box(color: (m.accessibility && m.tapRunning) ? .green : .red) {
            VStack(alignment: .leading, spacing: 6) {
                Text(m.statusLine).font(.callout.bold())
                Text("Accessibility: \(m.accessibility ? "on" : "OFF")   ·   Input Monitoring: \(m.inputMonitoring ? "on" : "OFF")   ·   Mouse tap: \(m.tapRunning ? "running" : "not running")")
                    .font(.caption)
                Text("Kensington device: \(m.kensingtonConnected ? "connected" : "not seen")" + (m.hidOpen ? "" : "   (device check unavailable: Input Monitoring is off, so every mouse is treated alike)"))
                    .font(.caption)
                if !m.accessibility || !m.inputMonitoring {
                    HStack {
                        Button("Allow in macOS…") { m.requestAccessibility() }
                        Button("Open Accessibility") { open("Privacy_Accessibility") }
                        Button("Open Input Monitoring") { open("Privacy_ListenEvent") }
                    }
                    Text("Switch Slimblade Controller on in both lists. If it is listed but does not work, remove it with the minus button and add it again.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    var switches: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Enabled (off: every button behaves normally)", isOn: $m.s.enabled)
            Toggle("Open at login", isOn: Binding(get: { m.loginEnabled }, set: { m.setLogin($0) }))
            Toggle("Only react to a Kensington trackball (other mice with the same button numbers are left alone)", isOn: $m.s.onlyKensington)
        }
    }

    @ViewBuilder var spacesBox: some View {
        box(color: m.spacesProblem == nil ? .gray : .red) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Desktop switching").font(.callout.bold())
                Text("Previous / next desktop press the shortcuts macOS has for \"Move left a space\" (\(Spaces.words(Spaces.left))) and \"Move right a space\" (\(Spaces.words(Spaces.right))). You also need at least two desktops on that display (Mission Control, + at the top right).")
                    .font(.caption)
                if let p = m.spacesProblem { Text(p).font(.caption.bold()).foregroundStyle(.red) }
                else { Text("Those two shortcuts are on.").font(.caption).foregroundStyle(.secondary) }
                Button("Open Keyboard Shortcuts") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
            }
        }
    }

    func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

struct SlotRow: View {
    let i: Int
    @ObservedObject var m = Model.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(buttonNames[i]).font(.headline)
                Spacer()
                Stepper("raw button \(m.s.slots[i].raw)", value: Binding(get: { m.s.slots[i].raw }, set: { m.s.slots[i].raw = $0 }), in: 0...31)
                    .fixedSize()
                Button(m.learningSlot == i ? "Press it…" : "Learn") { m.startLearn(i) }.disabled(m.learningSlot != nil)
            }
            HStack {
                Picker("Action", selection: Binding(get: { m.s.slots[i].action.kind }, set: { m.s.slots[i].action.kind = $0 })) {
                    ForEach(ActionKind.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().frame(maxWidth: 260).disabled(m.s.slots[i].raw == 0)
                if m.s.slots[i].raw == 0 { Text("the left click: it always clicks").font(.caption).foregroundStyle(.secondary) }
                Button("Test") { test() }.disabled(m.s.slots[i].action.kind == .none)
            }
            if m.s.slots[i].action.kind == .shortcut {
                HStack {
                    Text(m.s.slots[i].action.shortcutLabel.isEmpty ? "No shortcut recorded" : m.s.slots[i].action.shortcutLabel)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Color.gray.opacity(0.2)).clipShape(RoundedRectangle(cornerRadius: 5))
                    Button(m.recordingSlot == i ? "Press keys…" : "Record shortcut") { m.startRecording(i) }
                }
            }
            if m.s.slots[i].action.kind == .openApp {
                HStack {
                    Text(m.s.slots[i].action.appPath.isEmpty ? "No app chosen" : (m.s.slots[i].action.appPath as NSString).lastPathComponent)
                    Button("Choose app…") { m.chooseApp(i) }
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    func test() {
        guard m.accessibility else { m.message = "Accessibility is off: the test cannot send keys."; return }
        let a = m.s.slots[i].action
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Actions.run(a) }
        m.message = "Tested: \(a.kind.title)."
    }
}
