import AppKit
import Observation

/// A countdown that can also loop as a Pomodoro (25 minutes of focus, 5 of rest).
@Observable
final class FocusTimer {
    enum Phase { case focus, rest }

    static let focusLength: TimeInterval = 25 * 60
    static let restLength: TimeInterval = 5 * 60

    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?
    private(set) var total: TimeInterval = 0
    private(set) var isPomodoro = false
    private(set) var phase: Phase = .focus
    private(set) var completedRounds = 0

    @ObservationIgnored var onFinish: (() -> Void)?
    @ObservationIgnored private var completion: Timer?

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isActive: Bool { isRunning || isPaused }

    var label: String {
        guard isPomodoro else { return "Timer" }
        return phase == .focus ? "Focus" : "Break"
    }

    func remaining(at date: Date = Date()) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    func progress(at date: Date = Date()) -> Double {
        total > 0 ? 1 - remaining(at: date) / total : 0
    }

    func start(minutes: Double) {
        isPomodoro = false
        phase = .focus
        begin(minutes * 60)
    }

    func startPomodoro() {
        isPomodoro = true
        phase = .focus
        completedRounds = 0
        begin(Self.focusLength)
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        completion?.invalidate()
    }

    func resume() {
        guard let pausedRemaining else { return }
        self.pausedRemaining = nil
        schedule(pausedRemaining)
    }

    func stop() {
        completion?.invalidate()
        completion = nil
        endDate = nil
        pausedRemaining = nil
        isPomodoro = false
    }

    private func begin(_ length: TimeInterval) {
        pausedRemaining = nil
        total = length
        schedule(length)
    }

    private func schedule(_ length: TimeInterval) {
        endDate = Date().addingTimeInterval(length)
        completion?.invalidate()
        let timer = Timer(timeInterval: length, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        completion = timer
    }

    private func finish() {
        NSSound(named: "Glass")?.play()
        if isPomodoro {
            if phase == .focus { completedRounds += 1 }
            phase = phase == .focus ? .rest : .focus
            begin(phase == .focus ? Self.focusLength : Self.restLength)
        } else {
            stop()
        }
        onFinish?()
    }
}
