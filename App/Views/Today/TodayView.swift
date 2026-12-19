import SwiftUI
import NettoCore

struct TodayView: View {
    var launchDelay: Double = 0
    var openPay: () -> Void = {}

    init(launchDelay: Double = 0, openPay: @escaping () -> Void = {}) {
        self.launchDelay = launchDelay
        self.openPay = openPay
    }

    @Environment(AppModel.self) private var model
    /// Круг «Начать смену» растёт вместе с крупным шрифтом.
    @ScaledMetric(relativeTo: .headline) private var startSize: CGFloat = 176
    @Environment(SigningMonitor.self) private var signing
    @Environment(\.openURL) private var openURL
    @State private var editingStart = false
    @State private var newShift: Shift?
    @State private var revealed = false
    /// Месяц для карточки: полный расчёт — раз в минуту, каждую секунду — только доля минуты.
    @State private var monthCache = MonthCardCache()
    /// «Сегодня» на экране: только тогда таймер и месяц тикают каждую секунду; на других вкладках —
    /// редко, чтобы не занимать телефон тем, чего не видно.
    @State private var onScreen = true
    /// Демо (UI-тесты, скриншоты): таймеры раз в минуту — робот на медленных машинах CI ждёт, пока экран затихнет.
    private static let demo = ProcessInfo.processInfo.arguments.contains("-demoScenario")
    @State private var startError: String?
    /// Начать, перерыв, вернуться, закончить — подтверждаются вторым нажатием на ту же кнопку.
    @State private var confirm = ConfirmState()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Дата — по часам: экран, открытый с вечера, после полуночи показывает новый день.
                    TimelineView(.everyMinute) { context in
                        Text(Fmt.day(context.date))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if signing.showBanner, let days = signing.daysLeft {
                        signingBanner(days: days)
                    }
                    TimelineView(.periodic(from: .now, by: onScreen && !Self.demo ? 1 : 60)) { context in
                        shiftCard(now: context.date)
                    }
                    if model.data.job.travel == .trips || TripTracker.shared.state == .running {
                        TripCard()
                    }
                    // Месяц — в реальном времени, как «Заработано»: идёт смена — каждую секунду, иначе раз в полминуты.
                    TimelineView(.periodic(from: .now, by: onScreen && model.activeShift != nil && !Self.demo ? 1 : 30)) { context in
                        monthCard(now: context.date)
                    }
                    .offset(y: revealed ? 0 : 28)
                    .opacity(revealed ? 1 : 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.85).delay(launchDelay + 0.25), value: revealed)
                    lastShift
                        .offset(y: revealed ? 0 : 36)
                        .opacity(revealed ? 1 : 0)
                        .animation(.spring(response: 0.6, dampingFraction: 0.85).delay(launchDelay + 0.35), value: revealed)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L("Сегодня"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text(L("%@ · %@/ч", model.data.job.displayName, Fmt.rate(model.data.job.hourlyRate)))
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
            }
            .sheet(item: $newShift) { shift in
                ShiftEditSheet(shift: shift, isNew: true)
            }
            .sheet(isPresented: $editingStart) {
                StartTimeSheet()
                    .presentationDetents([.medium])
            }
            .alert(L("Смена уже записана"), isPresented: Binding(get: { startError != nil }, set: { if !$0 { startError = nil } })) {
                Button(L("Понятно"), role: .cancel) {}
            } message: {
                Text(startError ?? "")
            }
            .onAppear {
                withAnimation(.easeOut(duration: 0.9).delay(launchDelay + 0.1)) { revealed = true }
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .sensoryFeedback(.impact(weight: .light), trigger: confirm.armed)
    }

    // MARK: - Активная смена или старт

