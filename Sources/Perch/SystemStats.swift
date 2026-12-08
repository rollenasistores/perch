import Foundation
import IOKit
import Observation

// The temperature sensors are only reachable through IOKit's HID event calls, which have no public header.
@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> AnyObject?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: AnyObject, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: AnyObject) -> CFArray?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: AnyObject, _ key: CFString) -> CFTypeRef?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: AnyObject, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> AnyObject?
@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: AnyObject, _ field: Int32) -> Double

/// One reading of the Mac's sensors. Anything the hardware does not report stays nil or empty.
struct SystemSnapshot {
    /// Average and hottest of the CPU core sensors, in °C. Falls back to the chip's die sensors.
    var chipTemp: Double?
    var chipHottest: Double?
    /// Average and hottest of the GPU sensors, where the Mac has them.
    var gpuTemp: Double?
    var gpuHottest: Double?
    var batteryTemp: Double?
    var diskTemp: Double?

    /// 0...1 across all cores, and per core.
    var cpuLoad: Double?
    var cores: [Double] = []
    var gpuLoad: Double?

    var memoryUsed: UInt64 = 0
    var memoryTotal: UInt64 = 0
    /// 1 normal, 2 warning, 4 critical.
    var memoryPressure = 1

    var diskFree: Int64?
    var diskTotal: Int64?

    var fans: [Fan] = []
    /// What the whole Mac is drawing, in watts.
    var watts: Double?
    var batteryHealth: Int?
    var batteryCycles: Int?

    /// Bytes per second over all network interfaces.
    var down: Double?
    var up: Double?

    struct Fan {
        var rpm: Double
        var min: Double
        var max: Double
    }
}

/// Reads temperatures, load, memory, fans and power. Sampling happens off the main thread:
/// every 2 seconds while the tab is on screen, every 30 seconds otherwise (for the heat warning).
@Observable
final class SystemStats {
    private(set) var snapshot = SystemSnapshot()
    /// Called on the main thread when the chip first crosses `hotAt`.
    @ObservationIgnored var onHot: ((Double) -> Void)?

    static let hotAt = 95.0
    static let coolAt = 85.0

    @ObservationIgnored private let queue = DispatchQueue(label: "perch.system-stats", qos: .utility)
    @ObservationIgnored private let reader = SensorReader()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var warned = false

    init() {
        schedule(every: 30)
        sample()
    }

    /// The tab calls these as it appears and disappears.
    func startWatching() {
        watchers += 1
        if watchers == 1 { schedule(every: 2); sample() }
    }

    func stopWatching() {
        watchers = max(0, watchers - 1)
        if watchers == 0 { schedule(every: 30) }
    }

    private func schedule(every seconds: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.reader.read()
            DispatchQueue.main.async { self.apply(snapshot) }
        }
    }

    private func apply(_ new: SystemSnapshot) {
        snapshot = new
        guard let hottest = [new.chipHottest, new.gpuHottest].compactMap({ $0 }).max() else { return }
        if hottest >= Self.hotAt, !warned {
            warned = true
            onHot?(hottest)
        } else if hottest < Self.coolAt {
            warned = false
        }
    }
}

/// Does the actual reading. Used from one serial queue only.
private final class SensorReader {
    private let hid: AnyObject?
    private var chipSensors: [AnyObject] = []
    private var batterySensors: [AnyObject] = []
    private var diskSensors: [AnyObject] = []
    private let smc = SMC()

    private var lastTicks: [[UInt32]] = []
    private var lastNetwork: (down: UInt64, up: UInt64, at: Date)?

