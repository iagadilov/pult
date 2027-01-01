import Foundation

/// UI language. Both strings sit side by side in the code, so the translation does not drift.
public enum Lang: String, Codable, CaseIterable {
    case auto, ru, en

    /// What the person chose. `auto` follows the system language.
    public static var chosen: Lang = .auto

    public static func resolve(arguments: [String], saved: Lang) -> Lang {
        guard let index = arguments.firstIndex(of: "--lang"),
              arguments.indices.contains(index + 1),
              let lang = Lang(rawValue: arguments[index + 1]),
              lang != .auto
        else { return saved }
        return lang
    }

    public static var isRussian: Bool {
        switch chosen {
        case .ru: return true
        case .en: return false
        case .auto: return Locale.preferredLanguages.first?.hasPrefix("ru") ?? false
        }
    }
}

public func L(_ ru: String, _ en: String) -> String { Lang.isRussian ? ru : en }
