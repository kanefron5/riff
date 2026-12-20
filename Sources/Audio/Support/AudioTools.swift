import Foundation

package enum AudioTools {
    package static func url(_ name: String) -> URL? {
        let local = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
        return [local, URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
            .map { $0.appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

package enum AudioDecodingError: LocalizedError {
    case missing, noDecoder, unreadable

    package var errorDescription: String? {
        switch self {
        case .missing: return "Файл недоступен. Проверьте подключение диска."
        case .noDecoder: return "Для этого формата нужен FFmpeg."
        case .unreadable: return "Не удалось декодировать аудио. Проверьте файл и свободное место."
        }
    }
}
