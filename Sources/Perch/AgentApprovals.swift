import Foundation
import Observation

/// The other end of the socket: `Perch --hook`, started by Claude Code for each permission request.
/// It passes the request on stdin to the running app, waits for the answer and prints it.
enum HookClient {
    static func run() -> Int32 {
        let request = FileHandle.standardInput.readDataToEndOfFile()
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".perch/agent.sock").path

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, !request.isEmpty else { return 0 }
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { return 0 }
        withUnsafeMutablePointer(to: &address.sun_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strncpy($0, path, capacity - 1) }
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return 0 }  // Perch is not running: stay silent
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var sent = 0
        while sent < request.count {
            let n = request.withUnsafeBytes { write(fd, $0.baseAddress! + sent, request.count - sent) }
            guard n > 0 else { return 0 }
            sent += n
        }

        // Wait for the answer. No answer in time, or a closed connection, means "ask in the terminal".
        let deadline = Date().addingTimeInterval(TimeInterval(AgentApprovals.waitSeconds))
        var reply = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { break }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(left * 1000))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { break }
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { break }
            reply.append(contentsOf: chunk[0..<n])
        }
        FileHandle.standardOutput.write(reply)
        return 0
    }
}

/// Lets Claude Code permission prompts be answered from the notch.
///
/// Claude Code runs a small hook script for every `PermissionRequest`. The script starts
/// `Perch --hook`, which forwards the request over a Unix socket in ~/.perch and waits. Perch
/// answers with the decision JSON, or just closes the connection, in which case nothing is
/// printed and Claude Code shows its normal prompt. If Perch is not running the hook exits at once.
@Observable
final class AgentApprovals {
    struct Request: Identifiable {
        let id = UUID()
        let tool: String
        let summary: String
        let project: String
        let sessionID: String
        /// For file edits: the lines that would be removed and added.
        let change: Change?
        /// Identifies this exact request (tool and input), for "always allow".
        fileprivate let key: String
        fileprivate let fd: Int32

        /// Only shell commands come back identically often enough to be worth remembering.
        var canAlwaysAllow: Bool { tool == "Bash" }
    }

    struct Change {
        struct Line: Identifiable {
            let id: Int
            let added: Bool
            let text: String
        }
        let path: String
        let lines: [Line]
        let removed: Int
        let added: Int
        /// True when the change was longer than what is kept for display.
        let truncated: Bool
    }

    struct Rule: Codable, Identifiable {
        let key: String
        let tool: String
        let summary: String
        var id: String { key }
    }

    private(set) var pending: [Request] = []
    /// Requests answered "always allow": the same tool with exactly the same input passes without asking.
    private(set) var rules: [Rule] = []
    /// Called with the session id when a request is handed back to the terminal.
    @ObservationIgnored var onDeferred: ((String) -> Void)?
    /// Called when a remembered rule answered a request by itself.
    @ObservationIgnored var onAutoAllowed: ((Rule) -> Void)?
    private(set) var hookInstalled = false
    private(set) var lastError: String?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var listenFD: Int32 = -1
    @ObservationIgnored private var listenSource: DispatchSourceRead?
    @ObservationIgnored private var clients: [Int32: DispatchSourceRead] = [:]
    @ObservationIgnored private var buffers: [Int32: Data] = [:]

