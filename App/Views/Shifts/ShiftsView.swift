import SwiftUI
import NettoCore

/// Смены месяца по дням. Правка и удаление — бесплатно и без ограничений.
struct ShiftsView: View {
    @Environment(AppModel.self) private var model
    @State private var month = IsraelCalendar.shared.yearMonth(Date())
    @State private var editing: EditRequest?
    @State private var importing = false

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
                            .accessibilityLabel(L("Предыдущий месяц"))
                        Spacer()
                        Text(Fmt.month(month)).font(.headline)
                        Spacer()
                        Button { month = month.adding(months: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Следующий месяц"))
                    }
                }
                if let active = model.activeShift, model.calendar.yearMonth(active.start) == month {
                    Section(L("Сейчас")) {
                        Button { editing = EditRequest(shift: active, isNew: false) } label: {
                            ShiftRow(shift: active, among: model.data.shifts, rules: model.data.job, calendar: model.calendar)
                        }
                        // Без стиля кнопки строка красилась в цвет акцента целиком.
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("activeShiftRow")
                    }
                }
                if groups.isEmpty {
                    Section {
                        Text(L("Смен в этом месяце нет. Нажми «+», чтобы добавить."))
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(groups) { group in
                    Section(Fmt.day(group.id)) {
                        ForEach(group.shifts) { shift in
                            Button { editing = EditRequest(shift: shift, isNew: false) } label: {
                                ShiftRow(shift: shift, among: model.data.shifts, rules: model.data.job, calendar: model.calendar)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("shiftRow-\(shift.id.uuidString)")
                            .swipeActions {
                                Button(role: .destructive) { model.delete(shift.id) } label: {
                                    Label(L("Удалить"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(L("Смены"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = EditRequest(shift: newShift(), isNew: true) } label: {
                            Label(L("Добавить смену"), systemImage: "plus")
                        }
                        Button { importing = true } label: {
                            Label(L("Импорт из другого приложения"), systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L("Добавить смену"))
                }
            }
            .sheet(item: $editing) { request in
                ShiftEditSheet(shift: request.shift, isNew: request.isNew)
            }
            .sheet(isPresented: $importing) {
                ShiftImportSheet()
            }
        }
    }

    /// Новая смена с 8:00 длиной в обычный день страны (Израиль 8:36, остальные 8 ч).
    private func newShift() -> Shift {
        let today = model.calendar.workDay(of: Date())
        let start = model.calendar.calendar.date(bySettingHour: 8, minute: 0, second: 0, of: today) ?? today
        let length = model.data.job.jurisdiction.lawDayMinutes
        return Shift.manual(start: start, end: start.addingTimeInterval(Double(length) * 60), breakMinutes: 0)
    }
}

/// Строка смены: дата, время, часы и бейджи второй строкой, сумма (с учётом других смен недели).
struct ShiftRow: View {
    /// Квадрат с днём растёт вместе с крупным шрифтом.
    @ScaledMetric(relativeTo: .headline) private var dayBox: CGFloat = 40
    let shift: Shift
    let among: [Shift]
    let rules: JobRules
    let calendar: IsraelCalendar

    var body: some View {
        let now = shift.end ?? Date()
        let status = ShiftProjection.status(shift, among: among, rules: rules, now: now, calendar: calendar)
        let minutes = status.minutes
        let paid = PaidMinutes.minuteStarts(of: shift, now: now).count
        let overtime = [PayCategory.ot125, .ot150, .rest175, .rest200].reduce(0) { $0 + (minutes[$1] ?? 0) }
        let shabbat = [PayCategory.rest150, .rest175, .rest200].reduce(0) { $0 + (minutes[$1] ?? 0) }
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(Fmt.weekday(shift.start)).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(Fmt.dayNumber(shift.start)).font(.headline)
            }
            .frame(minWidth: dayBox, minHeight: dayBox)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Fmt.time(shift.start)) – \(shift.end.map(Fmt.time) ?? L("сейчас"))")
                    .font(.subheadline.weight(.semibold))
                let badges = HStack(spacing: 6) {
                    if overtime > 0 {
                        Badge(text: L("переработка"), color: Palette.ot1)
                    }
                    if shabbat > 0 {
                        Badge(text: rules.restWindow == .weekend ? L("выходной") : L("шабат"), color: Palette.rest)
                    }
                    if status.isNight || (minutes[.nightBonus] ?? 0) > 0 {
                        Badge(text: L("ночь"), color: Palette.night)
                    }
                }
                let hours = Text(Fmt.hours(paid)).font(.footnote).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { hours; badges }
                    VStack(alignment: .leading, spacing: 4) { hours; badges }
                }
            }
            Spacer(minLength: 8)
            Text(Fmt.money(status.earned)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .foregroundStyle(Color.primary)
        // Вся строка нажимается, и пустое место между временем и суммой тоже.
        .contentShape(Rectangle())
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
