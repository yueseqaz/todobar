// [INPUT]: 依赖 Foundation、Combine 与 AppKit 提供时钟、偏好与唤醒事件
// [OUTPUT]: 提供 PomodoroMode、PomodoroState 与 PomodoroSession
// [POS]: Sources 中的番茄钟状态机；由应用持有，独立于面板生命周期
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import Foundation
import Combine
import AppKit

enum PomodoroMode: String, Codable, CaseIterable {
    case focus
    case shortBreak
    case longBreak

    var duration: TimeInterval {
        switch self {
        case .focus: return 25 * 60
        case .shortBreak: return 5 * 60
        case .longBreak: return 15 * 60
        }
    }
}

enum PomodoroState: String, Codable {
    case idle
    case running
    case paused
    case completed
}

@MainActor
final class PomodoroSession: ObservableObject {
    @Published private(set) var mode: PomodoroMode = .focus
    @Published private(set) var state: PomodoroState = .idle
    @Published private(set) var remainingSeconds = Int(PomodoroMode.focus.duration)
    @Published private(set) var completedFocusSessions = 0

    private static let storageKey = "TodoBar.pomodoro.session"
    private static let focusesPerLongBreak = 4
    private let defaults: UserDefaults
    private let now: () -> Date
    private let automaticallyTicks: Bool
    private let onCompletion: () -> Void
    private var remainingDuration = PomodoroMode.focus.duration
    private var deadline: Date?
    private var timer: Timer?
    private var subscriptions = Set<AnyCancellable>()

    var progress: Double {
        min(max(1 - remainingDuration / mode.duration, 0), 1)
    }

    var nextMode: PomodoroMode {
        guard mode == .focus else { return .focus }
        return completedFocusSessions > 0 && completedFocusSessions % Self.focusesPerLongBreak == 0
            ? .longBreak : .shortBreak
    }

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        automaticallyTicks: Bool = true,
        onCompletion: @escaping () -> Void = { NSSound.beep() }
    ) {
        self.defaults = defaults
        self.now = now
        self.automaticallyTicks = automaticallyTicks
        self.onCompletion = onCompletion
        restore()
        refresh()
        if automaticallyTicks {
            observeClockChanges()
            scheduleTimerIfNeeded()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        if state == .running {
            refresh()
            return
        }
        guard state == .idle || state == .paused else { return }
        deadline = now().addingTimeInterval(remainingDuration)
        state = .running
        persist()
        scheduleTimerIfNeeded()
    }

    func pause() {
        refresh()
        guard state == .running else { return }
        deadline = nil
        state = .paused
        stopTimer()
        persist()
    }

    func reset() {
        stopTimer()
        deadline = nil
        remainingDuration = mode.duration
        remainingSeconds = Int(mode.duration)
        state = .idle
        persist()
    }

    func selectMode(_ mode: PomodoroMode) {
        guard self.mode != mode else { return }
        self.mode = mode
        reset()
    }

    func startNextSession() {
        guard state == .completed else { return }
        selectMode(nextMode)
        start()
    }

    func refresh() {
        guard state == .running, let deadline else { return }
        let currentDate = now()
        let remaining = deadline.timeIntervalSince(currentDate)
        if remaining <= 0 {
            complete()
            return
        }
        // A backward clock correction cannot extend a session beyond its
        // last known remaining duration when its deadline becomes implausible.
        if remaining > mode.duration {
            self.deadline = currentDate.addingTimeInterval(remainingDuration)
            persist()
        } else {
            remainingDuration = remaining
        }
        remainingSeconds = Int(ceil(remainingDuration))
    }

    private func complete() {
        stopTimer()
        deadline = nil
        remainingDuration = 0
        remainingSeconds = 0
        if mode == .focus && completedFocusSessions < Int.max {
            completedFocusSessions += 1
        }
        state = .completed
        // Persist before feedback so a restart cannot deliver completion twice.
        persist()
        onCompletion()
    }

    private func scheduleTimerIfNeeded() {
        guard automaticallyTicks, state == .running, timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        timer.tolerance = 0.1
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func observeClockChanges() {
        NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
    }

    private func persist() {
        let snapshot = Snapshot(
            version: Snapshot.currentVersion,
            mode: mode,
            state: state,
            remainingDuration: remainingDuration,
            deadline: deadline,
            completedFocusSessions: completedFocusSessions
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private func restore() {
        guard defaults.object(forKey: Self.storageKey) != nil else { return }
        guard let data = defaults.data(forKey: Self.storageKey),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data), snapshot.isValid else {
            defaults.removeObject(forKey: Self.storageKey)
            return
        }
        mode = snapshot.mode
        state = snapshot.state
        remainingDuration = snapshot.remainingDuration
        remainingSeconds = Int(ceil(snapshot.remainingDuration))
        deadline = snapshot.deadline
        completedFocusSessions = snapshot.completedFocusSessions
    }

    private struct Snapshot: Codable {
        static let currentVersion = 1
        let version: Int
        let mode: PomodoroMode
        let state: PomodoroState
        let remainingDuration: TimeInterval
        let deadline: Date?
        let completedFocusSessions: Int

        var isValid: Bool {
            guard version == Self.currentVersion,
                  remainingDuration.isFinite,
                  (0...mode.duration).contains(remainingDuration),
                  completedFocusSessions >= 0 else { return false }
            switch state {
            case .idle:
                return deadline == nil && remainingDuration == mode.duration
            case .running:
                return remainingDuration > 0 && deadline?.timeIntervalSinceReferenceDate.isFinite == true
            case .paused:
                return deadline == nil && remainingDuration > 0
            case .completed:
                return deadline == nil && remainingDuration == 0
            }
        }
    }
}
