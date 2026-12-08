# TodoBar 2.0.0

## 中文

- 新增番茄钟面板，与待办共用桌面常驻、收纳、定位和显示屏幕设置。点击标题栏的时钟 / 清单图标双向切换，菜单栏右键菜单也可直接打开指定页面。
- 独立显示精确到秒的系统时间 `HH:mm:ss` 与番茄钟倒计时。
- 专注、短休息、长休息分别自定义时长，范围为 **00:01–99:60**；默认分别为 25、5、15 分钟。`99:60` 对应 100 分钟。
- 支持开始、暂停、继续与重置。在运行、暂停或本轮完成时修改时长，下一轮生效；重置可立即采用已保存的时长。
- 切回待办、收纳、电脑睡眠或应用重启后保留计时状态。按截止时刻校准，避免遗漏刷新造成倒计时漂移。
- 计时完成播放系统提示音，等待手动开始下一阶段；每完成四轮专注，下一阶段推荐长休息。侧边标签显示剩余时间。
- 原生 `NSVisualEffectView` 毛玻璃配合微弱静态噪点，移除背景高光渐变，跟随系统明暗外观与减少透明度设置。
- 保留原地待办编辑、`Option + Command + T` 快速收集、每日提醒与本地任务存储。
- 增加计时状态恢复、自定义时长边界、页面切换与草稿保留回归测试；源码按职责拆分，构建与测试共用 SwiftUI 工具链和 SDK 探针。

## English

- Added a Pomodoro page sharing the task panel's desktop pinning, collapse, positioning, and display settings. Switch using the clock / checklist in the header, or open either page from the menu-bar context menu.
- See local system time as `HH:mm:ss`, independently of the Pomodoro countdown.
- Customize focus, short-break, and long-break durations separately, from **00:01 to 99:60**. Defaults are 25, 5, and 15 minutes. `99:60` represents 100 minutes.
- Start, pause, resume, or reset. Duration edits during a running, paused, or completed session apply to the next session; resetting adopts the saved duration immediately.
- Keep countdown state across page switches, collapse, sleep, and app restarts. Deadline-based recovery avoids drift when refreshes are missed.
- Completion plays a system sound and waits for you to start the next phase. After every four completed focus sessions, the suggested next phase is a long break. The edge tab shows the remaining time.
- Native `NSVisualEffectView` vibrancy with subtle static grain replaces the glass highlight gradient and follows light appearance, dark appearance, and Reduce Transparency.
- Retained inline task editing, `Option + Command + T` quick capture, daily reminders, and local task storage.
- Added regression coverage for timer recovery, custom-duration boundaries, page switching, and retained task drafts. Source modules now follow their responsibilities, and builds and tests share a SwiftUI toolchain and SDK probe.

## 安装 / Installation

- 适用于 Apple Silicon（M 系列）Mac，macOS 13 或更高版本。
- Download `TodoBar-macos-arm64.zip`, extract it, and move `TodoBar.app` to Applications.
- 下载后请解压，将 `TodoBar.app` 移至「应用程序」，并核对 `SHA256SUMS.txt`。
- Built and ad-hoc signed by GitHub Actions; not Apple Developer ID signed or notarized. Review [installation guidance](https://github.com/yueseqaz/todobar/blob/v2.0.0/INSTALL_BEFORE_USE.txt) before first launch.
- 发布包未经 Apple Developer ID 签名或 Apple 公证，首次运行可能出现 macOS 安全提示；请先阅读安装说明，不要关闭系统安全保护。
