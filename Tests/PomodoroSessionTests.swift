// [INPUT]: 依赖 PomodoroSession、独立偏好域与可推进时钟
// [OUTPUT]: 提供计时、模式时长、恢复与存储版本校验断言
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
        let beforeClockCorrection = clockCorrection.progress
        now.addTimeInterval(-1)
        clockCorrection.refresh()
        precondition(clockCorrection.remainingSeconds == 1440 && clockCorrection.progress == beforeClockCorrection,
                     "A backward clock change shorter than a session must not increase the countdown")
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
        try customDurations()
    }

    private static func customDurations() throws {
        let suite = "TodoBar.PomodoroDurationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let durationsKey = "TodoBar.pomodoro.durations"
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

        let session = makeSession()
        precondition(PomodoroSession.maximumDuration == 6000)
        for mode in PomodoroMode.allCases {
            precondition(session.duration(for: mode) == mode.duration,
                         "Unconfigured modes must retain the 25/5/15-minute defaults")
        }
        let invalid: [TimeInterval] = [0, -1, 6001, .infinity, -.infinity, .nan, 0.5, 100.1]
        for seconds in invalid {
            precondition(!session.setDuration(seconds, for: .focus))
            precondition(session.duration == 1500 && session.remainingSeconds == 1500)
        }
        precondition(session.durationRevision == 0 && defaults.object(forKey: durationsKey) == nil,
                     "Rejected input must leave both settings and active state untouched")
        precondition(session.setDuration(1, for: .focus))
        precondition(session.duration == 1 && session.remainingSeconds == 1 && session.state == .idle)
        precondition(session.setDuration(6000, for: .focus))
        precondition(session.duration == 6000 && session.remainingSeconds == 6000 && session.progress == 0)
        precondition(session.setDuration(12, for: .shortBreak))
        precondition(session.setDuration(90, for: .longBreak))
        precondition(session.duration == 6000 && session.remainingSeconds == 6000,
                     "Editing another mode must not change the active mode")
        let revision = session.durationRevision
        precondition(session.setDuration(90, for: .longBreak) && session.durationRevision == revision,
                     "Saving an unchanged duration must not publish a redundant settings change")

        let restored = makeSession()
        precondition(restored.duration(for: .focus) == 6000 && restored.duration(for: .shortBreak) == 12)
        precondition(restored.duration(for: .longBreak) == 90 && restored.duration == 6000)
        restored.selectMode(.shortBreak)
        precondition(restored.duration == 12 && restored.remainingSeconds == 12)
        restored.start()
        now.addTimeInterval(1.25)
        restored.refresh()
        let runningProgress = restored.progress
        precondition(restored.setDuration(120, for: .shortBreak))
        precondition(restored.duration == 12 && restored.remainingSeconds == 11 && restored.progress == runningProgress,
                     "Editing a running mode changes only its next session")
        let restoredRunning = makeSession()
        precondition(restoredRunning.state == .running && restoredRunning.duration == 12)
        precondition(restoredRunning.duration(for: .shortBreak) == 120 && restoredRunning.remainingSeconds == 11)
        precondition(restoredRunning.progress == runningProgress,
                     "Restart must preserve the active duration separately from its edited configuration")
        restoredRunning.pause()
        let pausedProgress = restoredRunning.progress
        precondition(restoredRunning.setDuration(240, for: .shortBreak))
        now.addTimeInterval(100)
        restoredRunning.refresh()
        precondition(restoredRunning.state == .paused && restoredRunning.duration == 12)
        precondition(restoredRunning.remainingSeconds == 11 && restoredRunning.progress == pausedProgress)
        let restoredPaused = makeSession()
        precondition(restoredPaused.state == .paused && restoredPaused.duration == 12)
        precondition(restoredPaused.duration(for: .shortBreak) == 240 && restoredPaused.progress == pausedProgress)
        restoredPaused.reset()
        precondition(restoredPaused.duration == 240 && restoredPaused.remainingSeconds == 240 && restoredPaused.progress == 0)
        restoredPaused.start()
        now.addTimeInterval(240)
        restoredPaused.refresh()
        precondition(restoredPaused.state == .completed && completions == 1)
        precondition(restoredPaused.setDuration(45, for: .shortBreak))
        precondition(restoredPaused.duration == 240 && restoredPaused.remainingSeconds == 0 && restoredPaused.progress == 1,
                     "Editing a completed mode must leave its completed phase intact")
        let restoredCompleted = makeSession()
        precondition(restoredCompleted.state == .completed && restoredCompleted.duration == 240)
        precondition(restoredCompleted.duration(for: .shortBreak) == 45 && completions == 1)
        restoredPaused.startNextSession()
        precondition(restoredPaused.mode == .focus && restoredPaused.state == .running && restoredPaused.duration == 6000)
        precondition(restoredPaused.remainingSeconds == 6000, "The next phase must adopt its own configured duration")
        restoredPaused.selectMode(.longBreak)
        precondition(restoredPaused.duration == 90 && restoredPaused.remainingSeconds == 90)
        precondition(restoredPaused.setDuration(1, for: .longBreak))
        restoredPaused.start()
        now.addTimeInterval(0.75)
        restoredPaused.refresh()
        precondition(restoredPaused.remainingSeconds == 1 && restoredPaused.state == .running)
        now.addTimeInterval(0.25)
        restoredPaused.refresh()
        precondition(restoredPaused.state == .completed && completions == 2)
        restoredPaused.selectMode(.focus)
        restoredPaused.start()
        now.addTimeInterval(5)
        restoredPaused.refresh()
        let beforeRunningEdit = restoredPaused.progress
        precondition(restoredPaused.setDuration(75, for: .focus))
        precondition(restoredPaused.duration == 6000 && restoredPaused.remainingSeconds == 5995)
        precondition(restoredPaused.progress == beforeRunningEdit)
        restoredPaused.reset()
        precondition(restoredPaused.state == .idle && restoredPaused.duration == 75 && restoredPaused.remainingSeconds == 75,
                     "Resetting a running phase adopts its next-session setting")
        precondition(restoredPaused.setDuration(6000, for: .focus))
        print("PASS: pomodoro custom duration bounds, independent preferences, active duration isolation, fractional one-second completion")

        try storageCompatibility(defaults: defaults, now: now)
    }

    private static func storageCompatibility(defaults: UserDefaults, now: Date) throws {
        let storageKey = "TodoBar.pomodoro.session"
        let durationsKey = "TodoBar.pomodoro.durations"
        var completions = 0

        func makeSession() -> PomodoroSession {
            PomodoroSession(defaults: defaults, now: { now }, automaticallyTicks: false, onCompletion: { completions += 1 })
        }

        let legacy: [String: Any] = [
            "version": 1,
            "mode": "focus",
            "state": "paused",
            "remainingDuration": 100,
            "completedFocusSessions": 2
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: storageKey)
        let migrated = makeSession()
        precondition(migrated.state == .paused && migrated.duration == 1500 && migrated.remainingSeconds == 100)
        precondition(migrated.duration(for: .focus) == 6000 && migrated.completedFocusSessions == 2,
                     "Legacy phases must keep their default active duration while retaining new preferences")
        migrated.start()
        migrated.pause()
        let upgraded = try JSONSerialization.jsonObject(with: defaults.data(forKey: storageKey)!) as! [String: Any]
        precondition(upgraded["version"] as? Int == 2 && upgraded["activeDuration"] as? Double == 1500)

        let base: [String: Any] = [
            "version": 2,
            "mode": "focus",
            "state": "paused",
            "activeDuration": 6000,
            "remainingDuration": 5000,
            "completedFocusSessions": 3
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: base), forKey: storageKey)
        let custom = makeSession()
        precondition(custom.state == .paused && custom.duration == 6000 && custom.remainingSeconds == 5000)
        for update in [
            ["version": 3],
            ["activeDuration": 0],
            ["activeDuration": -1],
            ["activeDuration": 6001],
            ["activeDuration": 5000.5],
            ["remainingDuration": 6001],
            ["activeDuration": NSNull()]
        ] as [[String: Any]] {
            let payload = base.merging(update) { _, replacement in replacement }
            defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: storageKey)
            let rejected = makeSession()
            precondition(rejected.state == .idle && rejected.duration == 6000 && rejected.completedFocusSessions == 0)
            precondition(defaults.object(forKey: storageKey) == nil, "Invalid active duration snapshots must be removed")
        }
        precondition(completions == 0, "Restoring or rejecting paused snapshots must not send completion feedback")

        let mixedPreferences: [String: Double] = ["focus": 42, "shortBreak": -1, "longBreak": 1.5, "unknown": 12]
        defaults.set(try JSONEncoder().encode(mixedPreferences), forKey: durationsKey)
        let cleaned = makeSession()
        precondition(cleaned.duration(for: .focus) == 42 && cleaned.duration(for: .shortBreak) == 300)
        precondition(cleaned.duration(for: .longBreak) == 900 && cleaned.duration == 42)
        let savedPreferences = try JSONDecoder().decode([String: Double].self, from: defaults.data(forKey: durationsKey)!)
        precondition(savedPreferences == ["focus": 42], "Invalid duration preferences must be pruned independently")
        defaults.set("wrong storage type", forKey: durationsKey)
        let wrongType = makeSession()
        precondition(wrongType.duration == 1500 && defaults.object(forKey: durationsKey) == nil)
        defaults.set(Data("malformed json".utf8), forKey: durationsKey)
        let malformed = makeSession()
        precondition(malformed.duration == 1500 && defaults.object(forKey: durationsKey) == nil)
        print("PASS: pomodoro v1 migration, v2 active duration validation, persisted preference filtering")
    }
}
