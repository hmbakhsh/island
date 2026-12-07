import AppKit
import Carbon

/// Caps Lock as the island's key. Caps Lock is remapped to F18 (a key Mac
/// keyboards don't have) with hidutil, and F18 is registered as a global hot
/// key, so neither step needs Accessibility or Input Monitoring permission.
/// Opt in with "capsLockTrigger": true in the config.
enum Trigger {
    private static let capsLock: UInt64 = 0x7_0000_0039
    private static let f18: UInt64 = 0x7_0000_006D
    private static let signature = OSType(0x4E54_4348)  // "NTCH"
    private static var action: (() -> Void)?
    private static var numberAction: ((Int) -> Void)?
    private static var hotKey: EventHotKeyRef?
    private static var numberKeys: [EventHotKeyRef] = []
    private static var escapeAction: (() -> Void)?
    private static var escapeKey: EventHotKeyRef?
    private static var listAction: ((ListKey) -> Void)?
    private static var listKeys: [EventHotKeyRef] = []

    enum ListKey { case up, down, open, left, right }
    private static var handlerInstalled = false
    private static var lastPress = Date.distantPast
    /// Caps Lock is down: its auto-repeat presses are ignored until it's released.
    private static var capsHeld = false
    private static var capsReleasedAt = Date.distantPast

    /// Caps Lock is down or was just let go. Some setups send Esc when Caps
    /// Lock is tapped or released; that Esc isn't meant for the island.
    static var capsEscape: Bool { capsHeld || Date().timeIntervalSince(capsReleasedAt) < 0.3 }
    private static var lastOpen = Date.distantPast

