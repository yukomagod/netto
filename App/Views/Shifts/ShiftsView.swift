import SwiftUI
import NettoCore

/// Смены месяца по дням. Правка и удаление — бесплатно и без ограничений.
struct ShiftsView: View {
    /// «Смены» на экране: только тогда идущая смена тикает каждую секунду.
    @State private var onScreen = true
    @Environment(AppModel.self) private var model
    @State private var month = IsraelCalendar.shared.yearMonth(Date())
    /// Какой месяц был текущим, когда экран последний раз сверялся с часами: смотрел текущий месяц — после
    /// полуночи 1-го числа покажет новый; листал к другому — останется на нём.
    @State private var followedMonth = IsraelCalendar.shared.yearMonth(Date())
    @Environment(\.scenePhase) private var scenePhase
    @State private var editing: EditRequest?
    @State private var importing = false
    @State private var markingAbsence = false
    /// Смахнули «Удалить» — сначала вопрос.
    @State private var deletingShift: Shift?
    @State private var deletingAbsence: Absence?

    init() {}

    struct EditRequest: Identifiable {
        let id = UUID()
        let shift: Shift
        let isNew: Bool
    }

    private struct DayGroup: Identifiable {
        let id: Date
        let shifts: [Shift]
        /// Отпуск или больничный в этот день.
        let absences: [Absence]
    }

    private var groups: [DayGroup] {
        let range = model.calendar.monthRange(month)
        let shifts = Dictionary(grouping: model.data.shifts.filter { range.contains($0.start) && $0.end != nil }) {
            model.calendar.workDay(of: $0.start)
        }
        let absences = Dictionary(grouping: model.data.absences.filter { range.contains($0.day) }) {
            model.calendar.workDay(of: $0.day)
        }
        return Set(shifts.keys).union(absences.keys)
            .map { day in
                DayGroup(id: day, shifts: (shifts[day] ?? []).sorted { $0.start < $1.start }, absences: absences[day] ?? [])
            }
            .sorted { $0.id > $1.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { month = month.adding(months: -1) } label: { Image(systemName: "chevron.backward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Предыдущий месяц"))
                        Spacer()
                        Text(Fmt.month(month)).font(.headline)
                        Spacer()
                        Button { month = month.adding(months: 1) } label: { Image(systemName: "chevron.forward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Следующий месяц"))
                    }
                }
                if let active = model.activeShift, model.calendar.yearMonth(active.start) == month {
                    Section(L("Сейчас")) {
                        Button { editing = EditRequest(shift: active, isNew: false) } label: {
                            // Идущая смена тикает, как «Заработано» на «Сегодня», — те же часы и деньги.
                            TimelineView(.periodic(from: .now, by: Self.tick(onScreen: onScreen))) { context in
                                ShiftRow(shift: active, among: model.data.shifts, rules: model.data.job, calendar: model.calendar,
                                         now: context.date, display: model.data.settings.earningsDisplay)
                            }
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
                                Button { deletingShift = shift } label: {
                                    Label(L("Удалить"), systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                        ForEach(group.absences) { absence in
                            AbsenceRow(absence: absence, onWorkedDay: !group.shifts.isEmpty)
                                .accessibilityIdentifier("absenceRow")
                                .swipeActions {
                                    Button { deletingAbsence = absence } label: {
                                        Label(L("Удалить"), systemImage: "trash")
                                    }
                                    .tint(.red)
                                }
                        }
                    }
                }
            }
            .navigationTitle(L("Смены"))
            .confirmationDialog(L("Удалить смену?"), isPresented: Binding(get: { deletingShift != nil },
                                                                         set: { if !$0 { deletingShift = nil } }),
                                titleVisibility: .visible, presenting: deletingShift) { shift in
                Button(L("Удалить"), role: .destructive) { model.delete(shift.id) }
                Button(L("Отмена"), role: .cancel) {}
            } message: { shift in
                Text(verbatim: Fmt.day(shift.start) + ", " + Fmt.time(shift.start) + (shift.end.map { "–" + Fmt.time($0) } ?? ""))
            }
            .confirmationDialog(L("Удалить отметку?"), isPresented: Binding(get: { deletingAbsence != nil },
                                                                           set: { if !$0 { deletingAbsence = nil } }),
                                titleVisibility: .visible, presenting: deletingAbsence) { absence in
                Button(L("Удалить"), role: .destructive) { model.deleteAbsence(absence.id) }
                Button(L("Отмена"), role: .cancel) {}
            } message: { absence in
                Text(verbatim: (absence.kind == .vacation ? L("Отпуск") : L("Больничный")) + " · " + Fmt.day(absence.day))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = EditRequest(shift: newShift(), isNew: true) } label: {
                            Label(L("Добавить смену"), systemImage: "plus")
                        }
                        Button { importing = true } label: {
                            Label(L("Импорт из другого приложения"), systemImage: "square.and.arrow.down")
                        }
                        if model.data.job.jurisdiction == .israel {
                            Button { markingAbsence = true } label: {
                                Label(L("Отпуск или больничный"), systemImage: "beach.umbrella")
                            }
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
            .sheet(isPresented: $markingAbsence) {
                AbsenceSheet()
            }
        }
        .onAppear {
            onScreen = true
            followCurrentMonth()
        }
        .onDisappear { onScreen = false }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { followCurrentMonth() }
        }
    }

    /// Месяц сменился, пока Netto был открыт или в фоне: экран, смотревший текущий месяц, переходит на новый.
    private func followCurrentMonth() {
        let current = model.calendar.yearMonth(Date())
        if month == followedMonth { month = current }
        followedMonth = current
    }

    /// Каждую секунду, пока экран открыт; в демо (UI-тесты) и на других вкладках — раз в минуту.
    static func tick(onScreen: Bool) -> Double {
        onScreen && !ProcessInfo.processInfo.arguments.contains("-demoScenario") ? 1 : 60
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
    /// Идущая смена: «сейчас» от таймлайна экрана (строка тикает); у закрытой — её конец.
    var now: Date? = nil
    /// Как считать «Заработано» идущей смены — как на «Сегодня» (каждую секунду или по минутам).
    var display: EarningsDisplay = .perMinute

    var body: some View {
        let now = shift.end ?? self.now ?? Date()
        let status = ShiftProjection.status(shift, among: among, rules: rules, now: now, calendar: calendar, display: display)
        let minutes = status.minutes
        // Идущая смена, дошедшая до записанной позже, — часы только до неё.
        let paid = PaidMinutes.minuteStarts(of: shift, now: status.stoppedAt ?? now).count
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
            Text(Fmt.money(shift.end == nil ? status.live : status.earned)).font(.subheadline.weight(.semibold)).monospacedDigit()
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
