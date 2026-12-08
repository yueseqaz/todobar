# TodoBar

A lightweight native macOS menu bar app for tasks and focused work. Capture and edit tasks in place, switch to a customizable Pomodoro timer, and keep either page at the edge of your desktop. Built with SwiftUI, with native frosted glass, daily reminders, and local storage.

[中文](README.zh-CN.md) · [v2.0.0 release](https://github.com/yueseqaz/todobar/releases/tag/v2.0.0) · [Download for Apple Silicon](https://github.com/yueseqaz/todobar/releases/download/v2.0.0/TodoBar-macos-arm64.zip) · [Release notes](RELEASE_NOTES.md)

## Screenshots

The app's task panel and Settings window, shown in dark appearance with sample tasks. TodoBar follows your Mac's appearance setting.

<table>
  <tr>
    <th>Task panel</th>
    <th>Settings</th>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/tasks-en.png" width="360" alt="TodoBar task panel with inline task entry, today's tasks, upcoming tasks, and completion progress"></td>
    <td valign="top"><img src="docs/screenshots/settings-en.png" width="360" alt="TodoBar Settings with reminder times, desktop widget options, and language preferences"></td>
  </tr>
</table>

## Download and install

**Current release: v2.0.0. Requires an Apple Silicon (M-series) Mac running macOS 13 or later. The release package does not support Intel Macs.**

1. Download `TodoBar-macos-arm64.zip` and `SHA256SUMS.txt` from the [official release](https://github.com/yueseqaz/todobar/releases/tag/v2.0.0).
2. Place both files in the same folder and verify the archive from Terminal:

   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```

   Continue only if the output is `TodoBar-macos-arm64.zip: OK`.
3. Extract the archive, move `TodoBar.app` to Applications, and open it.
4. Open the app and look for the **checklist icon in the menu bar**. TodoBar intentionally has no Dock icon.

Release packages are built and ad-hoc signed by GitHub Actions, but are **not Apple Developer ID signed or Apple-notarized**. Read [the installation guidance](INSTALL_BEFORE_USE.txt) before first launch. If macOS blocks the app, follow the security prompts for your macOS version after confirming the source; do not disable Gatekeeper or run unknown bypass commands.

## Highlights

| Capability | Details |
| --- | --- |
| Clean menu bar | A stable, monochrome checklist icon opens your tasks, without a task count or a Dock window. |
| Glass desktop widget | A compact edge tab expands into a frosted-glass task panel. Dock it on either side, drag it vertically, and save its position per display; choose the main display or all displays in Settings. |
| Native vibrancy | `NSVisualEffectView` blurs the content behind the window, with subtle static grain and support for light appearance, dark appearance, and Reduce Transparency. |
| Pomodoro and live clock | Switch between tasks and Pomodoro in the same panel. See local time including seconds, customize focus and break durations, and pause or resume without losing progress when switching or collapsing. |
| Inline creation | Add tasks at the top of the list and press Return; medium priority and today are the defaults, with optional priority and date controls. Unsent drafts survive collapsing the panel or editing another task. |
| Inline editing | Edit content, priority, and date directly in a task row. Return or clicking elsewhere saves valid changes and closes the editor; empty titles leave the original task intact. Outside clicks release input focus. |
| Quiet completion controls | Completed titles use strikethrough and dimmed text. Complete / Restore actions appear on hover or keyboard focus. |
| Global quick capture | Press `Option + Command + T` to toggle a compact capture window. Closing preserves the draft; successful capture shows a brief, nonintrusive Added confirmation. |
| Custom daily reminders | A floating Today's to-do list shows unfinished tasks due today at 3 PM and 9 PM by default. Add, edit, or remove times in Settings to choose your daily frequency. No tasks, no interruption. |
| Date-aware groups | See **Overdue**, **Due today**, and **Upcoming** tasks separately. |
| Consolidated Settings | Right-click the menu-bar icon → Settings… to manage reminders, the desktop widget, displays, dock side, and language (Simplified Chinese / English) in one window. Changes save automatically. |
| Local-first data | Tasks are stored locally in your Application Support directory. |

## Everyday use

| Action | How |
| --- | --- |
| Open tasks | Click the menu-bar checklist icon. With the desktop widget enabled, this expands or collapses the widget. |
| Open Pomodoro | Click the clock in the task header, or right-click the menu-bar icon → Open Pomodoro panel. Use the checklist in the Pomodoro header to return to tasks. |
| Add a task | Type at the top of the list and press Return. Priority defaults to Medium and the date to Today. |
| Edit a task | Click its text, edit in place, then press Return or click outside the editor to save. |
| Complete or restore | Hover over a row, or focus its action with the keyboard, then choose Complete / Restore. |
| Quick capture | Press `Option + Command + T` to open or close; Return adds the task and shows a brief confirmation. |
| Open Settings | Right-click the menu-bar icon and choose Settings… |
| Move the desktop tab | Enable Pin to desktop in Settings, then drag the collapsed edge tab up or down. |

### Quick capture

Press `Option + Command + T` from any app to open quick capture; press it again to close. The unsent title, priority, and date are retained when you reopen it. Press Return to add the task: the input closes, and a small Added confirmation with the task title fades out after about a second. It does not take focus, intercept clicks, or send a system notification.

<img src="docs/screenshots/quick-capture-en.png" width="388" alt="Quick capture with a sample task, priority, date, and Add button">

<p><img src="docs/screenshots/quick-capture-success-en.png" width="280" alt="Brief Added confirmation showing the captured task title"></p>

### Pomodoro

Tasks and Pomodoro share one panel and the same pinning, collapse, positioning, and display options. The clock / checklist button to the left of the collapse control switches pages. The menu-bar context menu can also open either page directly.

- Local system time appears as `HH:mm:ss`, independently of the countdown.
- Defaults are **25 minutes** of focus, **5 minutes** for a short break, and **15 minutes** for a long break. Click the pencil beside the duration to customize each mode.
- Durations range from **00:01 to 99:60**: minutes accept 0–99 and seconds accept 0–60. `99:60` represents 100 minutes.
- Start, pause, resume, or reset a session. Duration edits during a running, paused, or completed session apply to the next session; resetting adopts the saved duration immediately.
- Switching pages, collapsing, or sleeping the Mac does not reset the countdown. It recalculates from its deadline when shown or woken, and saved state also survives an app restart.
- Completion plays a system sound and waits for you to start the next phase. After every four completed focus sessions, the suggested next phase is a long break.

### Reminders

- Default: **twice daily, at 15:00 and 21:00**, using your Mac's local time.
- In Settings, add, remove, or edit reminder times. The number of saved times determines the daily frequency; duplicate times are not allowed.
- Time entry uses 24-hour hours and minutes: typing two hour digits automatically selects minutes. For example, type `15`, then `30`, for `15:30`.
- Enabled switches are blue. Turning reminders off preserves your saved times; all setting changes save automatically.
- The reminder shows **only unfinished tasks with a due date of today**, not overdue or undated tasks. No matching tasks means no popup.
- Keep TodoBar running. Reminders use TodoBar's own window, not macOS notification banners. After launch or wake, only the latest unhandled time for today is caught up, not every missed time.
- The reminder window offers a 30-minute snooze.

<img src="docs/screenshots/reminder-en.png" width="410" alt="Today's to-do list reminder with two unfinished sample tasks and a 30-minute snooze button">

### Local data

Tasks are saved at `~/Library/Application Support/TodoBar/tasks.json`. Reminder times, language, widget preferences, the selected page, and Pomodoro state are saved in local macOS preferences. This version does not provide cloud sync.

## Build locally

```bash
chmod +x build.sh
./build.sh
open dist/TodoBar.app
```

The full application bundle, including its app icon, is placed at `dist/TodoBar.app`. `.build/TodoBar` is only the executable; use the `.app` bundle to launch or distribute TodoBar.

Builds and tests use the same SwiftUI compilation probe to select a toolchain and SDK. The script prefers an installed swift.org toolchain and checks other installed SDKs if the default is missing its SwiftUI macro plugin. Set `SDKROOT` to request a specific SDK. If no working combination is installed, install full Xcode or a compatible [swift.org toolchain](https://www.swift.org/install/macos/).

## Tests

```bash
zsh Tests/run-widget-tests.sh
```

Tests cover inline creation and editing, focus and outside-click behavior, edge-tab dragging and placement, reminder persistence and scheduling, segmented time entry, and Pomodoro pause/resume, phase progression, custom durations, snapshot validation, and page switching. The same entry point checks source contracts, module membership, and source size. Tests run on the host architecture; release applications are built for arm64.

## Release automation

GitHub Actions runs the regression tests, builds the arm64 application, verifies its signature and bundled icon, and uploads build artifacts on pushes to `main`.

Version tags (`vX.Y.Z`) additionally create a GitHub Release using [RELEASE_NOTES.md](RELEASE_NOTES.md), with:

- `TodoBar-macos-arm64.zip`
- `SHA256SUMS.txt`

The workflow runs on `macos-15`. A manual run can also build and publish an existing version tag through the `release_tag` input; leaving it blank performs a build only. A requested tag is checked out directly, and its app version must match the tag before publication.

For maintainers: use an unused tag matching `CFBundleShortVersionString` in `Resources/Info.plist`. The workflow checks that the tag and app version match. Do not move existing release tags to publish a different build.

## Project structure

```text
Sources/TodoBarApp.swift       Application entry and shared object assembly
Sources/PanelContentView.swift Shared task / Pomodoro host and header controls
Sources/PomodoroSession.swift Deadline-based countdown and persistence
Sources/PomodoroPanelView.swift Live clock and Pomodoro page
Sources/CLAUDE.md              Source module map
Resources/Info.plist           App metadata and localization declaration
Resources/TodoBar.icns         Midnight-blue pixel app icon
docs/screenshots/             App screenshots with sample tasks
Tests/                        Regression tests
RELEASE_NOTES.md               Current release notes
build.sh                       Local macOS build script
swift-environment.sh           Shared SwiftUI compilation probe
.github/workflows/release.yml  CI build and tag-release workflow
```

## Notes

- No Dock icon is expected: TodoBar is a menu-bar application.
- If `Option + Command + T` does not open quick capture, check for another app using the same shortcut.
- To back up your tasks, copy `~/Library/Application Support/TodoBar/tasks.json` to a safe location.
