import Foundation
import Observation

/// A one-off question to Claude from the notch, sent through the Claude Code CLI already on this Mac.
///
/// It uses the CLI's own sign-in, so no API key is needed, and it counts toward the same usage
/// limits as any Claude Code session. The question runs with no tools, in an empty folder, and
/// is not saved as a session.
@Observable
final class QuickAsk {
    var prompt = ""
    private(set) var question = ""
    private(set) var answer = ""
    private(set) var error: String?
    private(set) var isRunning = false

    @ObservationIgnored var onAnswer: (() -> Void)?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var run = 0

    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".perch/ask")
    private static let instructions = """
    You answer quick questions inside a small panel under a Mac's notch. Reply in plain text with \
    no Markdown, as briefly as the question allows, in the language the question was asked in.
    """
    static let timeout: TimeInterval = 120

    static var cliPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return Shell.find("claude", extra: ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude"])
    }

    func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning else { return }
        guard let cli = Self.cliPath else {
            error = "The Claude Code CLI was not found on this Mac."
            return
        }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        question = text
        prompt = ""
        answer = ""
        error = nil
        isRunning = true
        run += 1
        let current = run

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Shell.run(
                cli,
                ["-p", "--no-session-persistence", "--disable-slash-commands", "--strict-mcp-config",
                 "--system-prompt", Self.instructions, "--tools", ""],
                cwd: Self.folder.path, input: text, timeout: Self.timeout,
                onStart: { process in DispatchQueue.main.async { if self.run == current { self.process = process } } }
            )
            DispatchQueue.main.async {
                guard self.run == current else { return }
                self.isRunning = false
                self.process = nil
                let output = result?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let result, result.status == 0, !output.isEmpty {
                    self.answer = output
                } else if result?.status == 15 || result?.status == 143 {
                    self.error = "No answer within \(Int(Self.timeout / 60)) minutes."
                } else {
                    self.error = output.isEmpty ? "Claude Code did not return an answer." : String(output.prefix(300))
                }
                self.onAnswer?()
            }
        }
    }

    func cancel() {
        guard isRunning else { return }
        run += 1
        process?.terminate()
        process = nil
        isRunning = false
        error = "Cancelled."
    }

    func clear() {
        cancel()
        question = ""
        answer = ""
        error = nil
    }
}
