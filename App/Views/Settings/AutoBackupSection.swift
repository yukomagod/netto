import SwiftUI
import UniformTypeIdentifiers
import NettoCore

/// Настройки → «Автокопия в iCloud Drive»: папка, последняя копия, «Сделать копию сейчас», выключить.
struct AutoBackupSection: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var folderError: String?
    /// «Выключить автокопию» — второе нажатие подтверждает.
    @State private var confirm = ConfirmState()
    private var auto: AutoBackupService { AutoBackupService.shared }

    var body: some View {
        Section {
            if let folder = auto.folderName {
                row(L("Папка"), folder)
                row(L("Последняя копия"), auto.lastBackupAt.map { Fmt.fullDay($0) + ", " + Fmt.time($0) } ?? L("ещё не было"))
                    .accessibilityIdentifier("autoBackupLast")
                if let error = auto.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Button {
                    try? auto.backUpNow(model.makeBackup(), now: model.clock.now)
                } label: {
                    Label(L("Сделать копию сейчас"), systemImage: "icloud.and.arrow.up")
                }
                // Данные не прочитались или заперты — копия чистого листа легла бы поверх настоящих.
                .disabled(!model.autoBackupAllowed)
                Button {
                    choosing = true
                } label: {
                    Label(L("Сменить папку"), systemImage: "folder")
                }
                .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder], onCompletion: chose)
                Button(confirm.isArmed("turnOff") ? L("Точно выключить автокопию?") : L("Выключить автокопию")) {
                    guard confirm.confirm("turnOff") else { return }
                    auto.turnOff()
                }
                .foregroundStyle(confirm.isArmed("turnOff") ? Palette.ot1 : Color.red)
            } else {
                Button {
                    choosing = true
                } label: {
                    Label(L("Выбрать папку для автокопии"), systemImage: "icloud.and.arrow.up")
                }
                .accessibilityIdentifier("autoBackupChoose")
                .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder], onCompletion: chose)
            }
            if let folderError {
                Text(folderError).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text(L("Автокопия в iCloud Drive"))
        } footer: {
            Text(L("Выбери папку в iCloud Drive, например «Netto»: когда выходишь из приложения после изменений, Netto сам кладёт туда копию, а iCloud уносит её в облако. Хранятся последние 30 копий; вернуть данные — «Восстановить из копии» выше."))
        }
    }

    /// Папка выбрана: запомнить и сразу положить первую копию (если данные настоящие).
    private func chose(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else { return }
        do {
            try auto.setFolder(url)
            folderError = nil
            if model.autoBackupAllowed {
                try? auto.backUpNow(model.makeBackup(), now: model.clock.now)
            }
        } catch {
            folderError = L("Не получилось открыть папку: %@", error.localizedDescription)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
