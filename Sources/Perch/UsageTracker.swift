import Foundation
import Observation

struct UsageTotals: Equatable {
    var input = 0
    var output = 0
    var cacheWrite = 0
    var cacheRead = 0

    var total: Int { input + output + cacheWrite + cacheRead }

    static func + (a: UsageTotals, b: UsageTotals) -> UsageTotals {
        UsageTotals(input: a.input + b.input, output: a.output + b.output,
                    cacheWrite: a.cacheWrite + b.cacheWrite, cacheRead: a.cacheRead + b.cacheRead)
    }
}

struct UsageSummary: Equatable {
    struct Day: Equatable, Identifiable {
        let date: Date
        let total: Int
        var id: Date { date }
    }

    var today = UsageTotals()
    var todayMessages = 0
    /// What today's and this session's tokens would cost at API list prices, in US dollars.
    var todayCost = 0.0
    var sessionCost = 0.0
    /// True when some responses came from a model with no known price, so the cost is a lower bound.
    var costIncomplete = false
    /// Tokens in the current 5-hour session, if one is active.
    var session: UsageTotals?
    var sessionEnds: Date?
    var days: [Day] = []
    var hasLogs = false
}

/// Token usage read from Claude Code's local transcripts in ~/.claude/projects.
///
/// Sessions follow the 5-hour windows Claude Code limits are counted in: a session starts at the
/// hour of the first message and lasts five hours. The logs do not contain the limit itself.
@Observable
final class UsageTracker {
    private(set) var summary = UsageSummary()
    private(set) var lastUpdated: Date?

    @ObservationIgnored var onUpdate: ((UsageSummary) -> Void)?
    @ObservationIgnored private let scanner = UsageScanner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scanning = false

    init() {
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        scanner.scan { [weak self] summary in
            guard let self else { return }
            self.scanning = false
            if self.summary != summary { self.summary = summary }
            self.lastUpdated = Date()
            self.onUpdate?(summary)
        }
    }
}

/// Reads the transcripts incrementally: each file is only read from where the last scan stopped.
private final class UsageScanner {
    private struct Entry {
        let date: Date
        let totals: UsageTotals
        /// Nil when the model's price is not known.
        let cost: Double?
    }

    private let queue = DispatchQueue(label: "dev.perch.usage", qos: .utility)
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    private var offsets: [String: UInt64] = [:]
    private var entries: [String: Entry] = [:]
    private let needle = Data("\"usage\"".utf8)
    private let window: TimeInterval = 8 * 24 * 3600

    private let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let plain = ISO8601DateFormatter()

    func scan(completion: @escaping (UsageSummary) -> Void) {
        queue.async {
            let summary = self.run()
            DispatchQueue.main.async { completion(summary) }
        }
    }

    private func run() -> UsageSummary {
        let now = Date()
        let cutoff = now.addingTimeInterval(-window)
        let fm = FileManager.default
        var hasLogs = false

        if let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
            for case let url as URL in walker where url.pathExtension == "jsonl" {
                hasLogs = true
                guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let modified = values.contentModificationDate, modified >= cutoff,
                      let size = values.fileSize else { continue }
                read(url, size: UInt64(size), cutoff: cutoff)
            }
        }
        entries = entries.filter { $0.value.date >= cutoff }
        return summarize(now: now, hasLogs: hasLogs)
    }

    private func read(_ url: URL, size: UInt64, cutoff: Date) {
        var offset = offsets[url.path] ?? 0
        if size < offset { offset = 0 }  // file was replaced
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return }

        // Read in chunks so a large transcript never sits in memory whole. Only complete lines
        // are consumed; a half-written last line is picked up by the next scan.
        var carry = Data()
        var consumed = offset
        while true {
            let chunk = autoreleasepool { try? handle.read(upToCount: 4 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            var buffer = carry
            buffer.append(chunk)
            guard let lastNewline = buffer.lastIndex(of: 0x0A) else {
                carry = buffer
                continue
            }
            var lineStart = buffer.startIndex
            while lineStart <= lastNewline {
                let lineEnd = buffer[lineStart...].firstIndex(of: 0x0A) ?? lastNewline
                let line = buffer[lineStart..<lineEnd]
                lineStart = lineEnd + 1
                if line.range(of: needle) != nil { parse(line, cutoff: cutoff) }
            }
            consumed += UInt64(lastNewline - buffer.startIndex + 1)
            carry = Data(buffer[(lastNewline + 1)...])
        }
        offsets[url.path] = consumed
    }

    private func parse(_ line: Data, cutoff: Date) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let stamp = object["timestamp"] as? String,
              let date = withFraction.date(from: stamp) ?? plain.date(from: stamp),
              date >= cutoff else { return }

        // One response is logged several times (once per content block) with the same usage,
        // so entries are keyed by message id and the latest copy wins.
        let id = (message["id"] as? String) ?? (object["uuid"] as? String) ?? UUID().uuidString
        let totals = UsageTotals(
            input: usage["input_tokens"] as? Int ?? 0,
            output: usage["output_tokens"] as? Int ?? 0,
            cacheWrite: usage["cache_creation_input_tokens"] as? Int ?? 0,
            cacheRead: usage["cache_read_input_tokens"] as? Int ?? 0
        )
        guard totals.total > 0 else { return }  // synthetic entries (errors, interruptions)
        let breakdown = usage["cache_creation"] as? [String: Any]
        let oneHour = breakdown?["ephemeral_1h_input_tokens"] as? Int ?? 0
        entries[id] = Entry(date: date, totals: totals, cost: ModelPrice.find(message["model"] as? String ?? "").map {
            $0.cost(totals, cacheWriteOneHour: min(oneHour, totals.cacheWrite))
        })
    }

    private func summarize(now: Date, hasLogs: Bool) -> UsageSummary {
        var summary = UsageSummary()
        summary.hasLogs = hasLogs
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let sorted = entries.values.sorted { $0.date < $1.date }

        var perDay: [Date: Int] = [:]
        for entry in sorted {
            let day = calendar.startOfDay(for: entry.date)
            perDay[day, default: 0] += entry.totals.total
            if day == startOfToday {
                summary.today = summary.today + entry.totals
                summary.todayMessages += 1
                if let cost = entry.cost { summary.todayCost += cost } else { summary.costIncomplete = true }
            }
        }
        summary.days = (0..<7).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: startOfToday).map {
                UsageSummary.Day(date: $0, total: perDay[$0] ?? 0)
            }
        }

        // Walk the 5-hour sessions; the last one counts only if it is still running.
        let sessionLength: TimeInterval = 5 * 3600
        var start: Date?
        var totals = UsageTotals()
        var cost = 0.0
        for entry in sorted {
            if let current = start, entry.date < current.addingTimeInterval(sessionLength) {
                totals = totals + entry.totals
                cost += entry.cost ?? 0
            } else {
                let hour = calendar.dateInterval(of: .hour, for: entry.date)?.start ?? entry.date
                start = hour
                totals = entry.totals
                cost = entry.cost ?? 0
            }
        }
        if let start, now < start.addingTimeInterval(sessionLength) {
            summary.session = totals
            summary.sessionCost = cost
            summary.sessionEnds = start.addingTimeInterval(sessionLength)
        }
        return summary
    }
}

