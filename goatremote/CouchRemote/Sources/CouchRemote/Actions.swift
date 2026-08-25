import AppKit
import Carbon.HIToolbox
import CouchRemoteCore
import Foundation

enum Actions {
    static func run(_ intent: Intent) {
        switch intent {
        case .openURL(let url):
            NSWorkspace.shared.open(url)
        case .openApp(let name):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID(name)) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } else {
                Log.line("action: app not found \(name)")
            }
        case .keystroke(let keys, let times):
            for _ in 0..<times { postKeystroke(keys) }
        case .media(let action):
            postMedia(action)
        case .type(let text):
            typeText(text)
        case .scroll(let dx, let dy):
            postScroll(dx: CGFloat(dx), dy: CGFloat(dy) * 20)
        case .leftClick:
            postClick(down: true)
            postClick(down: false)
        case .unsupported(let raw):
            Log.line("action: unsupported '\(raw)'")
        }
    }

    static func defaultButton(_ button: RemoteButton, pressed: Bool) {
        switch button {
        case .volumeUp where pressed: postMedia(.volumeUp)
        case .volumeDown where pressed: postMedia(.volumeDown)
        case .mute where pressed: postMedia(.mute)
        case .playPause where pressed: postMedia(.playPause)
        case .select: postClick(down: pressed)
        case .menu where pressed: postKeystroke("escape")
        case .tv where pressed: postKeystroke("cmd+space")
        case .ringUp where pressed: postScroll(dx: 0, dy: 40)
        case .ringDown where pressed: postScroll(dx: 0, dy: -40)
        case .ringLeft where pressed: postKeystroke("left")
        case .ringRight where pressed: postKeystroke("right")
        default: break
        }
    }

    private static func bundleID(_ name: String) -> String {
        switch name {
        case "Terminal": return "com.apple.Terminal"
        case "System Settings": return "com.apple.systempreferences"
        case "Google Chrome": return "com.google.Chrome"
        case "Safari": return "com.apple.Safari"
        case "Spotify": return "com.spotify.client"
        default: return name
        }
    }
}

private func postKeystroke(_ spec: String) {
    let parts = spec.lowercased().split(separator: "+").map(String.init)
    guard let keyName = parts.last else { return }
    var flags = CGEventFlags()
    for p in parts.dropLast() {
        switch p {
        case "cmd", "command": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "opt", "option", "alt": flags.insert(.maskAlternate)
        case "ctrl", "control": flags.insert(.maskControl)
        default: break
        }
    }
    guard let code = keyCode(keyName) else { return }
    let source = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
    let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
    down?.flags = flags
    up?.flags = flags
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
}

private func keyCode(_ name: String) -> CGKeyCode? {
    let map: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
        "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
        "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
        "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "escape": kVK_Escape, "esc": kVK_Escape, "space": kVK_Space,
        "enter": kVK_Return, "return": kVK_Return, "tab": kVK_Tab,
        "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "up": kVK_UpArrow, "down": kVK_DownArrow,
        "delete": kVK_Delete
    ]
    return map[name].map { CGKeyCode($0) }
}

private func postMedia(_ action: MediaAction) {
    let key: Int32
    switch action {
    case .playPause: key = NX_KEYTYPE_PLAY
    case .volumeUp: key = NX_KEYTYPE_SOUND_UP
    case .volumeDown: key = NX_KEYTYPE_SOUND_DOWN
    case .mute: key = NX_KEYTYPE_MUTE
    }
    func post(_ down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = Int((key << 16) | ((down ? 0xA : 0xB) << 8))
        let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        )
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
    post(true)
    post(false)
}

private func typeText(_ text: String) {
    guard !text.isEmpty else { return }
    let source = CGEventSource(stateID: .hidSystemState)
    for ch in text.utf16 {
        var char = ch
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        down?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
        up?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
