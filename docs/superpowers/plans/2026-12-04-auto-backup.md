# Автокопия в iCloud Drive — план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Netto сам сохраняет копию данных в папку iCloud Drive, выбранную пользователем, — после изменений, при уходе из приложения и при запуске.

**Architecture:** Чистая логика (имя файла, какие копии удалить, пора ли копировать) — в NettoCore (`AutoBackup`). Доступ к папке (закладка), запись через `NSFileCoordinator`, состояние в `UserDefaults` — в приложении (`AutoBackupService`, `@Observable`, главный поток; запись — в фоне). Модель отмечает настоящие изменения; `NettoApp` запускает копию при уходе в фон и при открытии; раздел в «Резервной копии» — выбор папки и состояние.

**Tech Stack:** Swift 5.9, SwiftUI (iOS 17), Foundation (`URL.bookmarkData`, `NSFileCoordinator`), XCTest; тесты только на CI (GitHub Actions).

**Spec:** `docs/superpowers/specs/2026-12-03-netto-next-features-design.md`, раздел 10.

## Global Constraints

- Имя файла: `Netto-auto-ГГГГ-ММ-ДД.json`, одна копия на день, за день перезаписывается.
- Хранятся последние 30 автокопий; удаляются только файлы с этим именем.
- Содержимое — `BackupFile` (как у ручной копии); ключ Claude не попадает.
- Закладка папки и дата последней копии — в `UserDefaults`, не в `AppData`.
- Все тексты — `L("…")` с переводами en/uk/he; ключи со словом «тлуш» — ещё и в `ruPlain`.
- Перед каждым push — `tools/privacy-check.ps1`; коммиты — от `284427036+yukomagod@users.noreply.github.com`.

## Review Focus

1. Папку удалили или переименовали в «Файлах» → закладка не открывается: раздел показывает ошибку, приложение работает, данные целы.
2. В папке iCloud Drive лежат незагруженные копии (`.Netto-auto-….json.icloud`) → считаются своими при удалении старых (тест в задаче 1).
3. Приложение закрыли до копии → при следующем запуске копия делается (тест «пора» в задаче 1).
4. Уход в фон: запись не держит главный поток и успевает в фоновом задании.
5. Автокопия восстанавливается обычным «Восстановить из копии» (тест: файл автокопии читается `BackupFile.decode`, задача 2).

---

### Task 1: Ядро — `AutoBackup`

**Files:**
- Create: `Packages/NettoCore/Sources/NettoCore/Storage/AutoBackup.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/AutoBackupTests.swift`

**Interfaces:**
- Produces:
  - `AutoBackup.keep: Int` (30)
  - `AutoBackup.fileName(for date: Date, calendar: IsraelCalendar = .shared) -> String`
  - `AutoBackup.filesToRemove(_ names: [String], keep: Int = keep) -> [String]` — имена как в папке (с `.icloud`, если так лежат), от старых к новым
  - `AutoBackup.isDue(lastBackup: Date?, lastChange: Date?) -> Bool`

- [ ] **Step 1: тесты**
  - `testFileNameIsDated`: `fileName(for: c.date(2026, 12, 4, 18, 50))` == `"Netto-auto-2026-12-04.json"`.
  - `testRemovesOnlyOldestOwnCopies`: 32 автокопии с 2026-11-01 по 2026-12-02 (одна из них — `.Netto-auto-2026-11-02.json.icloud`), плюс `"Netto-копия-2026-11-01.json"` и `"notes.txt"` → `filesToRemove(names, keep: 30)` == `["Netto-auto-2026-11-01.json", ".Netto-auto-2026-11-02.json.icloud"]`.
  - `testDue`: `(nil, nil)` → true; `(10:00, nil)` → false; `(10:00, 09:00)` → false; `(10:00, 11:00)` → true.
- [ ] **Step 2: красный прогон** на `ci/*` — ожидается «cannot find 'AutoBackup'».
- [ ] **Step 3: код.** Своё имя — `^Netto-auto-\d{4}-\d{2}-\d{2}\.json$` после снятия ведущей точки и хвоста `.icloud`; порядок — по дате в имени.
- [ ] **Step 4: зелёный прогон.** **Step 5: коммит.**

### Task 2: Приложение — `AutoBackupService` и запуск копий

**Files:**
- Create: `App/Backup/AutoBackupService.swift`
- Modify: `App/AppModel.swift` (`flush()`), `App/NettoApp.swift` (`.background`, `.active`)
- Test: `AppTests/AutoBackupServiceTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces (`@MainActor @Observable final class AutoBackupService`):
  - `static let shared`; `init(defaults: UserDefaults)`
  - `var folderName: String?`, `var lastBackupAt: Date?`, `var lastError: String?`
  - `func setFolder(_ url: URL)` — закладка из выбранной папки, сразу копия
  - `func turnOff()`
  - `func markChanged(at date: Date)`
  - `func backUpIfDue(_ backup: BackupFile, now: Date, force: Bool = false)` — в фоне, с фоновым заданием
  - `nonisolated static func write(_ backup: BackupFile, to folder: URL, now: Date, calendar: IsraelCalendar = .shared) throws -> URL` — запись и удаление старых, через `NSFileCoordinator`

- [ ] **Step 1: тесты** (временная папка вместо iCloud):
  - `testWritesTodaysCopyThatRestores`: `write` → файл `Netto-auto-2026-12-04.json` есть, `BackupFile.decode` его читает, смен столько же.
  - `testKeepsThirtyCopies`: в папке 31 старая автокопия и `Netto-копия-2026-11-01.json` → после `write` автокопий 30, ручная на месте.
  - `testDueAfterChangeOnly`: сервис на своём `UserDefaults(suiteName:)`: без папки `backUpIfDue` ничего не пишет; `markChanged` + прошлая копия раньше → пора.
- [ ] **Step 2: красный прогон.** **Step 3: код.** `AppModel.flush()` — `markChanged`, только если `revision` изменился с прошлого сохранения. `NettoApp`: `.background` — после `flush()` копия; `.active` — копия, если пора (не в демо-сценариях).
- [ ] **Step 4: зелёный прогон.** **Step 5: коммит.**

### Task 3: Раздел «Автокопия в iCloud Drive»

**Files:**
- Modify: `App/Views/Settings/BackupSection.swift`, `Shared/Localization/L10n+en.swift`, `+uk`, `+he`

- [ ] **Step 1:** раздел: нет папки — «Выбрать папку для автокопии» (`fileImporter`, `.folder`); есть — «Папка», «Последняя копия» (или «ещё не было»), ошибка красным, «Сделать копию сейчас», «Сменить папку», «Выключить автокопию»; подпись — что, когда и сколько хранится.
- [ ] **Step 2:** переводы; проверки ключей (`l10n_check`, дубли, «тлуш»).
- [ ] **Step 3:** полный прогон CI зелёный; скриншот настроек — раздел виден. **Step 4: коммит.**