func formatTokens(_ value: Int) -> String {
    let v = Double(value)
    switch value {
    case 1_000_000_000...: return String(format: "%.2fB", v / 1_000_000_000)
    case 1_000_000...: return String(format: "%.1fM", v / 1_000_000)
    case 1_000...: return String(format: "%.1fK", v / 1_000)
    default: return "\(value)"
    }
}

/// API list prices in US dollars per million tokens (Anthropic first-party rates, as of November 2026).
/// Cache writes cost 1.25x the input price for the 5-minute cache and 2x for the 1-hour cache.
/// Cache reads are 0.1x the input price unless a model lists its own rate.
struct ModelPrice {
    let input: Double
    let output: Double
    let cacheRead: Double

    init(_ input: Double, _ output: Double, cacheRead: Double? = nil) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead ?? input * 0.1
    }

    func cost(_ totals: UsageTotals, cacheWriteOneHour: Int) -> Double {
        let fiveMinute = Double(totals.cacheWrite - cacheWriteOneHour)
        let dollars = Double(totals.input) * input
            + Double(totals.output) * output
            + fiveMinute * input * 1.25
            + Double(cacheWriteOneHour) * input * 2
            + Double(totals.cacheRead) * cacheRead
        return dollars / 1_000_000
    }

    /// Longest prefix first, so "claude-opus-5-5" is not priced as "claude-opus-5".
    private static let table: [(String, ModelPrice)] = [
        ("claude-fable-5-2", ModelPrice(8, 40, cacheRead: 0.2)),
        ("claude-mythos-5-2", ModelPrice(8, 40, cacheRead: 0.2)),
        ("claude-fable-5", ModelPrice(10, 50)),
        ("claude-mythos-5", ModelPrice(10, 50)),
        ("claude-opus-5-5", ModelPrice(4, 20, cacheRead: 0.2)),
        ("claude-opus-5", ModelPrice(5, 25)),
        ("claude-opus-4-8", ModelPrice(5, 25)),
        ("claude-opus-4-7", ModelPrice(5, 25)),
        ("claude-opus-4-6", ModelPrice(5, 25)),
        ("claude-sonnet-5-5", ModelPrice(2, 10, cacheRead: 0.1)),
        ("claude-sonnet-5", ModelPrice(2, 10)),
        ("claude-sonnet-4-6", ModelPrice(3, 15)),
        ("claude-haiku-5-5", ModelPrice(0.1, 0.5)),
        ("claude-haiku-4-5", ModelPrice(1, 5)),
    ]

    static func find(_ model: String) -> ModelPrice? {
        table.first { model.hasPrefix($0.0) }?.1
    }
}

func formatDollars(_ value: Double) -> String {
    value >= 100 ? String(format: "$%.0f", value) : String(format: "$%.2f", value)
}
