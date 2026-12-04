import Foundation

/// Автокопия: файлы `Netto-auto-ГГГГ-ММ-ДД.json` в папке, которую пользователь выбрал в «Файлах» (обычно iCloud
/// Drive). Одна копия на день, хранятся последние `keep`. Имя латиницей и без перевода — своё узнаётся на любом языке.
public enum AutoBackup {
    /// Сколько последних автокопий хранить.
    public static let keep = 30

    /// Имя копии дня: «Netto-auto-2026-12-04.json».
    public static func fileName(for date: Date, calendar: IsraelCalendar = .shared) -> String {
        BackupFile.fileName(word: "auto", date: date, calendar: calendar) + ".json"
    }

    /// Какие автокопии удалить: всё, что старше `keep` последних, от старых к новым. Имена — как лежат в папке:
    /// незагруженная копия iCloud — `.Netto-auto-….json.icloud`. Ручные копии и чужие файлы не трогаются.
    public static func filesToRemove(_ names: [String], keep: Int = keep) -> [String] {
        let own = names.compactMap { name in ownName(name).map { (name: name, own: $0) } }
            .sorted { $0.own < $1.own }
        return own.dropLast(max(0, keep)).map(\.name)
    }

    /// Пора ли копировать: копии ещё не было или данные менялись после неё.
    public static func isDue(lastBackup: Date?, lastChange: Date?) -> Bool {
        guard let lastBackup else { return true }
        guard let lastChange else { return false }
        return lastChange > lastBackup
    }

    /// Имя автокопии без отметок iCloud; nil — это не автокопия Netto.
    static func ownName(_ name: String) -> String? {
        var plain = name
        if plain.hasPrefix(".") && plain.hasSuffix(".icloud") {
            plain = String(plain.dropFirst().dropLast(".icloud".count))
        }
        return plain.range(of: #"^Netto-auto-\d{4}-\d{2}-\d{2}\.json$"#, options: .regularExpression) != nil ? plain : nil
    }
}
