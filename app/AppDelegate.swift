import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var item: NSStatusItem!
    var window: NSWindow?
    var timer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        HIDWatch.shared.onChange = { Model.shared.refreshStatus() }
        HIDWatch.shared.start()
        Controller.shared.start()
        Model.shared.refreshStatus()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "Slimblade Controller")
        let menu = NSMenu(); menu.delegate = self
        item.menu = menu

        // keep trying until Accessibility is granted; refresh the status lines
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            Controller.shared.start()
            HIDWatch.shared.start()          // again until Input Monitoring is given
            Model.shared.refreshStatus()
        }
        if !Model.shared.accessibility || !Model.shared.s.learned { showSettings() }
        Updater.checkAtStart()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = Model.shared
        m.refreshStatus()
        let head = NSMenuItem(title: "\(APP_NAME) v\(VERSION)", action: nil, keyEquivalent: ""); head.isEnabled = false
        menu.addItem(head)
        let st = NSMenuItem(title: m.statusLine, action: nil, keyEquivalent: ""); st.isEnabled = false
        menu.addItem(st)
        menu.addItem(.separator())
        let on = NSMenuItem(title: "Enabled", action: #selector(toggle), keyEquivalent: ""); on.target = self
        on.state = m.s.enabled ? .on : .off
        menu.addItem(on)
        let s = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","); s.target = self
        menu.addItem(s)
        let u = NSMenuItem(title: "Check for Updates…", action: #selector(update), keyEquivalent: ""); u.target = self
        menu.addItem(u)
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Quit Slimblade Controller", action: #selector(quit), keyEquivalent: "q"); q.target = self
        menu.addItem(q)
    }

    @objc func toggle() { Model.shared.s.enabled.toggle() }
    @objc func openSettings() { showSettings() }
    @objc func update() { Updater.checkAtStart(delay: 0, manual: true) }
    @objc func quit() { NSApp.terminate(nil) }

    func showSettings() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 760),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Kensington Slimblade Pro Trackball Controller"
            w.contentView = NSHostingView(rootView: SettingsView())
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
}
