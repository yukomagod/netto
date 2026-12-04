import Foundation
import Observation
import UIKit
import NettoCore

/// Автокопия в папку, выбранную в «Файлах» (обычно iCloud Drive): доступ к папке — по закладке (контейнер iCloud
/// приложению с бесплатной подписью не положен), запись — через `NSFileCoordinator`, чтобы iCloud забрал файл.
/// Закладка и даты — в `UserDefaults` этого телефона, не в данных: копия на другом телефоне не тянет чужую папку.
@MainActor
@Observable
final class AutoBackupService {
    static let shared = AutoBackupService(defaults: .standard)

    private enum Key {
        static let folder = "autoBackup.folder"
        static let folderName = "autoBackup.folderName"
        static let lastBackup = "autoBackup.lastBackup"
        static let lastChange = "autoBackup.lastChange"
        static let lastError = "autoBackup.lastError"
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Имя выбранной папки; nil — автокопия выключена.
    private(set) var folderName: String?
    private(set) var lastBackupAt: Date?
    /// Почему последняя копия не получилась; nil — всё хорошо.
    private(set) var lastError: String?
    @ObservationIgnored private var lastChangeAt: Date?
    /// Идёт запись в фоне — вторую не начинать.
    @ObservationIgnored private var writing = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        folderName = defaults.data(forKey: Key.folder) == nil ? nil : defaults.string(forKey: Key.folderName)
        lastBackupAt = defaults.object(forKey: Key.lastBackup) as? Date
        lastChangeAt = defaults.object(forKey: Key.lastChange) as? Date
        lastError = defaults.string(forKey: Key.lastError)
    }

    /// Папка выбрана, а копии ещё не было или данные менялись после неё.
    var isDue: Bool {
        folderName != nil && AutoBackup.isDue(lastBackup: lastBackupAt, lastChange: lastChangeAt)
    }

    /// Папка из «Файлов»: запомнить доступ к ней закладкой. Новая папка — следующая копия сразу.
    func setFolder(_ url: URL) throws {
        let bookmark = try Self.withAccess(url) {
            try $0.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        defaults.set(bookmark, forKey: Key.folder)
        defaults.set(url.lastPathComponent, forKey: Key.folderName)
        defaults.removeObject(forKey: Key.lastBackup)
        folderName = url.lastPathComponent
        lastBackupAt = nil
        setError(nil)
    }

    func turnOff() {
        for key in [Key.folder, Key.folderName, Key.lastBackup, Key.lastError] {
            defaults.removeObject(forKey: key)
        }
        folderName = nil
        lastBackupAt = nil
        lastError = nil
    }

    /// Данные сохранены с изменениями — следующая копия нужна.
    func markChanged(at date: Date) {
        lastChangeAt = date
        defaults.set(date, forKey: Key.lastChange)
    }

    /// Копия сейчас, с ожиданием результата («Сделать копию сейчас»). Ошибка остаётся и в `lastError`.
    func backUpNow(_ backup: BackupFile, now: Date) throws {
        guard let folder = try resolveFolder() else { return }
        do {
            _ = try Self.withAccess(folder) { try Self.write(backup, to: $0, now: now) }
            finished(at: now)
        } catch {
            setError(L("Не получилось сохранить автокопию: %@", error.localizedDescription))
            throw error
        }
    }

    /// Копия, если пора, — в фоне и с фоновым заданием, чтобы успеть, когда уходишь из приложения.
    func backUpIfDue(_ backup: @autoclosure () -> BackupFile, now: Date) {
        guard isDue, !writing, let folder = try? resolveFolder() else { return }
        let file = backup()
        writing = true
        let task = UIApplication.shared.beginBackgroundTask(withName: "Netto autobackup")
        Task.detached(priority: .utility) {
            let result = Result { _ = try Self.withAccess(folder) { try Self.write(file, to: $0, now: now) } }
            await MainActor.run {
                self.writing = false
                switch result {
                case .success:
                    self.finished(at: now)
                case let .failure(error):
                    self.setError(L("Не получилось сохранить автокопию: %@", error.localizedDescription))
                }
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
        }
    }

    /// Записать копию дня (`Netto-auto-ГГГГ-ММ-ДД.json`) и удалить автокопии сверх `AutoBackup.keep`.
    nonisolated static func write(_ backup: BackupFile, to folder: URL, now: Date,
                                  calendar: IsraelCalendar = .shared) throws -> URL {
        let bytes = try backup.encoded()
        let target = folder.appendingPathComponent(AutoBackup.fileName(for: now, calendar: calendar))
        try coordinate(target, options: .forReplacing) { try bytes.write(to: $0, options: .atomic) }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in AutoBackup.filesToRemove(names) {
            try? coordinate(folder.appendingPathComponent(name), options: .forDeleting) {
                try FileManager.default.removeItem(at: $0)
            }
        }
        return target
    }

    // MARK: - Помощники

    /// Папка из закладки; устаревшая закладка обновляется; папка не открывается — ошибка в разделе.
    private func resolveFolder() throws -> URL? {
        guard let bookmark = defaults.data(forKey: Key.folder) else { return nil }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            if stale, let fresh = try? Self.withAccess(url, {
                try $0.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            }) {
                defaults.set(fresh, forKey: Key.folder)
            }
            return url
        } catch {
            setError(L("Папка автокопии недоступна — выбери её заново."))
            throw error
        }
    }

    private func finished(at date: Date) {
        lastBackupAt = date
        defaults.set(date, forKey: Key.lastBackup)
        setError(nil)
    }

    private func setError(_ text: String?) {
        lastError = text
        if let text {
            defaults.set(text, forKey: Key.lastError)
        } else {
            defaults.removeObject(forKey: Key.lastError)
        }
    }

    /// Доступ к папке из «Файлов» — на время работы с ней.
    private nonisolated static func withAccess<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return try body(url)
    }

    /// Запись или удаление через `NSFileCoordinator`: файл в iCloud Drive меняется так, как ждёт iCloud.
    private nonisolated static func coordinate(_ url: URL, options: NSFileCoordinator.WritingOptions,
                                               _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
            do {
                try body(url)
            } catch {
                bodyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let bodyError { throw bodyError }
    }
}
