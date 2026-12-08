// [INPUT]: 依赖 LanguageSettings 与 SwiftUI 提供界面文本
// [OUTPUT]: 提供 AboutView
// [POS]: Sources 中的关于窗口的内容视图
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

struct AboutView: View {
    let onClose: () -> Void
    @ObservedObject private var languageSettings = LanguageSettings.shared

    private var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    private var repoURL: URL {
        URL(string: "https://github.com/yueseqaz/todobar")!
    }

    var body: some View {
        VStack(spacing: 13) {
            HStack {
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(t("关闭", "Close"))
            }

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 62, height: 62)
                .shadow(color: .black.opacity(0.18), radius: 7, y: 3)

            VStack(spacing: 3) {
                Text("TodoBar")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text(t("版本 \(version) · 本地优先的菜单栏待办", "Version \(version) · Local-first menu bar todos"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                NSWorkspace.shared.open(repoURL)
            } label: {
                Label(t("GitHub 仓库", "GitHub repository"), systemImage: "safari")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.blue.opacity(0.13), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.blue.opacity(0.35), lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .help(repoURL.absoluteString)

            Text(t("任务仅保存在本机 · ⌥⌘T 快速收集", "Tasks stay on this Mac · ⌥⌘T quick capture"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 280, height: 244)
        .glassSurface(cornerRadius: 20)
    }

    private func t(_ chinese: String, _ english: String) -> String {
        languageSettings.text(chinese, english)
    }
}
