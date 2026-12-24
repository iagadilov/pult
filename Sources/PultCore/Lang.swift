import Foundation

/// Язык интерфейса. Две строки стоят рядом в коде: так перевод не расходится с оригиналом.
public enum Lang: String, Codable, CaseIterable {
    case auto, ru, en

    /// Что выбрал человек. `auto`: по языку системы.
    public static var chosen: Lang = .auto

    public static var isRussian: Bool {
        switch chosen {
        case .ru: return true
        case .en: return false
        case .auto: return Locale.preferredLanguages.first?.hasPrefix("ru") ?? false
        }
    }
}

public func L(_ ru: String, _ en: String) -> String { Lang.isRussian ? ru : en }
