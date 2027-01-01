import Foundation

/// UI language. Both strings sit side by side in the code, so the translation does not drift.
public enum Lang: String, Codable, CaseIterable {
    case auto, ru, en

    /// What the person chose. `auto` follows the system language.
    public static var chosen: Lang = .auto

    public static func resolve(arguments: [String], saved: Lang) -> Lang {
        return saved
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
