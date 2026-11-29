import Foundation
import Combine

/// 扫描时传给后台识别引擎的设置快照
nonisolated struct ScanOptions: Sendable {
    var categories: Set<SensitiveCategory>
    var customKeywords: [String]

    static let all = ScanOptions(categories: Set(SensitiveCategory.allCases), customKeywords: [])
}

nonisolated enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case png, jpeg
    var id: String { rawValue }
    var title: String { self == .png ? "PNG" : "JPG" }
    var fileExtension: String { self == .png ? "png" : "jpg" }
}

/// 用户设置，存在 UserDefaults。只存开关和偏好，不存任何图片或识别出的文字。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var enabledCategories: Set<SensitiveCategory> { didSet { save() } }
    @Published var customKeywords: [String] { didSet { save() } }
    @Published var textStyle: RedactionStyle { didSet { save() } }
    @Published var faceStyle: RedactionStyle { didSet { save() } }
    @Published var exportFormat: ExportFormat { didSet { save() } }
    @Published var jpegQuality: Double { didSet { save() } }
    /// 一键打码时是否连「待确认」一起勾上
    @Published var includeReviewInAuto: Bool { didSet { save() } }

    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Keys.categories)
        enabledCategories = stored.map { Set($0.compactMap(SensitiveCategory.init(rawValue:))) } ?? Set(SensitiveCategory.allCases)
        customKeywords = defaults.stringArray(forKey: Keys.keywords) ?? []
        textStyle = Self.decode(defaults.data(forKey: Keys.textStyle)) ?? .solidBlack
        faceStyle = Self.decode(defaults.data(forKey: Keys.faceStyle)) ?? .faceMosaic
        exportFormat = ExportFormat(rawValue: defaults.string(forKey: Keys.format) ?? "") ?? .png
        jpegQuality = defaults.object(forKey: Keys.quality) as? Double ?? 0.92
        includeReviewInAuto = defaults.bool(forKey: Keys.includeReview)
    }

    var scanOptions: ScanOptions {
        ScanOptions(categories: enabledCategories,
                    customKeywords: customKeywords.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    func defaultStyle(for kind: SensitiveKind?) -> RedactionStyle {
        kind == .face ? faceStyle : textStyle
    }

    func isEnabled(_ category: SensitiveCategory) -> Bool { enabledCategories.contains(category) }

    func setEnabled(_ category: SensitiveCategory, _ on: Bool) {
        if on { enabledCategories.insert(category) } else { enabledCategories.remove(category) }
    }

    private func save() {
        defaults.set(enabledCategories.map(\.rawValue).sorted(), forKey: Keys.categories)
        defaults.set(customKeywords, forKey: Keys.keywords)
        defaults.set(try? JSONEncoder().encode(textStyle), forKey: Keys.textStyle)
        defaults.set(try? JSONEncoder().encode(faceStyle), forKey: Keys.faceStyle)
        defaults.set(exportFormat.rawValue, forKey: Keys.format)
        defaults.set(jpegQuality, forKey: Keys.quality)
        defaults.set(includeReviewInAuto, forKey: Keys.includeReview)
    }

    private static func decode<T: Decodable>(_ data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private enum Keys {
        static let categories = "scan.categories"
        static let keywords = "scan.customKeywords"
        static let textStyle = "style.text"
        static let faceStyle = "style.face"
        static let format = "export.format"
        static let quality = "export.jpegQuality"
        static let includeReview = "auto.includeReview"
    }
}
