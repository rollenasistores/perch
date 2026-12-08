import Foundation
import Observation

/// One Claude Code session, as far as its transcript shows.
struct AgentSession: Identifiable, Equatable {
    enum State: Equatable {
        /// Claude is thinking or running a tool.
        case working
        /// A permission prompt is waiting, in the notch or in the terminal.
        case needsYou
        /// Claude finished its turn and is waiting for the next prompt.
        case done
        /// Nothing has happened for a while and the last turn never finished (closed or interrupted).
        case idle
    }

    let id: String
    var project: String
    var cwd: String
    var branch: String
    var title: String
    var state: State
    var updated: Date
}

/// The recent Claude Code sessions on this Mac, read from the transcripts in ~/.claude/projects.
///
/// No hook is involved: a session is "working" while the last entry of its transcript is a prompt,
/// a tool call or a tool result, and "done" once it is a finished reply. The transcript cannot show
/// whether the terminal is still open.
@Observable
final class AgentSessions {
    private(set) var sessions: [AgentSession] = []

    /// Called when a session that was seen working for a while finishes its turn.
    @ObservationIgnored var onFinish: ((AgentSession) -> Void)?
    /// Sessions with a permission prompt in the notch right now.
    @ObservationIgnored var pendingApprovals: () -> Set<String> = { [] }

    @ObservationIgnored private let scanner = SessionScanner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var workingSince: [String: Date] = [:]
    /// Sessions whose prompt was sent back to the terminal, with the transcript time at that moment.
    @ObservationIgnored private var deferred: [String: Date?] = [:]
    @ObservationIgnored private var primed = false

    /// A finished turn pops out only if the work took at least this long.
    static let notifyAfter: TimeInterval = 30

    init() {
        refresh()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    var active: Int { sessions.filter { $0.state == .working || $0.state == .needsYou }.count }

    func markDeferred(_ id: String) {
        deferred[id] = .some(sessions.first { $0.id == id }?.updated)
        refresh()
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        scanner.scan { [weak self] found in
            guard let self else { return }
            self.scanning = false
            self.apply(found)
        }
    }

    private func apply(_ found: [AgentSession]) {
        let asking = pendingApprovals()
        let now = Date()
        var result = found
        for index in result.indices {
            let id = result[index].id
            if let stamp = deferred[id] {
                // The terminal prompt is over once the transcript moves on.
                if stamp != result[index].updated || result[index].state == .done { deferred[id] = nil }
            }
            if result[index].state == .working, asking.contains(id) || deferred[id] != nil {
                result[index].state = .needsYou
            }
        }

        for session in result {
            switch session.state {
            case .working, .needsYou:
                if workingSince[session.id] == nil { workingSince[session.id] = primed ? now : session.updated }
            case .done:
                if let since = workingSince.removeValue(forKey: session.id), primed,
                   now.timeIntervalSince(since) >= Self.notifyAfter {
                    onFinish?(session)
                }
            case .idle:
                workingSince[session.id] = nil
            }
        }
        primed = true
        if sessions != result { sessions = result }
    }
}

private final class SessionScanner {
    private struct Cached {
        let modified: Date
        let size: Int
        var session: AgentSession
    }

    private let queue = DispatchQueue(label: "dev.perch.sessions", qos: .utility)
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    private var cache: [String: Cached] = [:]
    /// Sessions untouched for longer than this are not listed.
    private let window: TimeInterval = 12 * 3600
    /// A turn that has not moved for this long is treated as abandoned.
    private let stale: TimeInterval = 15 * 60
    private let tailBytes = 768 * 1024

    func scan(completion: @escaping ([AgentSession]) -> Void) {
        queue.async {
            let sessions = self.run()
            DispatchQueue.main.async { completion(sessions) }
        }
    }

    private func run() -> [AgentSession] {
        let fm = FileManager.default
        let now = Date()
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        var seen: Set<String> = []
        var result: [AgentSession] = []

        // Only the top level of each project folder: deeper files belong to subagents.
        for folder in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
            where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: keys),
                      let modified = values.contentModificationDate,
                      now.timeIntervalSince(modified) < window,
                      let size = values.fileSize else { continue }
                seen.insert(url.path)
                if let cached = cache[url.path], cached.modified == modified, cached.size == size {
                    result.append(cached.session)
                    continue
                }
                guard let session = read(url, modified: modified) else { continue }
                cache[url.path] = Cached(modified: modified, size: size, session: session)
                result.append(session)
            }
        }
        cache = cache.filter { seen.contains($0.key) }

        for index in result.indices where result[index].state == .working
            && now.timeIntervalSince(result[index].updated) > stale {
            result[index].state = .idle
        }
        return result.sorted { $0.updated > $1.updated }
    }

    private func read(_ url: URL, modified: Date) -> AgentSession? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil,
              let data = try? handle.readToEnd(), !data.isEmpty else { return nil }

        var session = AgentSession(
            id: url.deletingPathExtension().lastPathComponent,
            project: "", cwd: "", branch: "", title: "", state: .idle, updated: modified
        )
        var state: AgentSession.State?
        var prompt = ""

        // Walk the lines backwards until the state, the folder and a title are all known.
        var end = data.endIndex
        while end > data.startIndex {
            let lineStart = data[..<end].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
            let line = data[lineStart..<end]
            end = lineStart > data.startIndex ? lineStart - 1 : data.startIndex
            if lineStart == data.startIndex, start > 0 { break }  // first line of the tail may be cut
            guard !line.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let type = object["type"] as? String else { continue }

            switch type {
            case "ai-title":
                if session.title.isEmpty { session.title = object["aiTitle"] as? String ?? "" }
            case "last-prompt":
                if prompt.isEmpty { prompt = object["lastPrompt"] as? String ?? "" }
            case "user", "assistant":
                guard object["isSidechain"] as? Bool != true else { continue }
                if session.cwd.isEmpty {
                    session.cwd = object["cwd"] as? String ?? ""
                    session.branch = object["gitBranch"] as? String ?? ""
                }
                if state == nil { state = Self.state(type: type, object: object) }
            default:
                break
            }
            if state != nil, !session.cwd.isEmpty, !session.title.isEmpty { break }
        }

        guard let state, !session.cwd.isEmpty else { return nil }
        session.state = state
        session.project = URL(fileURLWithPath: session.cwd).lastPathComponent
        if session.title.isEmpty { session.title = prompt }
        session.title = String(session.title.split(whereSeparator: \.isNewline).first ?? "").trimmingCharacters(in: .whitespaces)
        if session.branch == "HEAD" { session.branch = "" }
        return session
    }

    private static func state(type: String, object: [String: Any]) -> AgentSession.State {
        let message = object["message"] as? [String: Any] ?? [:]
        if type == "assistant" {
            if object["isApiErrorMessage"] as? Bool == true { return .done }
            switch message["stop_reason"] as? String {
            case "end_turn", "stop_sequence", "max_tokens", "refusal": return .done
            default: return .working
            }
        }
        // A user entry is a prompt or a tool result; either way Claude is up next, unless it was interrupted.
        var text = message["content"] as? String ?? ""
        for block in message["content"] as? [[String: Any]] ?? [] {
            if let part = block["text"] as? String { text += part }
        }
        return text.contains("[Request interrupted") ? .idle : .working
    }
}
