import Foundation
import RiffDomain

enum SettingsSection: String, CaseIterable {
    case library = "Медиатека"
    case playback = "Воспроизведение"
    case recommendations = "Рекомендации"
    case developer = "Для разработчиков"
    case storage = "Хранилище"
    case about = "О приложении"

    func matches(_ query: String, sources: [Source]) -> Bool {
        let terms: String
        switch self {
        case .about:
            terms = "Riff версия version проверить обновления релизы GitHub разработчик Zabolotskikh Dev логотип FFmpeg ffprobe Discogs-EffNet модель"
        case .developer:
            terms = "debug отладка индикатор выравнивания громкости дБ gain история изменения весов в рекомендациях журнал"
        case .storage:
            terms = "служебные файлы место на диске размер база медиатеки рекомендации кэш кеш обложек тексты песен LRCLIB папка Finder"
        case .library:
            terms = "исполнители исполнителей альбомов группировка теги album artist приглашённые фиты папки с музыкой добавить диск обновить сканирование автообновление все треки " +
                sources.map { $0.name + " " + $0.path }.joined(separator: " ")
        case .playback:
            terms = "выравнивание громкости нормализация анализ LUFS плавный переход между треками затухание затухания наложение наложения кроссфейд crossfade"
        case .recommendations:
            terms = "локальные рекомендации моя волна радио музыка без остановки автопродолжение очередь воспроизведение анализ музыки индекс индексация перестроить сбросить пауза продолжить Discogs-EffNet"
        }
        let text = rawValue + " " + terms
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}
