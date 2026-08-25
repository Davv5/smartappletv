import AppKit
import ApplicationServices
import AVFoundation
import CouchRemoteCore
import Foundation
import Speech

@main
enum CouchRemoteMain {
    static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hid = HIDMonitor()
    private let pointer = Pointer()
    private let voice = VoiceSession()
    private let hud = StatusHUD()
    private var statusItem: NSStatusItem!
    private var connectedText = "No remote"
    private var fallbackItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.line("CouchRemote starting")
        NSApp.setActivationPolicy(.accessory)
        setupMenu()
        requestPermissions()
        wire()
        hid.start()
        pointer.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hid.stop()
        pointer.stop()
    }

    private func wire() {
        hid.onConnected = { [weak self] ok, detail in
            self?.connectedText = ok ? "Connected · \(detail)" : detail
            self?.refreshMenu()
            self?.hud.show(ok ? "Remote connected" : detail)
            Log.line("connection: \(detail)")
            if ok {
                self?.pointer.start()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    guard let self, !self.pointer.isRunning else { return }
                    self.pointer.start()
                }
            }
        }
        hid.onButton = { [weak self] button, pressed in
            guard let self else { return }
            if button == .siri {
                if pressed {
                    self.voice.start()
                    if self.voice.useMacMicFallback {
                        self.voice.startMacMic()
                    }
                    self.hud.show("Listening… speak into the remote")
                } else {
                    self.voice.stop()
                }
                return
            }
            if button == .select {
                self.pointer.hidClick(pressed: pressed)
                return
            }
            // Ring HID fires while sliding on the glass. Treat the pad as a
            // trackpad: ignore ring clicks so they don't fight the cursor.
            if button == .ringUp || button == .ringDown || button == .ringLeft || button == .ringRight {
                return
            }
            Actions.defaultButton(button, pressed: pressed)
        }
        hid.onReport = { [weak self] data in
            self?.voice.ingest(data)
        }
        voice.onStatus = { [weak self] text in
            self?.hud.show(text)
        }
        voice.onFinished = { [weak self] text, intent, source in
            self?.hud.show("\(source.rawValue): \(text)")
            Actions.run(intent)
        }
    }

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "TV"
        statusItem.button?.toolTip = "CouchRemote"
        refreshMenu()
    }

    private func refreshMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: connectedText, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let pair = menu.addItem(withTitle: "How to pair A2540…", action: #selector(showPairing), keyEquivalent: "")
        pair.target = self
        fallbackItem = menu.addItem(withTitle: "Also record Mac mic (fallback)", action: #selector(toggleFallback), keyEquivalent: "")
        fallbackItem.target = self
        fallbackItem.state = voice.useMacMicFallback ? .on : .off
        let ax = menu.addItem(withTitle: "Open Accessibility settings", action: #selector(openAccessibility), keyEquivalent: "")
        ax.target = self
        let log = menu.addItem(withTitle: "Open log", action: #selector(openLog), keyEquivalent: "")
        log.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit CouchRemote", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        statusItem.menu = menu
    }

    private func requestPermissions() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(prompt)
        Log.line("accessibility trusted=\(trusted)")
        SFSpeechRecognizer.requestAuthorization { status in
            Log.line("speech auth=\(status.rawValue)")
        }
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            Log.line("microphone auth=\(ok)")
        }
    }

    @objc private func showPairing() {
        let alert = NSAlert()
        alert.messageText = "Pair the A2540 Siri Remote"
        alert.informativeText = """
        1. Turn off Apple TV (or it will steal the remote).
        2. On the remote, hold TV/Home + Volume Up for 5 seconds.
        3. System Settings → Bluetooth → Connect the new device (it may show as a serial number first).
        4. Grant Accessibility and Input Monitoring when asked.
        5. Hold the right-side Siri button and speak into the remote.

        Log: /tmp/couchremote.log
        """
        alert.runModal()
    }

    @objc private func toggleFallback() {
        voice.useMacMicFallback.toggle()
        refreshMenu()
    }

    @objc private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: Log.path))
    }
}

final class StatusHUD {
    private var panel: NSPanel?
    private var label: NSTextField?
    private var hideWork: DispatchWorkItem?

    func show(_ text: String) {
        DispatchQueue.main.async {
            self.ensure()
            self.label?.stringValue = text
            self.panel?.orderFrontRegardless()
            self.hideWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.panel?.orderOut(nil) }
            self.hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
        }
    }

    private func ensure() {
        if panel != nil { return }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 80, width: 520, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = NSColor.black.withAlphaComponent(0.78)
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        let label = NSTextField(labelWithString: "")
        label.textColor = .white
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.alignment = .center
        label.frame = NSRect(x: 12, y: 10, width: 496, height: 24)
        panel.contentView?.addSubview(label)
        if let screen = NSScreen.main {
            var f = panel.frame
            f.origin.x = screen.frame.midX - f.width / 2
            f.origin.y = screen.frame.minY + 90
            panel.setFrame(f, display: false)
        }
        self.panel = panel
        self.label = label
    }
}
