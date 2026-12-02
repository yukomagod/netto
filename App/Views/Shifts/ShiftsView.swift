import SwiftUI
import NettoCore

/// Смены месяца по дням. Правка и удаление — бесплатно и без ограничений.
struct ShiftsView: View {
    @Environment(AppModel.self) private var model
    @State private var month = IsraelCalendar.shared.yearMonth(Date())
    @State private var editing: EditRequest?

    init() {}

    struct EditRequest: Identifiable {
        let id = UUID()
        let shift: Shift
        let isNew: Bool
    }

    private struct DayGroup: Identifiable {
        let id: Date
        let shifts: [Shift]
    }

    private var groups: [DayGroup] {
        let range = model.calendar.monthRange(month)
        let shifts = model.data.shifts.filter { range.contains($0.start) && $0.end != nil }
        return Dictionary(grouping: shifts) { model.calendar.workDay(of: $0.start) }
            .map { DayGroup(id: $0.key, shifts: $0.value.sorted { $0.start < $1.start }) }
            .sorted { $0.id > $1.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { month = month.adding(months: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Предыдущий месяц")
                        Spacer()
                        Text(Fmt.month(month)).font(.headline)
                        Spacer()
                        Button { month = month.adding(months: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Следующий месяц")
                    }
                }
                if let active = model.activeShift, model.calendar.yearMonth(active.start) == month {
                    Section("Сейчас") {
                        Button { editing = EditRequest(shift: active, isNew: false) } label: {
                            ShiftRow(shift: active, rules: model.data.job, calendar: model.calendar)
                        }
                        .accessibilityIdentifier("activeShiftRow")
                    }
                }
                if groups.isEmpty {
                    Section {
                        Text("Смен в этом месяце нет. Нажми «+», чтобы добавить.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(groups) { group in
                    Section(Fmt.day(group.id)) {
                        ForEach(group.shifts) { shift in
                            Button { editing = EditRequest(shift: shift, isNew: false) } label: {
                                ShiftRow(shift: shift, rules: model.data.job, calendar: model.calendar)
                            }
                            .accessibilityIdentifier("shiftRow-\(shift.id.uuidString)")
                            .swipeActions {
                                Button(role: .destructive) { model.delete(shift.id) } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Смены")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = EditRequest(shift: newShift(), isNew: true) } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Добавить смену")
                }
            }
            .sheet(item: $editing) { request in
                ShiftEditSheet(shift: request.shift, isNew: request.isNew)
            }
        }
    }

    private func newShift() -> Shift {
        let today = model.calendar.workDay(of: Date())
        let start = today.addingTimeInterval(8 * 3600)
        return Shift.manual(start: start, end: start.addingTimeInterval(516 * 60), breakMinutes: 0)
    }
}

/// Строка смены: дата, время, бейджи, сумма.
struct ShiftRow: View {
    let shift: Shift
    let rules: JobRules
    let calendar: IsraelCalendar

    var body: some View {
        let now = Date()
        let split = DaySplitter.split([shift], rules: rules, now: now, calendar: calendar).first
        let minutes = split?.minutes ?? [:]
        let amount = ShiftProjection.earned(shift, rules: rules, now: shift.end ?? now, calendar: calendar)
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(Fmt.weekday(shift.start)).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(Fmt.dayNumber(shift.start)).font(.headline)
            }
            .frame(width: 40, height: 40)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(Fmt.time(shift.start)) – \(shift.end.map(Fmt.time) ?? "сейчас")")
                        .font(.subheadline.weight(.semibold))
                    if (minutes[.ot125] ?? 0) + (minutes[.ot150] ?? 0) > 0 {
                        Badge(text: "переработка", color: Palette.ot1)
                    }
                    if (minutes[.rest150] ?? 0) + (minutes[.rest175] ?? 0) + (minutes[.rest200] ?? 0) > 0 {
                        Badge(text: "шабат", color: Palette.rest)
                    }
                    if split?.isNight == true {
                        Badge(text: "ночь", color: Palette.night)
                    }
                }
                Text(Fmt.hours(minutes.filter { $0.key != .hashlama }.values.reduce(0, +)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.money(amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .foregroundStyle(.primary)
    }
}

struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}
