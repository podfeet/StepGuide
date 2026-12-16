import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The global capture shortcut, stored in UserDefaults. Default ⌘⇧4, which needs macOS's own
/// "Save picture of selected area" shortcut turned off in Keyboard Shortcuts ▸ Screenshots.
struct HotKey: Equatable {
    var keyCode: UInt32
    /// Carbon modifier flags (cmdKey, shiftKey, optionKey, controlKey).
    var modifiers: UInt32
    /// The key's character, for display and for the menu item.
    var character: String

    static let standard = HotKey(keyCode: UInt32(kVK_ANSI_4), modifiers: UInt32(cmdKey | shiftKey), character: "4")

    static var current: HotKey {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "hotKeyCode") != nil, let ch = d.string(forKey: "hotKeyCharacter") else { return .standard }
            return HotKey(keyCode: UInt32(d.integer(forKey: "hotKeyCode")), modifiers: UInt32(d.integer(forKey: "hotKeyModifiers")), character: ch)
        }
        set {
            let d = UserDefaults.standard
            d.set(Int(newValue.keyCode), forKey: "hotKeyCode")
            d.set(Int(newValue.modifiers), forKey: "hotKeyModifiers")
            d.set(newValue.character, forKey: "hotKeyCharacter")
            NotificationCenter.default.post(name: .hotKeyChanged, object: nil)
        }
    }

    /// For example "⌘⇧4".
    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + character.uppercased()
    }

    /// Spoken form for VoiceOver, for example "Command Shift 4".
    var spoken: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("Control") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("Option") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("Shift") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("Command") }
        return (parts + [character.uppercased()]).joined(separator: " ")
    }

    var eventModifiers: SwiftUI.EventModifiers {
        var m: SwiftUI.EventModifiers = []
        if modifiers & UInt32(controlKey) != 0 { m.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { m.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { m.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { m.insert(.command) }
        return m
    }

    init(keyCode: UInt32, modifiers: UInt32, character: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.character = character
    }

    /// From a key press in the recorder. Needs ⌘, ⌃ or ⌥ so it can't swallow ordinary typing.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty,
              let ch = event.charactersIgnoringModifiers?.first, !ch.isWhitespace else { return nil }
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        // With Shift, charactersIgnoringModifiers gives "$" for 4; use the unshifted key.
        let base = event.characters(byApplyingModifiers: [])?.first ?? ch
        self.init(keyCode: UInt32(event.keyCode), modifiers: m, character: String(base))
    }
}

extension Notification.Name {
    static let hotKeyChanged = Notification.Name("StepGuideHotKeyChanged")
}

/// Settings control: click, then press the new shortcut. Esc cancels.
struct HotKeyRecorder: View {
    @State private var key = HotKey.current
    @State private var recording = false
    @State private var monitor: Any?
    @State private var status = HotKeyCenter.shared.status

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Capture shortcut") {
                HStack {
                    Button(recording ? "Type new shortcut…" : key.display) { recording ? stop() : start() }
                        .monospacedDigit()
                        .frame(minWidth: 120)
                        .accessibilityLabel("Capture shortcut")
                        .accessibilityValue(recording ? "Waiting for a new shortcut" : key.spoken)
                        .accessibilityHint("Press to record a new shortcut. Escape cancels.")
                    if key != .standard {
                        Button("Reset") { save(.standard) }
                    }
                }
            }
            if let status {
                Text(status).font(.caption).foregroundStyle(.orange)
            }
        }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: .hotKeyChanged)) { _ in
            key = HotKey.current
            status = HotKeyCenter.shared.status
        }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.unregister()   // So pressing the current shortcut doesn't start a capture.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            if let k = HotKey(event: event) { save(k) } else { NSSound.beep() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { recording = false; HotKeyCenter.shared.register() }
    }

    private func save(_ k: HotKey) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        HotKey.current = k
        HotKeyCenter.shared.register()
        key = k
        status = HotKeyCenter.shared.status
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "Capture shortcut set to \(k.spoken)"])
    }
}
