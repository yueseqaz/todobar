// [INPUT]: 依赖 Foundation、Combine 提供语言偏好与观察机制
// [OUTPUT]: 提供 AppLanguage、LanguageSettings
// [POS]: Sources 中的全局语言与本地化文本入口
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

enum AppLanguage: String, CaseIterable, Identifiable {
    case chinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "English"
        }
    }

    var shortName: String {
        switch self {
        case .chinese: return "中"
        case .english: return "EN"
        }
    }

    var locale: Locale {
        switch self {
        case .chinese: return Locale(identifier: "zh_Hans_CN")
        case .english: return Locale(identifier: "en_US")
        }
    }
}

final class LanguageSettings: ObservableObject {
    static let shared = LanguageSettings()

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "TodoBar.language")
        }
    }

    private init() {
        let storedValue = UserDefaults.standard.string(forKey: "TodoBar.language")
        language = AppLanguage(rawValue: storedValue ?? "") ?? .chinese
    }

    func text(_ chinese: String, _ english: String) -> String {
        language == .english ? english : chinese
    }
}
