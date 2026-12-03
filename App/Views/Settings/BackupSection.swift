import SwiftUI
import UniformTypeIdentifiers
import NettoCore

/// Файл копии для «Сохранить в Файлы».
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var bytes: Data

    init(bytes: Data) {
        self.bytes = bytes
    }

    init(configuration: ReadConfiguration) throws {
        bytes = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

/// Копия для «Поделиться»: данные берутся и файл создаётся в момент отправки, а не когда рисуется экран.
struct BackupShare: Transferable {
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let backup = await MainActor.run { AppModel.shared.makeBackup() }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(item.fileName + ".json")
            try backup.encoded().write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// Тексты резервной копии.
enum BackupText {
    /// Имя файла без расширения: «Netto-копия-2026-12-03».
    static func fileName(_ date: Date) -> String {
        BackupFile.fileName(word: L("копия"), date: date)
    }

    /// Что в копии — перед тем как заменить ею данные.
    static func summary(_ backup: BackupFile) -> String {
        let data = backup.data
        var text: String
        if let date = backup.createdAt {
            text = L("Копия от %@: смен %@, поездок %@, доплат %@", Fmt.fullDay(date),
                     data.shifts.count, data.trips.count, data.extras.count)
        } else {
            text = L("Копия без даты: смен %@, поездок %@, доплат %@", data.shifts.count, data.trips.count, data.extras.count)
        }
        // Идущая смена из копии после восстановления снова пойдёт — с её начала: сказать об этом заранее.
        if let running = data.shifts.last(where: { $0.end == nil }) {
            text += "\n" + L("В копии идёт смена: начата %@ в %@. После восстановления она продолжит идти.",
                             Fmt.fullDay(running.start), Fmt.time(running.start))
        }
        return text
    }

    /// Почему файл не подошёл — понятными словами.
    static func message(_ error: Error) -> String {
        switch error as? BackupError {
        case .notBackup?:
            return L("Это не копия Netto или файл повреждён. Данные не тронуты.")
        case let .newerVersion(version)?:
            return L("Копия сделана в более новой версии Netto (формат %@). Обнови Netto и попробуй снова. Данные не тронуты.", version)
        case nil:
            return L("Не получилось открыть файл: %@. Данные не тронуты.", error.localizedDescription)
        }
    }
}

/// Настройки → «Резервная копия»: сохранить все данные в файл и восстановить их из файла.
struct BackupSection: View {
    @Environment(AppModel.self) private var model
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    /// Прочитанная копия ждёт подтверждения.
    @State private var pending: BackupFile?
    @State private var message: String?
    @State private var failed = false
    @State private var confirm = ConfirmState()

    var body: some View {
        // Копия «до восстановления» лежит в папке приложения: есть — её можно вернуть.
        let safety = model.latestSafetyCopy()
        return Section {
            Button {
                startExport()
            } label: {
                Label(L("Сохранить копию"), systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("backupSaveButton")
            .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                          defaultFilename: BackupText.fileName(model.clock.now)) { result in
                document = nil
                switch result {
                case .success:
                    show(L("Копия сохранена."), failed: false)
                case let .failure(error):
                    if (error as? CocoaError)?.code != .userCancelled {
                        show(L("Не получилось сохранить копию: %@", error.localizedDescription), failed: true)
                    }
                }
            }
            ShareLink(item: BackupShare(fileName: BackupText.fileName(model.clock.now)),
                      preview: SharePreview(BackupText.fileName(model.clock.now))) {
                Label(L("Поделиться копией"), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("backupShareButton")
            Button {
                importing = true
            } label: {
                Label(L("Восстановить из копии"), systemImage: "arrow.counterclockwise")
            }
            .accessibilityIdentifier("backupRestoreButton")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                read(result)
            }
            if let pending {
                VStack(alignment: .leading, spacing: 6) {
                    Text(BackupText.summary(pending)).font(.subheadline.weight(.semibold))
                    Text(L("Восстановление заменит все текущие данные. Перед этим Netto сохранит их отдельной копией в своей папке."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("backupPending")
                Button(confirm.isArmed("restore") ? L("Точно заменить данные?") : L("Заменить текущие данные")) {
                    guard confirm.confirm("restore") else { return }
                    restore(pending)
                }
                .foregroundStyle(confirm.isArmed("restore") ? Palette.ot1 : Color.red)
                .accessibilityIdentifier("backupConfirmButton")
                Button(L("Не восстанавливать")) {
                    self.pending = nil
                }
            }
            if pending == nil, let safety {
                Button(confirm.isArmed("undo") ? L("Точно вернуть прежние данные?") : L("Вернуть данные до восстановления")) {
                    guard confirm.confirm("undo") else { return }
                    undoRestore()
                }
                .foregroundStyle(confirm.isArmed("undo") ? Palette.ot1 : Color.red)
                .accessibilityIdentifier("backupUndoButton")
                Text(L("Перед последним восстановлением (%@, %@) Netto сохранил прежние данные. Их можно вернуть: нынешние данные тоже сохранятся отдельной копией.",
                       Fmt.fullDay(safety.date), Fmt.time(safety.date)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(failed ? Color.red : Color.secondary)
                    .accessibilityIdentifier("backupMessage")
            }
        } header: {
            Text(L("Резервная копия"))
        } footer: {
            Text(L("В копии — смены, правила, налоги, настройки, поездки и доплаты. Ключ Claude в неё не попадает. Сохрани файл в «Файлы» или iCloud Drive: сам Netto в iCloud ничего не отправляет."))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: confirm.armed)
    }

    @MainActor
    private func show(_ text: String, failed: Bool) {
        message = text
        self.failed = failed
    }

    @MainActor
    private func startExport() {
        do {
            document = BackupDocument(bytes: try model.makeBackup().encoded())
            exporting = true
        } catch {
            show(L("Не получилось сохранить копию: %@", error.localizedDescription), failed: true)
        }
    }

    /// Файл выбран: проверить, читается ли он и какой версии. Данные пока не трогаются.
    @MainActor
    private func read(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                pending = try BackupFile.decode(try Data(contentsOf: url))
                message = nil
            } catch {
                pending = nil
                show(BackupText.message(error), failed: true)
            }
        case let .failure(error):
            if (error as? CocoaError)?.code != .userCancelled {
                show(BackupText.message(error), failed: true)
            }
        }
    }

    /// Вернуть данные из последней копии «до восстановления».
    @MainActor
    private func undoRestore() {
        do {
            try model.restore(try model.readLatestSafetyCopy())
            show(L("Прежние данные возвращены."), failed: false)
            LiveActivityController.shared.syncSoon(model: model)
        } catch {
            show(L("Не получилось вернуть данные: %@. Данные не тронуты.", error.localizedDescription), failed: true)
        }
    }

    @MainActor
    private func restore(_ backup: BackupFile) {
        do {
            try model.restore(backup)
            pending = nil
            show(L("Данные восстановлены из копии."), failed: false)
            LiveActivityController.shared.syncSoon(model: model)
        } catch {
            show(L("Не получилось восстановить: %@. Данные не тронуты.", error.localizedDescription), failed: true)
        }
    }
}
