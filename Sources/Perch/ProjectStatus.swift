import Foundation
import Observation

/// Runs a command-line tool and returns what it printed, or nil if it failed or took too long.
enum Shell {
    static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    static func find(_ tool: String, extra: [String] = []) -> String? {
        (extra + searchPath.map { "\($0)/\(tool)" }).first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func run(_ path: String, _ arguments: [String], cwd: String? = nil, input: String? = nil,
                    timeout: TimeInterval = 10, onStart: ((Process) -> Void)? = nil) -> (status: Int32, output: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath.joined(separator: ":")
        environment["GIT_OPTIONAL_LOCKS"] = "0"  // never take the index lock away from a running git
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let output = Pipe()
        let stdin = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = stdin
        do { try process.run() } catch { return nil }
        onStart?(process)
        if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
        try? stdin.fileHandleForWriting.close()

        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

/// Git, pull-request checks and dev servers of one project folder.
struct ProjectInfo: Equatable {
    enum Checks: Equatable {
        case passing, failing, running
    }

    struct Server: Equatable, Identifiable {
        let port: Int
        let command: String
        var id: Int { port }
    }

    var cwd = ""
    var isRepo = false
    var branch = ""
    var changed = 0
    var ahead = 0
    var behind = 0
    /// Nil when there is no pull request for the branch, or `gh` is not installed or signed in.
    var pullRequest: Int?
    var checks: Checks?
    var failingCheck = ""
    var servers: [Server] = []
}

/// Looks up `ProjectInfo` for the folder shown in the notch. Only runs while that tab is on screen.
@Observable
final class ProjectStatus {
    private(set) var info = ProjectInfo()
    private(set) var loading = false

    @ObservationIgnored private let queue = DispatchQueue(label: "dev.perch.project", qos: .utility)
    @ObservationIgnored private var checksCache: [String: (at: Date, number: Int?, checks: ProjectInfo.Checks?, failing: String)] = [:]
    @ObservationIgnored private var requested = ""

    func refresh(cwd: String) {
        guard !cwd.isEmpty else { return }
        if info.cwd != cwd { info = ProjectInfo(cwd: cwd) }
        guard !loading || requested != cwd else { return }
        requested = cwd
        loading = true
        queue.async {
            let result = self.load(cwd)
            DispatchQueue.main.async {
                guard self.requested == cwd else { return }
                self.loading = false
                if self.info != result { self.info = result }
            }
        }
    }

    private func load(_ cwd: String) -> ProjectInfo {
        var info = ProjectInfo(cwd: cwd)
        info.servers = Self.servers(in: cwd)

        guard let git = Shell.find("git"),
              let status = Shell.run(git, ["-C", cwd, "status", "--porcelain=v2", "--branch"]),
              status.status == 0 else { return info }
        info.isRepo = true
        for line in status.output.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") {
                info.branch = String(line.dropFirst("# branch.head ".count))
            } else if line.hasPrefix("# branch.ab ") {
                let parts = line.split(separator: " ")
                if parts.count >= 4 {
                    info.ahead = abs(Int(parts[2]) ?? 0)
                    info.behind = abs(Int(parts[3]) ?? 0)
                }
            } else if !line.hasPrefix("#") {
                info.changed += 1
            }
        }
        if info.branch == "(detached)" { info.branch = "detached" }

        // GitHub is asked at most once a minute per branch.
        let key = cwd + "\u{1F}" + info.branch
        if let cached = checksCache[key], Date().timeIntervalSince(cached.at) < 60 {
            (info.pullRequest, info.checks, info.failingCheck) = (cached.number, cached.checks, cached.failing)
        } else {
            Self.loadChecks(into: &info)
            checksCache[key] = (Date(), info.pullRequest, info.checks, info.failingCheck)
        }
        return info
    }

    private static func loadChecks(into info: inout ProjectInfo) {
        guard let gh = Shell.find("gh"),
              let result = Shell.run(gh, ["pr", "view", "--json", "number,statusCheckRollup"], cwd: info.cwd, timeout: 15),
              result.status == 0,
              let object = try? JSONSerialization.jsonObject(with: Data(result.output.utf8)) as? [String: Any],
              let number = object["number"] as? Int else { return }
        info.pullRequest = number
        let rollup = object["statusCheckRollup"] as? [[String: Any]] ?? []
        guard !rollup.isEmpty else { return }
        var running = false
        for check in rollup {
            // Check runs carry status + conclusion; commit statuses carry state.
            let name = check["name"] as? String ?? check["context"] as? String ?? "check"
            let verdict = ((check["conclusion"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? check["state"] as? String ?? "").uppercased()
            switch verdict {
            case "SUCCESS", "NEUTRAL", "SKIPPED": continue
            case "FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE":
                info.checks = .failing
                info.failingCheck = name
                return
            default: running = true
            }
        }
        info.checks = running ? .running : .passing
    }

    /// TCP ports being listened on by processes started inside the project folder.
    private static func servers(in cwd: String) -> [ProjectInfo.Server] {
        guard let lsof = Shell.find("lsof"),
              let listening = Shell.run(lsof, ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"], timeout: 6) else { return [] }
        var ports: [Int32: (command: String, ports: Set<Int>)] = [:]
        var pid: Int32 = 0
        for line in listening.output.split(separator: "\n") {
            guard let kind = line.first else { continue }
            let value = line.dropFirst()
            switch kind {
            case "p": pid = Int32(value) ?? 0
            case "c": ports[pid, default: ("", [])].command = String(value)
            case "n":
                if let port = value.split(separator: ":").last.flatMap({ Int($0) }) {
                    ports[pid, default: ("", [])].ports.insert(port)
                }
            default: break
            }
        }
        guard !ports.isEmpty,
              let folders = Shell.run(lsof, ["-a", "-d", "cwd", "-Fpn", "-p", ports.keys.map(String.init).joined(separator: ",")],
                                      timeout: 6) else { return [] }
        var servers: [ProjectInfo.Server] = []
        pid = 0
        for line in folders.output.split(separator: "\n") {
            guard let kind = line.first else { continue }
            if kind == "p" { pid = Int32(line.dropFirst()) ?? 0; continue }
            guard kind == "n", let entry = ports[pid] else { continue }
            let folder = String(line.dropFirst())
            guard folder == cwd || folder.hasPrefix(cwd + "/") else { continue }
            servers += entry.ports.map { ProjectInfo.Server(port: $0, command: entry.command) }
        }
        var unique: [Int: ProjectInfo.Server] = [:]
        for server in servers { unique[server.port] = server }
        return unique.values.sorted { $0.port < $1.port }
    }
}
