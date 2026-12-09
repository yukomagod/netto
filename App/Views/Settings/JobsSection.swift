import SwiftUI
import NettoCore

/// Места работы: переключить, добавить, переименовать, удалить. У каждой свои смены, ставка и налоги.
struct JobsSection: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var newName = ""
    @State private var newRate = ""
    @State private var renaming: JobEntry?
    @State private var renameText = ""
    @State private var deleting: JobEntry?
    @State private var blocked = false

    var body: some View {
        Section(L("Места работы")) {
            ForEach(model.jobs) { entry in
                Button {
                    if entry.id != model.activeJobID, !model.switchJob(to: entry.id) { blocked = true }
                } label: {
                    HStack {
                        Text(entry.name.isEmpty ? L("Работа") : entry.name).foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if entry.id == model.activeJobID {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .swipeActions {
                    if model.jobs.count > 1 {
                        Button(L("Удалить"), role: .destructive) { deleting = entry }
                    }
                    Button(L("Переименовать")) { renameText = entry.name; renaming = entry }
                        .tint(.gray)
                }
            }
            Button(L("Добавить работу")) { newName = ""; newRate = ""; adding = true }
        }
        .alert(L("Добавить работу"), isPresented: $adding) {
            TextField(L("Название"), text: $newName)
            TextField(L("Ставка в час"), text: $newRate).keyboardType(.decimalPad)
            Button(L("Добавить")) {
                let rate = Decimal(string: newRate.replacingOccurrences(of: ",", with: ".")) ?? 0
                _ = model.addJob(name: newName, hourlyRate: rate)
            }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Налоги скопируются из текущей работы, смены — нет. Ставку впиши новую."))
        }
        .alert(L("Переименовать"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("Название"), text: $renameText)
            Button(L("Сохранить")) {
                if let entry = renaming { model.renameJob(entry.id, to: renameText) }
            }
            Button(L("Отмена"), role: .cancel) {}
        }
        .confirmationDialog(deleting.map { L("Удалить «%@»?", $0.name) } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(L("Удалить"), role: .destructive) {
                if let entry = deleting { model.deleteJob(entry.id) }
            }
            Button(L("Отмена"), role: .cancel) {}
        } message: {
            Text(L("Смены, надбавки и поездки этой работы удалятся. Вернуть нельзя."))
        }
        .alert(L("Сначала закончи смену"), isPresented: $blocked) {
            Button("OK", role: .cancel) {}
        }
    }
}
