import AppKit
import AudioToolbox
import CoreAudio
import EventKit
import IOKit.ps
import Observation

// MARK: - Power

/// Reports when the Mac is plugged in or unplugged.
final class PowerMonitor {
    var onChange: ((_ plugged: Bool, _ percent: Int) -> Void)?
    private var lastPlugged: Bool?

    init() {
        lastPlugged = Self.read()?.plugged
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().check()
        }, context)
        if let source = source?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func check() {
        guard let state = Self.read(), state.plugged != lastPlugged else { return }
        lastPlugged = state.plugged
        onChange?(state.plugged, state.percent)
    }

    static func read() -> (plugged: Bool, percent: Int)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey] as? Int else { continue }
            let capacity = max(1, description[kIOPSMaxCapacityKey] as? Int ?? 100)
            let plugged = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (plugged, current * 100 / capacity)
        }
        return nil  // desktops have no battery
    }
}

// MARK: - Audio output

/// Volume and mute of the default output device, plus a callback when that device changes.
final class AudioController {
    var onVolume: ((_ volume: Float, _ muted: Bool) -> Void)?
    var onDevice: ((_ name: String) -> Void)?

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    init() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.attach(announce: true)
        }
        attach(announce: false)
    }

    private func attach(announce: Bool) {
        if let volumeListener, device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddress, .main, volumeListener)
            AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddress, .main, volumeListener)
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        let changed = id != device
        device = id
        guard device != kAudioObjectUnknown else { return }

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.onVolume?(self.volume ?? 0, self.isMuted)
        }
        volumeListener = listener
        AudioObjectAddPropertyListenerBlock(device, &Self.volumeAddress, .main, listener)
        AudioObjectAddPropertyListenerBlock(device, &Self.muteAddress, .main, listener)
        if announce, changed, let name = deviceName { onDevice?(name) }
    }

    /// Nil when the device has no software volume (some HDMI and USB outputs).
    var volume: Float? {
        get {
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            let status = AudioObjectGetPropertyData(device, &Self.volumeAddress, 0, nil, &size, &value)
            return status == noErr ? value : nil
        }
        set {
            guard var value = newValue.map({ min(1, max(0, $0)) }) else { return }
            AudioObjectSetPropertyData(device, &Self.volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        }
    }

    var isMuted: Bool {
        get {
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(device, &Self.muteAddress, 0, nil, &size, &value)
            return value != 0
        }
        set {
            var value: UInt32 = newValue ? 1 : 0
            AudioObjectSetPropertyData(device, &Self.muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }

    var deviceName: String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

// MARK: - Display brightness

/// Built-in display brightness through the system's DisplayServices framework.
/// The framework is private, so every call is optional and failure simply disables the feature.
enum Brightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getter: Getter? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Getter.self) }
    private static let setter: Setter? = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Setter.self) }

    static var value: Float? {
        guard let getter else { return nil }
        var value: Float = 0
        return getter(CGMainDisplayID(), &value) == 0 ? value : nil
    }

    @discardableResult
    static func set(_ value: Float) -> Bool {
        guard let setter else { return false }
        return setter(CGMainDisplayID(), min(1, max(0, value))) == 0
    }
}

// MARK: - Volume and brightness keys

/// Intercepts the volume and brightness keys so Perch can change the level itself and the
/// system overlay never appears. Needs the Accessibility permission; without it nothing is tapped.
final class MediaKeyTap {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }

    /// Called for key-down and key-up. Return true to keep the event from reaching the system.
    var handler: ((_ key: Key, _ isDown: Bool) -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.isTrusted else { return false }
        let mask = CGEventMask(1 << 14)  // NX_SYSDEFINED
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<MediaKeyTap>.fromOpaque(context).takeUnretainedValue()
                return tap.process(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        tap = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    private func process(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let data = nsEvent.data1
        guard let key = Key(rawValue: (data & 0xFFFF_0000) >> 16) else { return Unmanaged.passUnretained(event) }
        let isDown = ((data & 0xFF00) >> 8) == 0x0A

        return handler?(key, isDown) == true ? nil : Unmanaged.passUnretained(event)
    }
}

// MARK: - Calendar

/// The next timed event in the coming 24 hours. Only reads once the user has granted access.
@Observable
final class CalendarMonitor {
    struct Upcoming: Equatable {
        let title: String
        let start: Date
    }

    private(set) var next: Upcoming?
    private(set) var denied = false

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var timer: Timer?

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    /// Asks macOS for calendar access; the system shows its own prompt the first time.
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.denied = !granted
                self?.refresh()
            }
        }
    }

    func refresh() {
        guard Prefs.shared.showCalendar,
              EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            next = nil
            return
        }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(24 * 3600), calendars: nil)
        let event = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .min { $0.startDate < $1.startDate }
        next = event.map { Upcoming(title: $0.title ?? "Event", start: $0.startDate) }
    }
}
