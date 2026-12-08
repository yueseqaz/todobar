// [INPUT]: 依赖 PomodoroSession、独立偏好域与可推进时钟
// [OUTPUT]: 提供计时、暂停、阶段轮换、恢复与存储校验断言
// [POS]: Tests 中的番茄钟状态机回归测试；不依赖真实等待
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import Foundation

@MainActor
enum PomodoroSessionTests {
    static func run() throws {
        let suite = "TodoBar.PomodoroTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let storageKey = "TodoBar.pomodoro.session"
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var completions = 0

        func makeSession() -> PomodoroSession {
            PomodoroSession(
                defaults: defaults,
                now: { now },
                automaticallyTicks: false,
                onCompletion: { completions += 1 }
            )
        }

        func freshSession() -> PomodoroSession {
            defaults.removePersistentDomain(forName: suite)
            completions = 0
            return makeSession()
        }

        let session = freshSession()
        precondition(session.mode == .focus && session.state == .idle)
        precondition(session.remainingSeconds == 1500 && session.progress == 0)
        precondition(session.completedFocusSessions == 0 && session.nextMode == .shortBreak)
        session.start()
        now.addTimeInterval(10.25)
        session.refresh()
        precondition(session.state == .running && session.remainingSeconds == 1490)
        precondition(abs(session.progress - 10.25 / 1500) < 0.000_001)
        session.pause()
        precondition(session.state == .paused && session.remainingSeconds == 1490)
        let pausedProgress = session.progress
        now.addTimeInterval(500)
        session.refresh()
        precondition(session.remainingSeconds == 1490 && session.progress == pausedProgress,
                     "A paused timer must ignore elapsed wall-clock time")
        session.start()
        now.addTimeInterval(1489.5)
        session.refresh()
        precondition(session.remainingSeconds == 1 && session.state == .running,
                     "Ceiling fractional seconds prevents early completion")
        now.addTimeInterval(0.25)
        session.refresh()
        precondition(session.state == .completed && session.remainingSeconds == 0 && session.progress == 1)
        precondition(session.completedFocusSessions == 1 && completions == 1)
        session.refresh()
        session.pause()
        session.start()
        precondition(session.state == .completed && session.completedFocusSessions == 1 && completions == 1,
                     "Repeated refresh and stale actions must not complete the same session twice")
        let completedRestore = makeSession()
        precondition(completedRestore.state == .completed && completedRestore.completedFocusSessions == 1)
        precondition(completions == 1, "Restoring an acknowledged completion must remain quiet")
        session.reset()
        precondition(session.state == .idle && session.remainingSeconds == 1500)
        precondition(session.completedFocusSessions == 1, "Resetting a timer preserves completed focus sessions")
        session.start()
        now.addTimeInterval(1)
        session.refresh()
        session.selectMode(.focus)
        precondition(session.state == .running && session.remainingSeconds == 1499,
                     "Selecting the current mode must not reset a running timer")
        session.selectMode(.shortBreak)
        precondition(session.state == .idle && session.remainingSeconds == 300 && session.progress == 0)
        session.selectMode(.longBreak)
        precondition(session.remainingSeconds == 900)
        print("PASS: pomodoro defaults, fractional pause/resume, completion deduplication, reset, explicit mode selection")

        let cycle = freshSession()
        cycle.startNextSession()
        precondition(cycle.state == .idle, "Next-session actions must not abandon an unfinished session")
        for completed in 1...4 {
            cycle.start()
            now.addTimeInterval(PomodoroMode.focus.duration)
            cycle.refresh()
            let expectedBreak: PomodoroMode = completed == 4 ? .longBreak : .shortBreak
            precondition(cycle.state == .completed && cycle.completedFocusSessions == completed)
            precondition(cycle.mode == .focus && cycle.nextMode == expectedBreak)
            cycle.startNextSession()
            precondition(cycle.state == .running && cycle.mode == expectedBreak)
            now.addTimeInterval(expectedBreak.duration)
            cycle.refresh()
            precondition(cycle.state == .completed && cycle.completedFocusSessions == completed)
            precondition(cycle.nextMode == .focus, "A break must return to focus without incrementing the focus count")
            cycle.startNextSession()
            precondition(cycle.state == .running && cycle.mode == .focus && cycle.remainingSeconds == 1500)
        }
        precondition(completions == 8, "Each focus and break produces exactly one completion")
        cycle.reset()
        print("PASS: pomodoro manual phase progression, every-fourth-focus long break, break count isolation")

        let running = freshSession()
        running.start()
        now.addTimeInterval(123.5)
        let restoredRunning = makeSession()
        precondition(restoredRunning.state == .running && restoredRunning.remainingSeconds == 1377,
                     "Relaunch must recover the absolute deadline instead of restarting the duration")
        restoredRunning.pause()
        now.addTimeInterval(1000)
        let restoredPaused = makeSession()
        precondition(restoredPaused.state == .paused && restoredPaused.remainingSeconds == 1377)
        restoredPaused.start()
        now.addTimeInterval(1376.25)
        restoredPaused.refresh()
        precondition(restoredPaused.state == .running && restoredPaused.remainingSeconds == 1,
                     "Persistence must retain fractional paused time")
        now.addTimeInterval(0.25)
        restoredPaused.refresh()
        precondition(restoredPaused.state == .completed && completions == 1)
        let restoredAgain = makeSession()
        precondition(restoredAgain.state == .completed && restoredAgain.completedFocusSessions == 1 && completions == 1)

        let hidden = freshSession()
        hidden.start()
        now.addTimeInterval(1200)
        hidden.refresh()
        precondition(hidden.remainingSeconds == 300 && hidden.state == .running,
                     "Hidden panels and missed ticks must not cause countdown drift")
        now.addTimeInterval(10_000)
        hidden.refresh()
        hidden.refresh()
        precondition(hidden.state == .completed && hidden.completedFocusSessions == 1 && completions == 1,
                     "Waking after the deadline must complete only the active session")

        let expired = freshSession()
        expired.start()
        now.addTimeInterval(3600)
        let recoveredExpired = makeSession()
        precondition(recoveredExpired.state == .completed && recoveredExpired.completedFocusSessions == 1 && completions == 1)
        let recoveredExpiredAgain = makeSession()
        precondition(recoveredExpiredAgain.completedFocusSessions == 1 && completions == 1,
                     "Expired recovery must be persisted before delivering feedback")

        let clockCorrection = freshSession()
        clockCorrection.start()
        now.addTimeInterval(60)
        clockCorrection.refresh()
        now.addTimeInterval(-3600)
        clockCorrection.refresh()
        precondition(clockCorrection.remainingSeconds == 1440 && (0...1).contains(clockCorrection.progress),
                     "A backward clock correction must not inflate the remaining duration")
        print("PASS: pomodoro running/paused restart, hidden/sleep wall-clock recovery, expired recovery, clock correction")

        defaults.set(Data("invalid json".utf8), forKey: storageKey)
        let malformed = makeSession()
        precondition(malformed.state == .idle && malformed.remainingSeconds == 1500)
        precondition(defaults.data(forKey: storageKey) == nil, "Malformed storage must be removed")
        defaults.set("wrong storage type", forKey: storageKey)
        let wrongType = makeSession()
        precondition(wrongType.state == .idle && defaults.object(forKey: storageKey) == nil)

        func assertRejected(_ payload: [String: Any]) throws {
            defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: storageKey)
            let restored = makeSession()
            precondition(restored.state == .idle && restored.mode == .focus && restored.completedFocusSessions == 0)
            precondition(defaults.data(forKey: storageKey) == nil, "Invalid state combinations must be removed")
        }

        let base: [String: Any] = [
            "version": 1,
            "mode": "focus",
            "state": "paused",
            "remainingDuration": 100,
            "completedFocusSessions": 0
        ]
        for update in [
            ["version": 2],
            ["mode": "unknown"],
            ["remainingDuration": -1],
            ["remainingDuration": 1501],
            ["completedFocusSessions": -1],
            ["state": "running"],
            ["state": "completed"],
            ["state": "idle"],
            ["deadline": now.timeIntervalSinceReferenceDate]
        ] as [[String: Any]] {
            try assertRejected(base.merging(update) { _, replacement in replacement })
        }
        print("PASS: pomodoro malformed storage, unsupported snapshot versions, invalid modes, durations, counts and state combinations")
    }
}