    init() {
        hid = IOHIDEventSystemClientCreate(kCFAllocatorDefault)
        guard let hid else { return }
        // Usage page 0xff00, usage 5: Apple's temperature sensors.
        _ = IOHIDEventSystemClientSetMatching(hid, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        for service in (IOHIDEventSystemClientCopyServices(hid) as? [AnyObject]) ?? [] {
            let name = (IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String ?? "").lowercased()
            if name.contains("tdie") || name.contains("acc mtr temp") || name.contains("soc mtr temp") {
                chipSensors.append(service)
            } else if name.contains("battery") {
                batterySensors.append(service)
            } else if name.contains("nand") {
                diskSensors.append(service)
            }
        }
    }

    func read() -> SystemSnapshot {
        var snapshot = SystemSnapshot()

        // The SMC names CPU core sensors Tp.. (Te.. for efficiency cores) and GPU sensors Tg..
        let cpu = smc.temperatures(prefixes: ["Tp", "Te"])
        let chip = cpu.isEmpty ? temperatures(chipSensors) : cpu
        let gpu = smc.temperatures(prefixes: ["Tg"])
        if !gpu.isEmpty {
            snapshot.gpuTemp = gpu.reduce(0, +) / Double(gpu.count)
            snapshot.gpuHottest = gpu.max()
        }
        if !chip.isEmpty {
            snapshot.chipTemp = chip.reduce(0, +) / Double(chip.count)
            snapshot.chipHottest = chip.max()
        }
        snapshot.batteryTemp = temperatures(batterySensors).max()
        snapshot.diskTemp = temperatures(diskSensors).max()

        readCPU(&snapshot)
        readMemory(&snapshot)
        snapshot.gpuLoad = readGPU()
        readDisk(&snapshot)
        readBattery(&snapshot)
        readNetwork(&snapshot)

        snapshot.fans = smc.fans()
        // PSTR is the SMC's total system power. Fall back to the battery's own telemetry.
        if let watts = smc.float("PSTR"), watts > 0 { snapshot.watts = Double(watts) }
        return snapshot
    }

    private func temperatures(_ services: [AnyObject]) -> [Double] {
        services.compactMap { service in
            // Event type 15 is temperature; its value lives in field 15 << 16.
            guard let event = IOHIDServiceClientCopyEvent(service, 15, 0, 0) else { return nil }
            let value = IOHIDEventGetFloatValue(event, 15 << 16)
            // Unpowered sensors report nonsense such as -9200.
            return value > 0 && value < 130 ? value : nil
        }
    }

    private func readCPU(_ snapshot: inout SystemSnapshot) {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        var ticks: [[UInt32]] = []
        for core in 0..<Int(count) {
            let base = core * Int(CPU_STATE_MAX)
            ticks.append((0..<Int(CPU_STATE_MAX)).map { UInt32(bitPattern: info[base + $0]) })
        }
        defer { lastTicks = ticks }
        guard lastTicks.count == ticks.count else { return }

        var busyAll = 0.0, totalAll = 0.0
        for (now, before) in zip(ticks, lastTicks) {
            let delta = zip(now, before).map { Double($0 &- $1) }
            let total = delta.reduce(0, +)
            let busy = total - delta[Int(CPU_STATE_IDLE)]
            snapshot.cores.append(total > 0 ? busy / total : 0)
            busyAll += busy
            totalAll += total
        }
        if totalAll > 0 { snapshot.cpuLoad = busyAll / totalAll }
    }

    private func readMemory(_ snapshot: inout SystemSnapshot) {
        snapshot.memoryTotal = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        if result == KERN_SUCCESS {
            // The same sum Activity Monitor calls "Memory Used": app memory, wired and compressed.
            let app = UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)
            let pages = app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
            snapshot.memoryUsed = min(snapshot.memoryTotal, pages * UInt64(vm_kernel_page_size))
        }
        var level: Int32 = 1
        var length = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &length, nil, 0) == 0 {
            snapshot.memoryPressure = Int(level)
        }
    }

    private func readGPU() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?
                .takeRetainedValue() as? [String: Any],
                  let percent = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { continue }
            best = max(best ?? 0, percent / 100)
        }
        return best
    }

    private func readDisk(_ snapshot: inout SystemSnapshot) {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys) else { return }
        snapshot.diskFree = values.volumeAvailableCapacityForImportantUsage
        snapshot.diskTotal = values.volumeTotalCapacity.map(Int64.init)
    }

    private func readBattery(_ snapshot: inout SystemSnapshot) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        func value(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
        }
        snapshot.batteryCycles = value("CycleCount") as? Int
        if let raw = value("AppleRawMaxCapacity") as? Int, let design = value("DesignCapacity") as? Int, design > 0 {
            snapshot.batteryHealth = min(100, Int((Double(raw) / Double(design) * 100).rounded()))
        }
        if snapshot.batteryTemp == nil, let hundredths = value("Temperature") as? Int {
            snapshot.batteryTemp = Double(hundredths) / 100
        }
        if let telemetry = value("PowerTelemetryData") as? [String: Any],
           let milliwatts = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, milliwatts > 0 {
            snapshot.watts = milliwatts / 1000
        }
    }

    private func readNetwork(_ snapshot: inout SystemSnapshot) {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return }
        defer { freeifaddrs(first) }
        var down: UInt64 = 0, up: UInt64 = 0
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = interface.ifa_data else { continue }
            // Physical interfaces only: tunnels and bridges would count the same traffic twice.
            guard String(cString: interface.ifa_name).hasPrefix("en") else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(counters.ifi_ibytes)
            up += UInt64(counters.ifi_obytes)
        }
        let now = Date()
        defer { lastNetwork = (down, up, now) }
        guard let last = lastNetwork else { return }
        let seconds = now.timeIntervalSince(last.at)
        // The counters are 32-bit and wrap; skip the one sample where they do.
        guard seconds > 0.2, down >= last.down, up >= last.up else { return }
        snapshot.down = Double(down - last.down) / seconds
        snapshot.up = Double(up - last.up) / seconds
    }
}

