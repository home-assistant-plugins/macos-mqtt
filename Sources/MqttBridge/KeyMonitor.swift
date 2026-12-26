import Foundation
import CoreGraphics

/// Listens (passively, never blocks) for F1–F12 key presses system-wide via a
/// listen-only CGEventTap and reports the key plus held modifiers.
///
/// Needs the **Input Monitoring** permission (System Settings → Privacy &
/// Security → Input Monitoring). Until it is granted the tap cannot be created;
/// the monitor retries every few seconds so it starts as soon as the user
/// flips the switch, without restarting the app.
final class KeyMonitor {
    /// Ordered modifier names used in event types, e.g. "ctrl+alt+cmd+shift+f5".
    /// "cmd" is the ⌘ key — the Windows key on a PC keyboard.
    static let modifierOrder = ["ctrl", "alt", "cmd", "shift"]

    /// macOS virtual key codes for F1…F12.
    static let functionKeys: [Int64: String] = [
        122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6",
        98: "f7", 100: "f8", 101: "f9", 109: "f10", 103: "f11", 111: "f12",
    ]
    static let keyNames = (1...12).map { "f\($0)" }

    /// Every event type the monitor can emit (all modifier subsets × 12 keys).
    static let allEventTypes: [String] = {
        var types: [String] = []
        let n = modifierOrder.count
        // Order by number of modifiers, so plain keys come first in HA's list.
        let all: [Int] = Array(0..<(1 << n))
        let subsets: [Int] = all.sorted { (a: Int, b: Int) -> Bool in
            let ca = a.nonzeroBitCount, cb = b.nonzeroBitCount
            return ca != cb ? ca < cb : a < b
        }
        for mask in subsets {
            let idx: [Int] = (0..<n).filter { (mask & (1 << $0)) != 0 }
            let mods: [String] = idx.map { modifierOrder[$0] }
            for key in keyNames { types.append((mods + [key]).joined(separator: "+")) }
        }
        return types
    }()

    /// Called on the main thread: (key e.g. "f5", modifiers e.g. ["ctrl","alt"]).
    var onKey: ((String, [String]) -> Void)?
    var onLog: ((String, Logbook.Level) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?
    private var warnedPermission = false

    var isRunning: Bool { tap != nil }

    /// Start on the main thread.
    func start() {
        guard tap == nil else { return }
        if tryCreateTap() { return }
        if !CGPreflightListenEventAccess() {
            // Shows the system prompt / adds the app to Input Monitoring list.
            _ = CGRequestListenEventAccess()
            if !warnedPermission {
                warnedPermission = true
                onLog?("Keyboard events: grant Input Monitoring in System Settings → Privacy & Security", .warn)
            }
        }
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.tryCreateTap() { t.invalidate(); self.retryTimer = nil }
        }
    }

    func stop() {
        retryTimer?.invalidate(); retryTimer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
    }

    private func tryCreateTap() -> Bool {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                if let refcon {
                    let me = Unmanaged<KeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
                    me.handle(type: type, event: event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t; source = src
        onLog?("Keyboard events: listening for F1–F12", .info)
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        case .keyDown:
            break
        default:
            return
        }
        // One event per physical press — ignore key auto-repeat.
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard let key = Self.functionKeys[code] else { return }

        let f = event.flags
        var mods: [String] = []
        if f.contains(.maskControl) { mods.append("ctrl") }
        if f.contains(.maskAlternate) { mods.append("alt") }
        if f.contains(.maskCommand) { mods.append("cmd") }
        if f.contains(.maskShift) { mods.append("shift") }
        onKey?(key, mods)
    }

    deinit { stop() }
}