    private static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".perch")
    private static let socketURL = directory.appendingPathComponent("agent.sock")
    private static let hookURL = directory.appendingPathComponent("hook.sh")
    private static let settingsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    private static let rulesURL = directory.appendingPathComponent("always-allow.json")
    private static let hookMarker = ".perch/hook.sh"
    /// How long the hook waits for an answer before handing the prompt back to the terminal.
    static let waitSeconds = 60

    init() {
        hookInstalled = Self.readHookInstalled()
        if let data = FileManager.default.contents(atPath: Self.rulesURL.path),
           let saved = try? JSONDecoder().decode([Rule].self, from: data) {
            rules = saved
        }
        if hookInstalled { try? writeHookScript() }  // keeps the path right if the app was moved
        startServer()
    }

    // MARK: Answering

    /// `allow` nil hands the request back to the terminal prompt. `always` also remembers an allowed request.
    func resolve(_ request: Request, allow: Bool?, always: Bool = false) {
        // The connection may already be gone (and its descriptor reused), so only answer live requests.
        guard pending.contains(where: { $0.id == request.id }) else { return }
        if let allow {
            Self.reply(allow: allow, to: request.fd)
            if allow, always, request.canAlwaysAllow, !rules.contains(where: { $0.key == request.key }) {
                rules.append(Rule(key: request.key, tool: request.tool, summary: request.summary))
                saveRules()
            }
        } else if !request.sessionID.isEmpty {
            onDeferred?(request.sessionID)
        }
        drop(request.fd)
    }

    /// Shows or removes a request that has no connection behind it, for snapshots only.
    func showPreview(_ request: Request?) {
        pending.removeAll { $0.fd < 0 }
        if let request { pending.append(request) }
        onChange?()
    }

    func removeRule(_ rule: Rule) {
        rules.removeAll { $0.key == rule.key }
        saveRules()
    }

    func removeAllRules() {
        rules = []
        saveRules()
    }

    private func saveRules() {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        try? data.write(to: Self.rulesURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.rulesURL.path)
    }

    private static func reply(allow: Bool, to fd: Int32) {
        let decision: [String: Any] = allow
            ? ["behavior": "allow"]
            : ["behavior": "deny", "message": "Denied from the Perch notch."]
        let reply: [String: Any] = [
            "hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]
        ]
        guard var data = try? JSONSerialization.data(withJSONObject: reply) else { return }
        data.append(0x0A)
        data.withUnsafeBytes { _ = write(fd, $0.baseAddress, data.count) }
    }

    // MARK: Socket server

    private func startServer() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(Self.socketURL.path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Self.socketURL.path
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { close(fd); return }
        withUnsafeMutablePointer(to: &address.sun_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strncpy($0, path, capacity - 1) }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, listen(fd, 8) == 0 else { close(fd); return }
        chmod(path, 0o600)
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)

        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.acceptClient() }
        source.resume()
        listenSource = source
    }

    private func acceptClient() {
        let fd = accept(listenFD, nil, nil)
        guard fd >= 0 else { return }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        buffers[fd] = Data()
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.readClient(fd) }
        source.setCancelHandler { close(fd) }
        clients[fd] = source
        source.resume()
    }

    private func readClient(_ fd: Int32) {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let count = read(fd, &chunk, chunk.count)
        if count == 0 { drop(fd); return }  // the hook gave up or Claude Code moved on
        guard count > 0 else {
            if errno != EAGAIN && errno != EINTR { drop(fd) }
            return
        }
        guard buffers[fd] != nil else { return }  // request already parsed; only watching for hang-up
        buffers[fd]?.append(contentsOf: chunk[0..<count])
        guard let data = buffers[fd] else { return }
        if data.count > 4 * 1024 * 1024 { drop(fd); return }

        // The hook's input has no reliable terminator, so the request is complete once it parses.
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        buffers[fd] = nil
        guard object["hook_event_name"] as? String == "PermissionRequest",
              let tool = object["tool_name"] as? String else { drop(fd); return }

        let cwd = object["cwd"] as? String ?? ""
        let input = object["tool_input"] as? [String: Any] ?? [:]
        let key = Self.key(tool: tool, input: input)
        if let rule = rules.first(where: { $0.key == key }) {
            Self.reply(allow: true, to: fd)
            drop(fd)
            onAutoAllowed?(rule)
            return
        }
        pending.append(Request(
            tool: tool,
            summary: Self.summarize(tool: tool, input: input),
            project: cwd.isEmpty ? "" : URL(fileURLWithPath: cwd).lastPathComponent,
            sessionID: object["session_id"] as? String ?? "",
            change: Self.change(tool: tool, input: input),
            key: key,
            fd: fd
        ))
        onChange?()
    }

    private static func key(tool: String, input: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys])) ?? Data()
        return tool + "\u{1F}" + (String(data: data, encoding: .utf8) ?? "")
    }

    /// The removed and added lines of an Edit, MultiEdit or Write request.
    fileprivate static func change(tool: String, input: [String: Any]) -> Change? {
        guard let path = input["file_path"] as? String else { return nil }
        var pairs: [(String, String)] = []
        switch tool {
        case "Edit":
            guard let new = input["new_string"] as? String else { return nil }
            pairs = [(input["old_string"] as? String ?? "", new)]
        case "MultiEdit":
            for edit in input["edits"] as? [[String: Any]] ?? [] {
                pairs.append((edit["old_string"] as? String ?? "", edit["new_string"] as? String ?? ""))
            }
        case "Write":
            guard let content = input["content"] as? String else { return nil }
            pairs = [("", content)]
        default:
            return nil
        }
        guard !pairs.isEmpty else { return nil }

        let limit = 80
        var lines: [Change.Line] = []
        var removed = 0, added = 0
        func take(_ text: String, added isAdded: Bool) {
            guard !text.isEmpty else { return }
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if isAdded { added += 1 } else { removed += 1 }
                if lines.count < limit {
                    lines.append(Change.Line(id: lines.count, added: isAdded, text: String(line.prefix(200))))
                }
            }
        }
        for (old, new) in pairs {
            // Lines shared at the start and end of the two strings are context, not part of the change.
            var oldLines = old.isEmpty ? [] : old.components(separatedBy: "\n")
            var newLines = new.isEmpty ? [] : new.components(separatedBy: "\n")
            while let a = oldLines.first, let b = newLines.first, a == b { oldLines.removeFirst(); newLines.removeFirst() }
            while let a = oldLines.last, let b = newLines.last, a == b { oldLines.removeLast(); newLines.removeLast() }
            take(oldLines.joined(separator: "\n"), added: false)
            take(newLines.joined(separator: "\n"), added: true)
        }
        return Change(path: path, lines: lines, removed: removed, added: added, truncated: removed + added > lines.count)
    }

    private func drop(_ fd: Int32) {
        clients.removeValue(forKey: fd)?.cancel()
        buffers[fd] = nil
        let before = pending.count
        pending.removeAll { $0.fd == fd }
        if pending.count != before { onChange?() }
    }

    private static func summarize(tool: String, input: [String: Any]) -> String {
        for key in ["command", "file_path", "url", "pattern", "query", "prompt", "description"] {
            if let value = input[key] as? String, !value.isEmpty { return String(value.prefix(400)) }
        }
        guard !input.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return tool }
        return String(text.prefix(400))
    }

    // MARK: Hook installation

    /// Adds the hook to ~/.claude/settings.json (keeping a backup) or removes it again.
    func setHookInstalled(_ install: Bool) {
        do {
            if install { try writeHookScript() }
            try editSettings(install: install)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        hookInstalled = Self.readHookInstalled()
    }

    private func writeHookScript() throws {
        let app = Bundle.main.executablePath ?? ""
        let script = """
        #!/bin/sh
        # Installed by Perch. Forwards a Claude Code permission request to the notch and prints
        # Perch's answer. Prints nothing when Perch is not running, so the normal prompt appears.
        PERCH='\(app.replacingOccurrences(of: "'", with: "'\\''"))'
        [ -S "$HOME/.perch/agent.sock" ] && [ -x "$PERCH" ] || exit 0
        exec "$PERCH" --hook

        """
        try script.write(to: Self.hookURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Self.hookURL.path)
    }

    private func editSettings(install: Bool) throws {
        let fm = FileManager.default
        var root: [String: Any] = [:]
        if let data = fm.contents(atPath: Self.settingsURL.path) {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(domain: "Perch", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "~/.claude/settings.json is not a JSON object; left untouched."
                ])
            }
            root = parsed
            let backup = Self.settingsURL.appendingPathExtension("perch-backup")
            if !fm.fileExists(atPath: backup.path) { try data.write(to: backup) }
        } else if !install {
            return
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var entries = (hooks["PermissionRequest"] as? [[String: Any]] ?? []).filter { !Self.isOurs($0) }
        if install {
            entries.append([
                "matcher": "*",
                "hooks": [[
                    "type": "command",
                    "command": "\"$HOME/\(Self.hookMarker)\"",
                    "timeout": Self.waitSeconds + 15,
                ]],
            ])
        }
        hooks["PermissionRequest"] = entries.isEmpty ? nil : entries
        root["hooks"] = hooks.isEmpty ? nil : hooks

        try fm.createDirectory(at: Self.settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: Self.settingsURL, options: .atomic)
    }

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(hookMarker) == true }
    }

    private static func readHookInstalled() -> Bool {
        guard let data = FileManager.default.contents(atPath: settingsURL.path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any],
              let entries = hooks["PermissionRequest"] as? [[String: Any]] else { return false }
        return entries.contains(where: isOurs)
    }
}

extension AgentApprovals.Request {
    /// A made-up edit request with no connection behind it, used to snapshot the change preview.
    static var preview: AgentApprovals.Request? {
        let input: [String: Any] = [
            "file_path": "/Users/me/app/src/checkout.ts",
            "old_string": "const total = items.length * price\nreturn total",
            "new_string": "const total = items.reduce((sum, item) => sum + item.price * item.qty, 0)\nif (total < 0) throw new Error(\"negative total\")\nreturn total",
        ]
        return AgentApprovals.Request(tool: "Edit", summary: "/Users/me/app/src/checkout.ts", project: "app",
                                      sessionID: "", change: AgentApprovals.change(tool: "Edit", input: input),
                                      key: "", fd: -1)
    }
}
