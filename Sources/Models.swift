import SwiftUI

enum QuickSite: String, CaseIterable, Identifiable {
    case naurok
    case vseosvita

    var id: String { rawValue }

    var title: String {
        switch self {
        case .naurok: return "На Урок"
        case .vseosvita: return "Всеосвіта"
        }
    }

    var iconName: String {
        switch self {
        case .naurok: return "graduationcap.fill"
        case .vseosvita: return "book.fill"
        }
    }

    var urlString: String {
        switch self {
        case .naurok: return "https://naurok.com.ua/test"
        case .vseosvita: return "https://vseosvita.ua/test"
        }
    }

    var hostSuffix: String {
        switch self {
        case .naurok: return "naurok.com.ua"
        case .vseosvita: return "vseosvita.ua"
        }
    }

    var accentColor: Color {
        switch self {
        case .naurok: return Color(red: 0.96, green: 0.52, blue: 0.14)
        case .vseosvita: return Color(red: 0.16, green: 0.62, blue: 0.45)
        }
    }

    static func matching(url: URL?) -> QuickSite? {
        guard let host = url?.host?.lowercased() else { return nil }
        return allCases.first { host == $0.hostSuffix || host.hasSuffix(".\($0.hostSuffix)") }
    }
}

enum GeminiModelOption: String, CaseIterable, Identifiable {
    case flash35Lite = "gemini-3.5-flash-lite"
    case flash36 = "gemini-3.6-flash"
    case flash31Lite = "gemini-3.1-flash-lite"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash35Lite: return "Gemini 3.5 Flash-Lite"
        case .flash36: return "Gemini 3.6 Flash"
        case .flash31Lite: return "Gemini 3.1 Flash-Lite"
        }
    }

    var shortName: String {
        switch self {
        case .flash35Lite: return "3.5 Lite"
        case .flash36: return "3.6 Flash"
        case .flash31Lite: return "3.1 Lite"
        }
    }

    var subtitle: String {
        switch self {
        case .flash35Lite: return "Швидка, безкоштовний тариф (рекомендовано)"
        case .flash36: return "Розумніша для складних задач (Free Tier)"
        case .flash31Lite: return "Запасна легка модель (Free Tier)"
        }
    }
}

enum ImageQualityOption: String, CaseIterable, Identifiable {
    case fast
    case balanced
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "Швидко"
        case .balanced: return "Баланс"
        case .high: return "Чітко"
        }
    }

    var maxDimension: CGFloat {
        switch self {
        case .fast: return 1024
        case .balanced: return 1280
        case .high: return 1600
        }
    }

    var jpegCompression: CGFloat {
        switch self {
        case .fast: return 0.55
        case .balanced: return 0.68
        case .high: return 0.80
        }
    }
}
