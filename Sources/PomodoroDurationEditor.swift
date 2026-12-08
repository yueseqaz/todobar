// [INPUT]: 依赖 PomodoroSession 提供分模式时长与当前阶段
// [OUTPUT]: 提供 PomodoroDurationDraft 与 PomodoroDurationEditor
// [POS]: 番茄钟页面内的时长输入，复用面板键盘窗口
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation

struct PomodoroDurationDraft: Equatable {
    var minutes: String
    var seconds: String

    init(duration: TimeInterval) {
        let total = Int(duration)
        let maximum = total == Int(PomodoroSession.maximumDuration)
        minutes = String(maximum ? 99 : total / 60)
        seconds = String(maximum ? 60 : total % 60)
    }

    var duration: TimeInterval? {
        guard !minutes.isEmpty, !seconds.isEmpty,
              minutes.allSatisfy({ $0 >= "0" && $0 <= "9" }),
              seconds.allSatisfy({ $0 >= "0" && $0 <= "9" }),
              let minuteValue = Int(minutes), (0...99).contains(minuteValue),
              let secondValue = Int(seconds), (0...60).contains(secondValue) else { return nil }
        let total = TimeInterval(minuteValue * 60 + secondValue)
        return (1...PomodoroSession.maximumDuration).contains(total) ? total : nil
    }
}

struct PomodoroDurationEditor: View {
    @ObservedObject var pomodoro: PomodoroSession
    let onClose: () -> Void
    @ObservedObject private var language = LanguageSettings.shared
    @State private var draft: PomodoroDurationDraft
    @FocusState private var focusedField: Field?
    private let mode: PomodoroMode

    private enum Field: Hashable {
        case minutes
        case seconds
    }

    init(pomodoro: PomodoroSession, onClose: @escaping () -> Void) {
        _pomodoro = ObservedObject(wrappedValue: pomodoro)
        mode = pomodoro.mode
        _draft = State(initialValue: PomodoroDurationDraft(duration: pomodoro.duration(for: pomodoro.mode)))
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(t("自定义时长", "Custom duration"))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
                Text("00:01–99:60")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 10) {
                field(t("分钟", "Minutes"), text: $draft.minutes, kind: .minutes)
                Text(":")
                    .font(.system(size: 24, weight: .light, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.top, 5)
                field(t("秒", "Seconds"), text: $draft.seconds, kind: .seconds)
            }

            Text(hint)
                .font(.system(size: 10))
                .foregroundStyle(draft.duration == nil ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 30, alignment: .topLeading)

            HStack {
                Button(t("取消", "Cancel"), action: close)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(savesForNextSession ? t("保存，下轮生效", "Save for next session") : t("保存", "Save"), action: save)
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(draft.duration == nil)
                    .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 11, weight: .medium))
        }
        .padding(15)
        .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear { focusedField = .minutes }
        .onExitCommand(perform: close)
    }

    private var savesForNextSession: Bool { pomodoro.state != .idle }

    private var hint: String {
        if draft.duration == nil {
            return t("分钟 0–99，秒 0–60；总时长至少 1 秒。", "Use 0–99 minutes and 0–60 seconds, totaling at least 1 second.")
        }
        return savesForNextSession
            ? t("保存后下轮生效；当前计时保持不变。", "Applies next session. The current timer keeps its duration.")
            : t("保存后立即更新当前倒计时。", "Saving updates the current countdown immediately.")
    }

    private func field(_ title: String, text: Binding<String>, kind: Field) -> some View {
        VStack(spacing: 5) {
            TextField("00", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 27, weight: .light, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .focused($focusedField, equals: kind)
                .onSubmit { save() }
                .accessibilityLabel(title)
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func save() {
        guard let duration = draft.duration, pomodoro.setDuration(duration, for: mode) else { return }
        close()
    }

    private func close() {
        focusedField = nil
        onClose()
    }

    private func t(_ chinese: String, _ english: String) -> String {
        language.text(chinese, english)
    }
}
