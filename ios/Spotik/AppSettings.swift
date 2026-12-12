import Foundation

/// Client-side playback preferences (UserDefaults).
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum Buffer: Int, CaseIterable, Identifiable {
        case low = 150, normal = 400, high = 900
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .low: "Минимальная задержка"
            case .normal: "Сбалансированно"
            case .high: "Максимальная стабильность"
            }
        }
        var detail: String {
            switch self {
            case .low: "≈150 мс. Хороший интернет, возможны обрывы звука"
            case .normal: "≈400 мс. Рекомендуется"
            case .high: "≈900 мс. Слабый или нестабильный интернет"
            }
        }
    }

    @Published var buffer: Buffer { didSet { UserDefaults.standard.set(buffer.rawValue, forKey: "bufferMs") } }

    init() {
        let v = UserDefaults.standard.integer(forKey: "bufferMs")
        buffer = Buffer(rawValue: v) ?? .normal
    }
}
