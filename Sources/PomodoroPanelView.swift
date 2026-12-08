// [INPUT]: 依赖 PanelSession、PomodoroSession 与共享面板控件
// [OUTPUT]: 提供番茄页面与面板内的分模式时长编辑
// [POS]: Sources 中的番茄钟页面，与待办页面共用窗口和玻璃表面
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation

@MainActor
struct PomodoroPanelView: View {
    @ObservedObject var session: PanelSession
    @ObservedObject var widget: DesktopWidgetController
    var panelID: UInt32? = nil
    var showsWidgetControls = false

    @ObservedObject private var pomodoro: PomodoroSession
    @ObservedObject private var languageSettings = LanguageSettings.shared
    @State private var showsDurationEditor = false

    init(
        session: PanelSession,
        widget: DesktopWidgetController,
        panelID: UInt32? = nil,
        showsWidgetControls: Bool = false
    ) {
        _session = ObservedObject(wrappedValue: session)
        _widget = ObservedObject(wrappedValue: widget)
        _pomodoro = ObservedObject(wrappedValue: session.pomodoro)
        self.panelID = panelID
        self.showsWidgetControls = showsWidgetControls
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 11)

            Divider().opacity(0.35)

            VStack(spacing: 14) {
                systemClock
                VStack(spacing: 6) {
                    modePicker
                    durationSetting
                }
                if showsDurationEditor {
                    PomodoroDurationEditor(pomodoro: pomodoro) { showsDurationEditor = false }
                } else {
                    countdown
                }

                Spacer(minLength: 0)

                if !showsDurationEditor {
                    timerControls
                }
                completedSessions
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 16)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(t("番茄钟", "Pomodoro"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text(t("留一段时间，专心做好一件事", "Make room for focused work"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 8)

            PanelControls(
                widget: widget,
                session: session,
                panelID: panelID,
                showsWidgetControls: showsWidgetControls,
                destination: .tasks
            )
        }
    }

    private var systemClock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("系统时间", "Local time"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(context.date.formatted(
                        .dateTime
                            .locale(languageSettings.language.locale)
                            .month(.abbreviated)
                            .day()
                            .weekday(.abbreviated)
                    ))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text(systemTime(at: context.date))
                    .font(.system(size: 28, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel(t("当前系统时间", "Current local time"))
                    .accessibilityValue(systemTime(at: context.date))
            }
            .frame(height: 40)
        }
    }

    private var modePicker: some View {
        Picker(t("番茄钟模式", "Pomodoro mode"), selection: Binding(
            get: { pomodoro.mode },
            set: { pomodoro.selectMode($0) }
        )) {
            Text(t("专注", "Focus")).tag(PomodoroMode.focus)
            Text(t("短休", "Short break")).tag(PomodoroMode.shortBreak)
            Text(t("长休", "Long break")).tag(PomodoroMode.longBreak)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .font(.system(size: 11, weight: .medium))
        .disabled(showsDurationEditor)
        .help(t("切换模式会重新开始当前计时", "Changing mode resets the current timer"))
    }

    private var durationSetting: some View {
        HStack(spacing: 8) {
            Text(hasPendingDuration ? t("下轮时长", "Next session") : t("每轮时长", "Session length"))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Button(action: openDurationEditor) {
                HStack(spacing: 5) {
                    Text(formattedDuration(Int(pomodoro.duration(for: pomodoro.mode))))
                        .monospacedDigit()
                    Image(systemName: "pencil")
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t("自定义当前模式时长", "Customize this mode’s duration"))
            .accessibilityLabel(t("自定义当前模式时长", "Customize this mode’s duration"))
            .accessibilityValue(formattedDuration(Int(pomodoro.duration(for: pomodoro.mode))))
            .disabled(showsDurationEditor)
        }
        .font(.system(size: 10, weight: .medium))
        .frame(height: 16)
        .padding(.horizontal, 3)
    }

    private var countdown: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.06), lineWidth: 5)

            Circle()
                .trim(from: 0, to: remainingRing)
                .stroke(
                    pomodoro.state == .completed ? Color.green : Color.blue,
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 7) {
                Text(modeTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(countdownText)
                    .font(.system(size: 38, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.identity)

                Text(stateTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 164, height: 164)
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("番茄钟倒计时", "Pomodoro countdown"))
        .accessibilityValue("\(modeTitle)，\(countdownText)，\(stateTitle)")
    }

    private var timerControls: some View {
        HStack(spacing: 10) {
            Button(action: performPrimaryAction) {
                Label(primaryTitle, systemImage: primarySymbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Color.blue, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(primaryTitle)

            Button { pomodoro.reset() } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Color.primary.opacity(0.05), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(pomodoro.state == .idle)
            .help(t("重置当前计时", "Reset current timer"))
            .accessibilityLabel(t("重置当前计时", "Reset current timer"))
        }
        .frame(maxWidth: 260)
    }

    private var completedSessions: some View {
        Label(
            t("已完成 \(pomodoro.completedFocusSessions) 轮专注", "\(pomodoro.completedFocusSessions) focus sessions completed"),
            systemImage: "checkmark.circle"
        )
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private var countdownText: String {
        formattedDuration(max(0, pomodoro.remainingSeconds))
    }

    private var savesForNextSession: Bool { pomodoro.state != .idle }

    private var hasPendingDuration: Bool {
        savesForNextSession && pomodoro.duration(for: pomodoro.mode) != pomodoro.duration
    }

    private func formattedDuration(_ seconds: Int) -> String {
        if seconds == Int(PomodoroSession.maximumDuration) { return "99:60" }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func openDurationEditor() {
        if showsWidgetControls {
            if let panelID {
                widget.focusPanel(on: panelID)
            } else {
                widget.focusPanel()
            }
        }
        showsDurationEditor = true
    }

    private var remainingRing: CGFloat {
        pomodoro.state == .completed ? 1 : CGFloat(min(1, max(0, 1 - pomodoro.progress)))
    }

    private var modeTitle: String {
        switch pomodoro.mode {
        case .focus: return t("专注时间", "Focus time")
        case .shortBreak: return t("短休息", "Short break")
        case .longBreak: return t("长休息", "Long break")
        }
    }

    private var stateTitle: String {
        switch pomodoro.state {
        case .idle: return t("准备开始", "Ready when you are")
        case .running:
            return pomodoro.mode == .focus
                ? t("一次只做一件事", "One thing at a time")
                : t("放松一下，再继续", "Take a moment to recharge")
        case .paused: return t("已暂停", "Paused")
        case .completed: return t("本轮已完成", "Session complete")
        }
    }

    private var primaryTitle: String {
        switch pomodoro.state {
        case .running: return t("暂停", "Pause")
        case .paused: return t("继续", "Resume")
        case .idle: return startTitle(for: pomodoro.mode)
        case .completed: return startTitle(for: pomodoro.nextMode)
        }
    }

    private var primarySymbol: String {
        switch pomodoro.state {
        case .running: return "pause.fill"
        case .completed: return "arrow.right"
        case .idle, .paused: return "play.fill"
        }
    }

    private func startTitle(for mode: PomodoroMode) -> String {
        switch mode {
        case .focus: return t("开始专注", "Start focus")
        case .shortBreak: return t("开始短休息", "Start short break")
        case .longBreak: return t("开始长休息", "Start long break")
        }
    }

    private func performPrimaryAction() {
        switch pomodoro.state {
        case .running: pomodoro.pause()
        case .completed: pomodoro.startNextSession()
        case .idle, .paused: pomodoro.start()
        }
    }

    private func systemTime(at date: Date) -> String {
        let components = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", components.hour ?? 0, components.minute ?? 0, components.second ?? 0)
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}