    static func install(_ action: @escaping () -> Void) {
        remapCapsLock()
        Self.action = action
        installHandler()
        let id = EventHotKeyID(signature: signature, id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_F18), 0, id, GetApplicationEventTarget(), 0, &hotKey)
        log("Caps Lock trigger registered, status \(status)")
    }

    /// Gives Caps Lock back: drops the hot key and the F18 mappings.
    static func uninstall() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        action = nil
        let current = hidutil(["property", "--get", "UserKeyMapping"])
        let pattern = #"Dst = (\d+);\s*HIDKeyboardModifierMappingSrc = (\d+);"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let kept = regex.matches(in: current, range: NSRange(current.startIndex..., in: current)).compactMap {
            match -> (UInt64, UInt64)? in
            guard let dst = Range(match.range(at: 1), in: current).flatMap({ UInt64(current[$0]) }),
                  let src = Range(match.range(at: 2), in: current).flatMap({ UInt64(current[$0]) }),
                  dst != f18
            else { return nil }
            return (src, dst)
        }
        let json = kept
            .map { #"{"HIDKeyboardModifierMappingSrc":\#($0.0),"HIDKeyboardModifierMappingDst":\#($0.1)}"# }
            .joined(separator: ",")
        _ = hidutil(["property", "--set", #"{"UserKeyMapping":[\#(json)]}"#])
        log("Caps Lock trigger removed")
    }

    /// One Carbon handler for every hot key Island registers.
    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async { released ? Trigger.released(id.id) : Trigger.pressed(id.id) }
            return noErr
        }, 2, &specs, nil, nil)
        log("hot key handler installed, status \(installed)")
    }

    private static func pressed(_ id: UInt32) {
        if id == 1 {
            // Holding Caps Lock repeats, and the first repeat can come well
            // after the press; only a press after a release counts. A long gap
            // also counts, in case a release went missing.
            let now = Date()
            defer { lastPress = now }
            if capsHeld, now.timeIntervalSince(lastPress) < 2.5 { return }
            capsHeld = true
            action?()
        } else if id == 20 {
            guard !capsEscape else { return }
            escapeAction?()
        } else if id >= 40 {
            numberAction?(Int(id) - 39)
        } else if id >= 30 {
            let key = [ListKey.up, .down, .open, .left, .right][Int(id) - 30]
            // One ⏎ can arrive twice; opening twice would skip a row.
            if key == .open {
                let now = Date()
                defer { lastOpen = now }
                guard now.timeIntervalSince(lastOpen) > 0.25 else { return }
            }
            listAction?(key)
        }
    }

    private static func released(_ id: UInt32) {
        if id == 1 {
            capsHeld = false
            capsReleasedAt = Date()
        }
    }

    /// Captures ↑ ↓ and ⏎ while a list is open from the keyboard, and gives
    /// them back as soon as it closes. sideways: ← → too, for a list with a slider.
    static func captureList(sideways: Bool = false, _ handler: ((ListKey) -> Void)?) {
        listKeys.forEach { UnregisterEventHotKey($0) }
        listKeys = []
        listAction = handler
        guard handler != nil else { return }
        installHandler()
        let keys = [kVK_UpArrow, kVK_DownArrow, kVK_Return] + (sideways ? [kVK_LeftArrow, kVK_RightArrow] : [])
        for (n, key) in keys.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: UInt32(30 + n))
            if RegisterEventHotKey(UInt32(key), 0, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                listKeys.append(ref)
            }
        }
    }

    /// Captures Esc everywhere while the island is open, and gives it back as
    /// soon as it closes.
    static func captureEscape(_ handler: (() -> Void)?) {
        if let escapeKey { UnregisterEventHotKey(escapeKey) }
        escapeKey = nil
        escapeAction = handler
        guard handler != nil else { return }
        installHandler()
        let id = EventHotKeyID(signature: signature, id: 20)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &escapeKey)
    }

    /// Captures 1–9, "," (settings) and A (the command bar) everywhere
    /// while the island is open from the keyboard, and gives them back as
    /// soon as it closes. The handler gets 1–9 for the digits, 10 for ",", 11 for A.
    static func captureNumbers(_ handler: ((Int) -> Void)?) {
        numberKeys.forEach { UnregisterEventHotKey($0) }
        numberKeys = []
        numberAction = handler
        guard handler != nil else { return }
        for (n, key) in [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
            kVK_ANSI_Comma, kVK_ANSI_A,
        ].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: signature, id: UInt32(40 + n))
            if RegisterEventHotKey(UInt32(key), 0, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                numberKeys.append(ref)
            }
        }
    }

    /// Adds Caps Lock → F18 to the user's key mappings, keeping any others.
    /// Lasts until logout; Island reapplies it every launch.
    private static func remapCapsLock() {
        let current = hidutil(["property", "--get", "UserKeyMapping"])
        var pairs: [(UInt64, UInt64)] = []
        let pattern = #"Dst = (\d+);\s*HIDKeyboardModifierMappingSrc = (\d+);"#
        let regex = try! NSRegularExpression(pattern: pattern)
        for match in regex.matches(in: current, range: NSRange(current.startIndex..., in: current)) {
            guard let dst = Range(match.range(at: 1), in: current).flatMap({ UInt64(current[$0]) }),
                  let src = Range(match.range(at: 2), in: current).flatMap({ UInt64(current[$0]) }),
                  src != capsLock
            else { continue }
            pairs.append((src, dst))
        }
        pairs.append((capsLock, f18))
        // System Settings → Modifier Keys may already send Caps Lock as another
        // key, and that mapping can run before ours. Map that key to F18 too,
        // but only right-side modifiers: built-in keyboards don't have them.
        for alias in settingsCapsLockTargets() where (0x7_0000_00E4...0x7_0000_00E7).contains(alias) {
            pairs.removeAll { $0.0 == alias }
            pairs.append((alias, f18))
            log("Caps Lock is set to send \(String(alias, radix: 16)) in System Settings; mapping that to F18 too")
        }
        let json = pairs
            .map { #"{"HIDKeyboardModifierMappingSrc":\#($0.0),"HIDKeyboardModifierMappingDst":\#($0.1)}"# }
            .joined(separator: ",")
        _ = hidutil(["property", "--set", #"{"UserKeyMapping":[\#(json)]}"#])
    }

    /// What System Settings → Modifier Keys sends for Caps Lock, per keyboard.
    private static func settingsCapsLockTargets() -> Set<UInt64> {
        let any = kCFPreferencesAnyApplication, user = kCFPreferencesCurrentUser, host = kCFPreferencesCurrentHost
        guard let keys = CFPreferencesCopyKeyList(any, user, host) as? [String] else { return [] }
        var targets = Set<UInt64>()
        for key in keys where key.hasPrefix("com.apple.keyboard.modifiermapping") {
            let mappings = CFPreferencesCopyValue(key as CFString, any, user, host) as? [[String: Any]] ?? []
            for m in mappings {
                guard let src = (m["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
                      let dst = (m["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value,
                      src == capsLock, dst != capsLock
                else { continue }
                targets.insert(dst)
            }
        }
        return targets
    }

    @discardableResult
    private static func hidutil(_ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
