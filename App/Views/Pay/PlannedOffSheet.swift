import SwiftUI
import NettoCore

/// Дни, когда я заранее знаю, что не работаю: прогноз месяца их не считает рабочими.
struct PlannedOffSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Date()

    private var today: Date { model.calendar.workDay(of: model.clock.now) }
    private var upcoming: [Date] {
        model.data.plannedOff.filter { $0 >= today }.sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker(L("День"), selection: $picked, in: today..., displayedComponents: .date)
                    Button(L("Добавить выходной")) {
                        let day = model.calendar.workDay(of: picked)
                        if !model.data.plannedOff.contains(where: { model.calendar.workDay(of: $0) == day }) {
                            model.togglePlannedOff(day)
                        }
                    }
                    .accessibilityIdentifier("addPlannedOff")
                } footer: {
                    Text(L("Прогноз месяца не будет ждать смен в эти дни."))
                }
                Section(L("Мои выходные")) {
                    if upcoming.isEmpty {
                        Text(L("Пока нет")).foregroundStyle(.secondary)
                    }
                    ForEach(upcoming, id: \.self) { day in
                        Text(day, format: .dateTime.weekday(.wide).day().month(.wide))
                    }
                    .onDelete { offsets in
                        let days = upcoming
                        for index in offsets { model.togglePlannedOff(days[index]) }
                    }
                }
            }
            .navigationTitle(L("Мои выходные"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Готово")) { dismiss() }
                }
            }
        }
    }
}
