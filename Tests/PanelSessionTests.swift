// [INPUT]: 依赖共享面板会话、可推进时钟与隔离任务存储
// [OUTPUT]: 提供页面切换、分秒输入边界与共享计时生命周期断言
// [POS]: Tests 中的待办与番茄钟集成回归
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import AppKit
import Foundation

@MainActor
enum PanelSessionTests {
    static func run() throws {
        let suite = "TodoBar.PanelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let timer = PomodoroSession(defaults: defaults, now: { now }, automaticallyTicks: false, onCompletion: {})
        let session = PanelSession(defaults: defaults, pomodoro: timer)
        let store = TaskStore(fileManager: ComposerTestFileManager(root: directory))
        let widget = DesktopWidgetController(taskStore: store, session: session)
        precondition(widget.session === session && session.pomodoro === timer,
                     "Menu and desktop hosts must share one page owner and one timer")

        var durationDraft = PomodoroDurationDraft(duration: 1500)
        precondition(durationDraft.minutes == "25" && durationDraft.seconds == "0" && durationDraft.duration == 1500,
                     "Opening duration editing must immediately show a valid current value")
        durationDraft.minutes = "99"
        durationDraft.seconds = "60"
        precondition(durationDraft.duration == 6000)
        precondition(PomodoroDurationDraft(duration: 6000) == durationDraft,
                     "The maximum must reopen as 99:60 rather than an uneditable 100:00")
        for input in [("100", "0"), ("99", "61"), ("0", "0"), ("", "5"), ("1.5", "0"), ("-1", "10"), ("a", "1")] {
            durationDraft.minutes = input.0
            durationDraft.seconds = input.1
            precondition(durationDraft.duration == nil)
        }
        durationDraft.minutes = "0"
        durationDraft.seconds = "1"
        precondition(durationDraft.duration == 1)

        store.inlineDraft = InlineTaskDraft(title: "Unsent across pages", priority: .high, schedule: .tomorrow)
        session.show(.pomodoro)
        timer.start()
        session.show(.tasks)
        now.addTimeInterval(14.5)
        timer.refresh()
        precondition(timer.state == .running && timer.remainingSeconds == 1486,
                     "Switching back to tasks must not pause or recreate the timer")
        session.show(.pomodoro)
        precondition(store.inlineDraft.title == "Unsent across pages" && store.inlineDraft.priority == .high)
        precondition(store.inlineDraft.schedule == .tomorrow,
                     "Changing pages must preserve the complete unsent task draft")
        timer.pause()
        now.addTimeInterval(120)
        session.show(.tasks)
        session.show(.pomodoro)
        timer.refresh()
        precondition(timer.state == .paused && timer.remainingSeconds == 1486,
                     "Returning to a paused timer must not resume it")

        let restoredTimer = PomodoroSession(defaults: defaults, now: { now }, automaticallyTicks: false, onCompletion: {})
        let restored = PanelSession(defaults: defaults, pomodoro: restoredTimer)
        precondition(restored.page == .pomodoro && restored.pomodoro.state == .paused)
        defaults.set("unsupported", forKey: "TodoBar.panel.page")
        precondition(PanelSession(defaults: defaults, pomodoro: restoredTimer).page == .tasks)
        print("PASS: shared panel ownership, valid duration editor defaults, 99:60 input boundary, page switching without timer reset, retained task draft, persisted page and paused timer")
    }
}