/// Reads keys from the System Management Controller: fan speeds and total power.
private final class SMC {
    private var connection: io_connect_t = 0
    private var fanCount: Int?
    private var info: [String: (size: Int, type: String, raw: [UInt8])] = [:]
    private var temperatureKeys: [String]?

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        if IOServiceOpen(service, mach_task_self_, 0, &connection) != kIOReturnSuccess { connection = 0 }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func fans() -> [SystemSnapshot.Fan] {
        if fanCount == nil { fanCount = read("FNum").flatMap { $0.bytes.first }.map(Int.init) ?? 0 }
        return (0..<min(fanCount ?? 0, 6)).compactMap { index in
            guard let rpm = float("F\(index)Ac") else { return nil }
            return .init(rpm: Double(rpm), min: Double(float("F\(index)Mn") ?? 0), max: Double(float("F\(index)Mx") ?? 0))
        }
    }

    /// Every plausible reading from the temperature keys that start with one of the prefixes.
    func temperatures(prefixes: [String]) -> [Double] {
        if temperatureKeys == nil { temperatureKeys = listKeys().filter { $0.hasPrefix("T") } }
        return (temperatureKeys ?? []).compactMap { key in
            guard prefixes.contains(where: key.hasPrefix), let value = float(key) else { return nil }
            return value > 10 && value < 130 ? Double(value) : nil
        }
    }

    /// All key names the SMC has. Several thousand calls, so it runs once.
    private func listKeys() -> [String] {
        guard let count = read("#KEY")?.bytes.reduce(0, { $0 << 8 | Int($1) }), count > 0, count < 20_000 else { return [] }
        return (0..<count).compactMap { index in
            var input = [UInt8](repeating: 0, count: 80)
            input[42] = 8  // key at index
            withUnsafeBytes(of: UInt32(index)) { input.replaceSubrange(44..<48, with: $0) }
            guard let output = call(input) else { return nil }
            return String(bytes: output[0..<4].reversed(), encoding: .ascii)
        }
    }

    func float(_ key: String) -> Float? {
        guard let value = read(key) else { return nil }
        switch value.type {
        case "flt " where value.bytes.count == 4:
            return value.bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
        case "fpe2" where value.bytes.count == 2:  // Intel Macs: 14.2 fixed point, big endian
            return Float(UInt16(value.bytes[0]) << 8 | UInt16(value.bytes[1])) / 4
        default:
            return nil
        }
    }

    // The SMC takes and returns one 80-byte struct. Offsets used here: key 0, data size 28,
    // data type 32, result 40, command 42, value bytes 48.
    private func read(_ key: String) -> (type: String, bytes: [UInt8])? {
        guard connection != 0, key.utf8.count == 4 else { return nil }
        var input = [UInt8](repeating: 0, count: 80)
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        withUnsafeBytes(of: code) { input.replaceSubrange(0..<4, with: $0) }

        if info[key] == nil {
            input[42] = 9  // read key info: it never changes, so ask once
            guard let reply = call(input) else { return nil }
            let size = Int(reply[28..<32].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard size > 0, size <= 32 else { return nil }
            info[key] = (size, String(bytes: reply[32..<36].reversed(), encoding: .ascii) ?? "", Array(reply[28..<32]))
        }
        guard let known = info[key] else { return nil }
        input.replaceSubrange(28..<32, with: known.raw)
        input[42] = 5  // read bytes
        guard let value = call(input) else { return nil }
        return (known.type, Array(value[48..<48 + known.size]))
    }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: 80)
        var size = 80
        let result = IOConnectCallStructMethod(connection, 2, input, 80, &output, &size)
        return result == kIOReturnSuccess && output[40] == 0 ? output : nil
    }
}

/// Celsius, or Fahrenheit where the Mac's region uses it.
func formatTemperature(_ celsius: Double) -> String {
    if Locale.current.measurementSystem == .us {
        return "\(Int((celsius * 9 / 5 + 32).rounded()))°F"
    }
    return "\(Int(celsius.rounded()))°"
}

func formatRate(_ bytesPerSecond: Double) -> String {
    switch bytesPerSecond {
    case ..<1000: return "0 KB/s"
    case ..<1_000_000: return String(format: "%.0f KB/s", bytesPerSecond / 1000)
    case ..<100_000_000: return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
    default: return String(format: "%.0f MB/s", bytesPerSecond / 1_000_000)
    }
}