    @ViewBuilder
    private func shiftCard(now: Date) -> some View {
        if let shift = model.activeShift {
            let status = TodayStatus(shift: shift, among: model.data.shifts, rules: model.data.job, now: now,
                                     display: model.data.settings.earningsDisplay)
            Card {
                VStack(spacing: 12) {
                    HStack {
                        // Перерыв — серым: янтарный в Netto — это переработка.
                        Circle().fill(model.isOnBreak ? Color.secondary : Palette.positive).frame(width: 8, height: 8)
                        Text(model.isOnBreak ? L("Перерыв") : L("Идёт смена · с %@", Fmt.time(shift.start)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model.isOnBreak ? Color.secondary : Palette.positive)
                        Spacer()
                        Button(L("Изменить")) { editingStart = true }
                            .font(.subheadline.weight(.semibold))
                    }
                    ShiftRing(arcs: status.arcs, reveal: revealed ? 1 : 0, paused: model.isOnBreak) {
                        VStack(spacing: 2) {
                            Text(Fmt.hms(seconds: status.elapsedSeconds))
                                .font(.system(size: 30, weight: .bold).monospacedDigit())
                                .accessibilityIdentifier("ringElapsed")
                            Text(status.caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .accessibilityIdentifier("goalCaption")
                        }
                        .frame(maxWidth: 132)
                    }
                    .frame(width: 188, height: 188)
                    HStack(spacing: 10) {
                        stat(L("Заработано"), Fmt.money(status.earned), color: .primary, id: "earnedNow")
                        stat(L("Ставка сейчас"), status.rateLabel, color: status.rateColor, id: "rateNow")
                    }
                    Label(status.nextEvent, systemImage: "bell")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("nextEventText")
                    HStack(spacing: 10) {
                        Button(breakTitle) {
                            guard confirm.confirm("break") else { return }
                            model.toggleBreak()
                            LiveActivityController.shared.syncSoon(model: model)
                        }
                        .buttonStyle(FilledButtonStyle(
                            background: confirm.isArmed("break") ? Palette.ot1 : Color(.tertiarySystemFill),
                            foreground: confirm.isArmed("break") ? .white : .primary))
                        .accessibilityIdentifier("breakButton")
                        Button(confirm.isArmed("end") ? L("Точно закончить?") : L("Закончить")) {
                            guard confirm.confirm("end") else { return }
                            model.endShift()
                            LiveActivityController.shared.syncSoon(model: model)
                        }
                        .buttonStyle(FilledButtonStyle(background: confirm.isArmed("end") ? Palette.ot1 : .accentColor))
                        .accessibilityIdentifier("endShiftButton")
                    }
                    if model.isOnBreak {
                        Button(L("Отменить перерыв: нажал случайно")) {
                            model.cancelBreak()
                            LiveActivityController.shared.syncSoon(model: model)
                        }
                        .font(.footnote)
                        .accessibilityIdentifier("cancelBreakButton")
                    }
                }
            }
        } else {
            Card {
                VStack(spacing: 14) {
                    Button {
                        guard confirm.confirm("start") else { return }
                        do {
                            try model.startShift()
                        } catch {
                            startError = model.startRefusal(error)
                            return
                        }
                        Task {
                            // Сначала ответ на запрос уведомлений, потом напоминания: иначе в первый день их не будет.
                            await NotificationScheduler.shared.requestPermission()
                            await LiveActivityController.shared.sync(model: model)
                        }
                    } label: {
                        VStack(spacing: 10) {
                            Image(systemName: confirm.isArmed("start") ? "checkmark" : "play.fill").font(.system(size: 36))
                            Text(confirm.isArmed("start") ? L("Точно начать?") : L("Начать смену")).font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(width: startSize, height: startSize)
                        .background(confirm.isArmed("start") ? Palette.ot1 : Color.accentColor, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("startShiftButton")
                    Text(confirm.isArmed("start") ? L("Нажми ещё раз, чтобы подтвердить") : L("Нажми, когда начал работать"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button(L("+ Вручную")) { newShift = defaultNewShift() }
                            .buttonStyle(FilledButtonStyle(background: Color(.tertiarySystemFill), foreground: .primary))
                        Button(L("Как вчера")) { newShift = likeLastShift() }
                            .buttonStyle(FilledButtonStyle(background: Color(.tertiarySystemFill), foreground: .primary))
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func stat(_ title: String, _ value: String, color: Color, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 19, weight: .bold).monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.3), value: value)
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
    }

    /// «Перерыв» / «Вернуться»; ждёт подтверждения — «Точно …?».
    private var breakTitle: String {
        switch (model.isOnBreak, confirm.isArmed("break")) {
        case (false, false): return L("Перерыв")
        case (false, true): return L("Точно перерыв?")
        case (true, false): return L("Вернуться")
        case (true, true): return L("Точно вернуться?")
        }
    }

    // MARK: - Месяц и последняя смена

    private var currentMonth: YearMonth { model.calendar.yearMonth(Date()) }

    private func monthCard(now: Date) -> some View {
        let live = monthCache.live(model: model, month: currentMonth, now: now)
        let result = live.result
        return Button(action: openPay) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(verbatim: L10n.directionMark + "\(Fmt.month(currentMonth)) · \(Fmt.number(live.minutes / 60, fraction: 2))\(L(" ч"))")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                        Text(L("брутто %@ ›", Fmt.money(result.gross)))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        // «≈» — отдельно от суммы: в иврите в одной строке он вставал после неё.
                        Text(verbatim: "≈").font(.title2.bold())
                        Text(Fmt.money(result.net))
                            .font(.title2.bold().monospacedDigit())
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.3), value: result.net)
                        Text(L("на руки")).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let average = ShiftAverage.of(model.data.shifts, in: currentMonth, calendar: model.calendar).averageSeconds {
                        Text(L("Смен отработано %@ · средняя %@", ShiftAverage.of(model.data.shifts, in: currentMonth, calendar: model.calendar).count, Fmt.hm(seconds: average)))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if let forecast = MonthForecast.total(soFar: result.net, month: currentMonth, now: now, shifts: model.data.shifts, daysOff: model.data.plannedOff, calendar: model.calendar) {
                        Text(L("Прогноз на месяц ≈ %@", Fmt.money(forecast)))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    GrossStripe(lines: result.lines, height: 8)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var lastShift: some View {
        if let shift = model.data.shifts.last(where: { $0.end != nil }), let end = shift.end {
            let amount = ShiftProjection.earned(shift, among: model.data.shifts, rules: model.data.job, now: end,
                                                calendar: model.calendar)
            Card {
                HStack(spacing: 12) {
                    VStack(spacing: 0) {
                        Text(Fmt.weekday(shift.start)).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        Text(Fmt.dayNumber(shift.start)).font(.headline)
                    }
                    .frame(width: 42, height: 42)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Fmt.time(shift.start)) – \(Fmt.time(end))").font(.subheadline.weight(.semibold))
                        Text(L("Последняя смена")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.money(amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
    }

    // MARK: - Подпись

    private func signingBanner(days: Int) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.ot1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(days == 0 ? L("Подпись истекает сегодня")
                         : days == 1 ? L("Подпись истекает завтра") : L("Подпись истекает через %@ дн.", days))
                        .font(.subheadline.weight(.semibold))
                    Text(L("Открой AltStore и нажми Refresh All")).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Button("AltStore") {
                        if let url = URL(string: "altstore://") { openURL(url) }
                    }
                    Button(confirm.isArmed("signing") ? L("Точно обновил?") : L("Обновил")) {
                        guard confirm.confirm("signing") else { return }
                        signing.markUpdated(using: NotificationScheduler.shared)
                    }
                        .accessibilityIdentifier("signingUpdatedButton")
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .accessibilityIdentifier("signingBanner")
    }

    // MARK: - Новые смены

    /// Новая смена с 8:00 длиной в обычный день страны (Израиль 8:36, остальные 8 ч).
    private func defaultNewShift() -> Shift {
        let day = model.calendar.workDay(of: Date())
        let start = model.calendar.calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
        let length = model.data.job.jurisdiction.lawDayMinutes
        return Shift.manual(start: start, end: start.addingTimeInterval(Double(length) * 60), breakMinutes: 0)
    }

    private func likeLastShift() -> Shift {
        guard let last = model.data.shifts.last(where: { $0.end != nil }), let end = last.end else {
            return defaultNewShift()
        }
        let cal = model.calendar.calendar
        let lastDay = model.calendar.workDay(of: last.start)
        let days = cal.dateComponents([.day], from: lastDay, to: model.calendar.workDay(of: Date())).day ?? 0
        let start = cal.date(byAdding: .day, value: days, to: last.start) ?? last.start
        let newEnd = cal.date(byAdding: .day, value: days, to: end) ?? end
        return Shift.manual(start: start, end: newEnd, breakMinutes: last.closedBreakMinutes)
    }
}

/// Исправить время начала идущей смены.
struct StartTimeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var error: String?
    @State private var rows: [BreakRow] = []
    @State private var opened: [BreakPeriod] = []
    @State private var openedStart = Date()

    /// Перерыв в окне правки: время, с каким открыли, и то, что меняют (секунды сохраняются, пока время не трогали).
    private struct BreakRow: Identifiable {
        let id = UUID()
        let original: BreakPeriod
        var start: Date
        var end: Date?

        init(_ period: BreakPeriod) {
            original = period
            start = period.start
            end = period.end
        }

        var period: BreakPeriod {
            BreakPeriod(start: ShiftEditSheet.picked(start, opened: original.start),
                        end: end.map { ShiftEditSheet.picked($0, opened: original.end ?? $0) })
        }
    }

    init() {}

    private func endBinding(_ row: Binding<BreakRow>) -> Binding<Date> {
        Binding(get: { row.wrappedValue.end ?? Date() }, set: { row.wrappedValue.end = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("Начало смены"), selection: $start, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                if !rows.isEmpty {
                    Section(L("Перерывы")) {
                        ForEach($rows) { $row in
                            DatePicker(L("Начало перерыва"), selection: $row.start, in: start...Date(),
                                       displayedComponents: [.date, .hourAndMinute])
                            if row.end != nil {
                                DatePicker(L("Конец перерыва"), selection: endBinding($row), in: row.start...Date(),
                                           displayedComponents: [.date, .hourAndMinute])
                            } else {
                                Text(L("Перерыв идёт сейчас")).foregroundStyle(.secondary)
                            }
                            Button(L("Убрать перерыв"), role: .destructive) {
                                rows.removeAll { $0.id == row.id }
                            }
                        }
                    }
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle(L("Когда начал"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Отмена")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Готово")) {
                        // Начало пишется, только если его меняли (иначе пропали бы секунды); перерывы — только если их
                        // правили и с экрана блокировки их не трогали, пока лист открыт: иначе их время потерялось бы.
                        let edited = rows.map(\.period)
                        let breaksEdited = edited != opened
                        if breaksEdited, model.activeShift?.breaks != opened {
                            error = L("Перерывы изменились, пока окно было открыто. Закрой и открой его снова.")
                            return
                        }
                        do {
                            try model.updateActive(start: start == openedStart ? nil : start,
                                                   breaks: breaksEdited ? edited : nil)
                        } catch ShiftError.badBreaks {
                            self.error = L("Перерывы должны быть внутри смены, до «сейчас» и не пересекаться.")
                            return
                        } catch {
                            self.error = L("В это время уже есть другая смена — часы посчитались бы дважды.")
                            return
                        }
                        LiveActivityController.shared.syncSoon(model: model)
                        dismiss()
                    }
                }
            }
            .onAppear {
                start = model.activeShift?.start ?? Date()
                openedStart = start
                opened = model.activeShift?.breaks ?? []
                rows = opened.map(BreakRow.init)
            }
        }
    }
}
