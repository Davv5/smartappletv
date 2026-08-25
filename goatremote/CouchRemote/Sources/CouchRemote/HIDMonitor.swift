import Foundation
import IOKit
import IOKit.hid

enum RemoteButton: String {
    case menu, tv, siri, select, playPause, volumeUp, volumeDown, mute, power
    case ringUp, ringDown, ringLeft, ringRight
}

final class HIDMonitor {
    var onButton: ((RemoteButton, Bool) -> Void)?
    var onConnected: ((Bool, String) -> Void)?
    var onReport: ((Data) -> Void)?

    private let appleVendorIDs: Set<Int> = [
        0x004C, // Bluetooth Apple
        0x05AC  // USB Apple (A2540 on Lightning shows up here as "Apple TV Remote")
    ]
    private let knownProductIDs: Set<Int> = [
        0x0221, 0x0255, 0x0266, 0x0267, 0x0269,
        0x0C4E, 0x0C4F, 0x030D, 0x030E, 0x0314, 0x0315, 0x026D
    ]

    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice] = []
    private var reportBuffers: [UnsafeMutablePointer<UInt8>] = []
    private let reportCapacity = 512
    private var keys = Set<String>()
    private var siriDown = false

    func start() {
        if #available(macOS 10.15, *) {
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
            if access != kIOHIDAccessTypeGranted {
                Log.line("hid: Input Monitoring not granted (\(access.rawValue))")
                _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                onConnected?(false, "Input Monitoring not granted")
                return
            }
        }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        // Do not match digitizer (0x0D) or radio (0x20). Seizing those
        // steals the clickpad from MultitouchSupport and the cursor stutters.
        var matching: [[String: Any]] = []
        for vendor in appleVendorIDs {
            matching.append([kIOHIDVendorIDKey: vendor, kIOHIDPrimaryUsagePageKey: 0x0C])
            matching.append([kIOHIDVendorIDKey: vendor, kIOHIDPrimaryUsagePageKey: 0xFF00])
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, hidAdded, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, hidRemoved, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let open = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if open != kIOReturnSuccess {
            Log.line(String(format: "hid: IOHIDManagerOpen 0x%X", open))
        }
        enumerate()
    }

    func stop() {
        for device in devices {
            IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        devices.removeAll()
        for buffer in reportBuffers { buffer.deallocate() }
        reportBuffers.removeAll()
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        manager = nil
        keys.removeAll()
        onConnected?(false, "stopped")
    }

    func beginVoiceCapture() {
        siriDown = true
        for device in devices {
            tryActivateMic(on: device)
        }
    }

    func endVoiceCapture() {
        siriDown = false
    }

    fileprivate func added(_ device: IOHIDDevice) {
        guard isRemote(device) else { return }
        let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
        if page == 0x0D || page == 0x20 {
            Log.line(String(format: "hid: skip page=0x%X (leave for Multitouch)", page))
            return
        }
        guard !devices.contains(where: { $0 === device }) else { return }
        var result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        if result != kIOReturnSuccess {
            result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            Log.line(String(format: "hid: seize failed, shared open 0x%X %@", result, describe(device)))
        } else {
            Log.line("hid: seized \(describe(device))")
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputValueCallback(device, hidValue, ctx)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportCapacity)
        buffer.initialize(repeating: 0, count: reportCapacity)
        reportBuffers.append(buffer)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, reportCapacity, hidReport, ctx)
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        devices.append(device)
        let key = deviceKey(device)
        if keys.insert(key).inserted {
            onConnected?(true, describe(device))
        }
    }

    fileprivate func removed(_ device: IOHIDDevice) {
        devices.removeAll { $0 === device }
        keys.remove(deviceKey(device))
        if keys.isEmpty {
            onConnected?(false, "disconnected")
        }
    }

    fileprivate func handleValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let pressed = IOHIDValueGetIntegerValue(value) != 0
        guard let button = Self.button(page: page, usage: usage) else {
            if IOHIDValueGetIntegerValue(value) != 0 {
                Log.line("hid: unhandled page=\(page) usage=\(usage) value=\(IOHIDValueGetIntegerValue(value))")
            }
            return
        }
        if button == .siri {
            if pressed { beginVoiceCapture() } else { endVoiceCapture() }
        }
        if pressed || button == .select {
            Log.line("hid: \(button.rawValue) \(pressed ? "down" : "up") page=\(page) usage=\(usage)")
        }
        onButton?(button, pressed)
    }

    fileprivate func handleReport(_ report: UnsafePointer<UInt8>, length: CFIndex) {
        let data = Data(bytes: report, count: Int(length))
        if siriDown || data.count > 8 {
            let head = data.prefix(12).map { String(format: "%02x", $0) }.joined(separator: " ")
            Log.line("hid: report len=\(data.count) \(head)")
        }
        if siriDown {
            onReport?(data)
        }
    }

    private func enumerate() {
        guard let manager,
              let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return }
        for device in set { added(device) }
        if keys.isEmpty {
            onConnected?(false, "no Siri Remote paired")
        }
    }

    private func isRemote(_ device: IOHIDDevice) -> Bool {
        let vendor = IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int ?? -1
        guard appleVendorIDs.contains(vendor) else { return false }
        if let product = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
           knownProductIDs.contains(product) {
            return true
        }
        let name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "").lowercased()
        if name.contains("keyboard") || name.contains("mouse") || name.contains("trackpad") || name.contains("headphone") {
            return false
        }
        return name.contains("siri") || name.contains("apple tv") || name.contains("remote")
    }

    private func deviceKey(_ device: IOHIDDevice) -> String {
        let v = IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int ?? 0
        let p = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? 0
        return "\(v):\(p)"
    }

    private func describe(_ device: IOHIDDevice) -> String {
        let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Apple HID"
        let p = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? 0
        let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
        return String(format: "%@ pid=0x%X page=0x%X", name, p, page)
    }

    private func tryActivateMic(on device: IOHIDDevice) {
        var payload: [UInt8] = [0xAF]
        let r1 = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0xFF, &payload, payload.count)
        let r2 = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, &payload, payload.count)
        var ptt: [UInt8] = [0x99, 0x01]
        let r3 = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0x99, &ptt, ptt.count)
        Log.line(String(format: "hid: mic-activate feature 0xFF=0x%X 0=0x%X 0x99=0x%X", r1, r2, r3))
    }

    private static func button(page: UInt32, usage: UInt32) -> RemoteButton? {
        switch (page, usage) {
        case (0x01, 0x86), (0x01, 0x40), (0x0C, 0x40): return .menu
        case (0x0C, 0x30): return .power
        case (0x0C, 0x42): return .ringUp
        case (0x0C, 0x43): return .ringDown
        case (0x0C, 0x44): return .ringLeft
        case (0x0C, 0x45): return .ringRight
        case (0x0C, 0x04), (0xFF00, 0x01), (0xFF00, 0x02), (0xFF00, 0x03), (0x0B, 0x21), (0x0B, 0x2F):
            return .siri
        case (0x0C, 0x60), (0x0C, 0x223): return .tv
        case (0x0C, 0x80), (0x0C, 0x41), (0x09, 0x01): return .select
        case (0x0C, 0xCD): return .playPause
        case (0x0C, 0xE9): return .volumeUp
        case (0x0C, 0xEA): return .volumeDown
        case (0x0C, 0xE2): return .mute
        default: return nil
        }
    }
}

private func hidAdded(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context else { return }
    Unmanaged<HIDMonitor>.fromOpaque(context).takeUnretainedValue().added(device)
}

private func hidRemoved(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context else { return }
    Unmanaged<HIDMonitor>.fromOpaque(context).takeUnretainedValue().removed(device)
}

private func hidValue(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, value: IOHIDValue) {
    guard let context else { return }
    Unmanaged<HIDMonitor>.fromOpaque(context).takeUnretainedValue().handleValue(value)
}

private func hidReport(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, reportType: IOHIDReportType, reportID: UInt32, report: UnsafeMutablePointer<UInt8>, reportLength: CFIndex) {
    guard let context else { return }
    Unmanaged<HIDMonitor>.fromOpaque(context).takeUnretainedValue().handleReport(report, length: reportLength)
}
