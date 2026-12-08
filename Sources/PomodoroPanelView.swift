// [INPUT]: 依赖 PanelSession、PomodoroSession 与共享面板控件提供状态和导航
// [OUTPUT]: 提供 PomodoroPanelView，显示系统时钟、倒计时与分模式时长编辑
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
    @State private var durationMinutes = ""
    @State private var durationSeconds = ""
    @State private var durationSaveFailed = false
    @FocusState private var focusedDurationField: DurationField?

    private enum DurationField: Hashable {
        case minutes
        case seconds
    }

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
                countdown

                Spacer(minLength: 0)

                timerControls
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
            .popover(isPresented: $showsDurationEditor) { durationEditor }
        }
        .font(.system(size: 10, weight: .medium))
        .frame(height: 16)
        .padding(.horizontal, 3)
    }

    private var durationEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(t("自定义时长 · ", "Custom duration · ") + modeTitle)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text(t("最短 00:01，最长 99:60", "From 00:01 to 99:60"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 10) {
                durationField(t("分钟", "Minutes"), text: $durationMinutes, field: .minutes)

                Text(":")
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)

                durationField(t("秒", "Seconds"), text: $durationSeconds, field: .seconds)
            }

            Text(durationEditorHint)
                .font(.system(size: 10))
                .foregroundStyle(durationInputIsValid && !durationSaveFailed ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 28, alignment: .topLeading)

            HStack(spacing: 10) {
                Button(t("取消", "Cancel")) { closeDurationEditor() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)

                Spacer(minLength: 0)

                Button(savesForNextSession ? t("保存，下轮生效", "Save for next session") : t("保存", "Save")) {
                    saveDuration()
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(!durationInputIsValid)
                .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 11, weight: .medium))
        }
        .padding(16)
        .frame(width: 264)
        .onAppear { focusedDurationField = .minutes }
        .onDisappear { focusedDurationField = nil }
        .onExitCommand { closeDurationEditor() }
    }

    private func durationField(_ title: String, text: Binding<String>, field: DurationField) -> some View {
        VStack(spacing: 5) {
            TextField("00", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .medium, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .focused($focusedDurationField, equals: field)
                .onSubmit { saveDuration() }
                .accessibilityLabel(title)

            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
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

    private var durationInput: TimeInterval? {
        guard !durationMinutes.isEmpty, !durationSeconds.isEmpty,
              durationMinutes.allSatisfy({ $0 >= "0" && $0 <= "9" }),
              durationSeconds.allSatisfy({ $0 >= "0" && $0 <= "9" }),
              let minutes = Int(durationMinutes), (0...99).contains(minutes),
              let seconds = Int(durationSeconds), (0...60).contains(seconds) else { return nil }
        let duration = TimeInterval(minutes * 60 + seconds)
        return duration >= 1 && duration <= TimeInterval(PomodoroSession.maximumDuration) ? duration : nil
    }

    private var durationInputIsValid: Bool { durationInput != nil }

    private var durationEditorHint: String {
        if !durationInputIsValid {
            return t("分钟须为 0–99，秒须为 0–60，总时长至少 1 秒。", "Enter 0–99 minutes and 0–60 seconds, totaling at least 1 second.")
        }
        if durationSaveFailed {
            return t("时长未能保存，请检查输入后重试。", "Duration could not be saved. Check the values and try again.")
        }
        return savesForNextSession
            ? t("保存后下轮生效；当前计时保持不变。", "Applies to the next session. The current timer keeps its duration.")
            : t("保存后立即更新当前倒计时。", "Saving updates the current countdown immediately.")
    }

    private func formattedDuration(_ seconds: Int) -> String {
        if seconds == Int(PomodoroSession.maximumDuration) { return "99:60" }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func openDurationEditor() {
        let seconds = Int(pomodoro.duration(for: pomodoro.mode))
        let isMaximum = seconds == Int(PomodoroSession.maximumDuration)
        durationMinutes = String(isMaximum ? 99 : seconds / 60)
        durationSeconds = String(isMaximum ? 60 : seconds % 60)
        durationSaveFailed = false
        if showsWidgetControls {
            if let panelID {
                widget.focusPanel(on: panelID)
            } else {
                widget.focusPanel()
            }
        }
        showsDurationEditor = true
    }

    private func closeDurationEditor() {
        focusedDurationField = nil
        showsDurationEditor = false
    }

    private func saveDuration() {
        guard let duration = durationInput else { return }
        guard pomodoro.setDuration(duration, for: pomodoro.mode) else {
            durationSaveFailed = true
            return
        }
        closeDurationEditor()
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
