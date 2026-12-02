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
    @State private var startError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Fmt.day(Date()))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if signing.showBanner, let days = signing.daysLeft {
                        signingBanner(days: days)
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        shiftCard(now: context.date)
                    }
                    if model.data.job.travel == .trips || TripTracker.shared.state == .running {
                        TripCard()
                    }
                    // Месяц — в реальном времени, как «Заработано»: идёт смена — каждую секунду, иначе раз в полминуты.
                    TimelineView(.periodic(from: .now, by: model.activeShift == nil ? 30 : 1)) { context in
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
                        Circle().fill(model.isOnBreak ? Palette.ot1 : Palette.positive).frame(width: 8, height: 8)
                        Text(model.isOnBreak ? L("Перерыв") : L("Идёт смена · с %@", Fmt.time(shift.start)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model.isOnBreak ? Palette.ot1 : Palette.positive)
                        Spacer()
                        Button(L("Изменить")) { editingStart = true }
                            .font(.subheadline.weight(.semibold))
                    }
                    ShiftRing(arcs: status.arcs, reveal: revealed ? 1 : 0) {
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
                        Button(model.isOnBreak ? L("Вернуться") : L("Перерыв")) {
                            model.toggleBreak()
                            LiveActivityController.shared.syncSoon(model: model)
                        }
                        .buttonStyle(FilledButtonStyle(background: Color(.tertiarySystemFill), foreground: .primary))
                        .accessibilityIdentifier("breakButton")
                        Button(L("Закончить")) {
                            model.endShift()
                            LiveActivityController.shared.syncSoon(model: model)
                        }
                        .buttonStyle(FilledButtonStyle(background: .accentColor))
                        .accessibilityIdentifier("endShiftButton")
                    }
                }
            }
        } else {
            Card {
                VStack(spacing: 14) {
                    Button {
                        do {
                            try model.startShift()
                        } catch {
                            startError = L("Сейчас уже идёт смена, записанная вручную. Поправь её во вкладке «Смены».")
                            return
                        }
                        Task {
                            // Сначала ответ на запрос уведомлений, потом напоминания: иначе в первый день их не будет.
                            await NotificationScheduler.shared.requestPermission()
                            await LiveActivityController.shared.sync(model: model)
                        }
                    } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "play.fill").font(.system(size: 36))
                            Text(L("Начать смену")).font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(width: startSize, height: startSize)
                        .background(Color.accentColor, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("startShiftButton")
                    Text(L("Нажми, когда начал работать"))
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

    // MARK: - Месяц и последняя смена

    private var currentMonth: YearMonth { model.calendar.yearMonth(Date()) }

    private func monthCard(now: Date) -> some View {
        let result = model.month(currentMonth)
        let minute = runningMinute(now: now)
        let live = result.live(minuteMoney: minute.money, minuteShare: minute.share)
        let total = max(result.lines.compactMap(\.minutes).reduce(0, +), 1)
        return Button(action: openPay) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(Fmt.month(currentMonth)) · \(Fmt.number(live.minutes / 60, fraction: 2))\(L(" ч"))")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                        Text(L("брутто %@ ›", Fmt.money(live.gross)))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("≈ \(Fmt.money(live.net))")
                            .font(.title2.bold().monospacedDigit())
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.3), value: live.net)
                        Text(L("на руки")).font(.footnote).foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(result.lines.filter { ($0.minutes ?? 0) > 0 }) { line in
                                Palette.color(line.category)
                                    .frame(width: max(2, geo.size.width * CGFloat(line.minutes ?? 0) / CGFloat(total)))
                            }
                        }
                    }
                    .frame(height: 8)
                    .clipShape(Capsule())
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Идущая минута идущей смены: какая её доля прошла (0…1) и сколько за неё заработано — чтобы месяц тикал
    /// вместе с «Заработано». На перерыве и при «по минутам, как считает зарплата» — ничего.
    private func runningMinute(now: Date) -> (money: Decimal, share: Decimal) {
        guard model.data.settings.earningsDisplay == .perSecond, let shift = model.activeShift, !model.isOnBreak
        else { return (0, 0) }
        let status = ShiftProjection.status(shift, among: model.data.shifts, rules: model.data.job, now: now,
                                            calendar: model.calendar, display: .perSecond)
        let seconds = max(0, now.timeIntervalSince(shift.start)).truncatingRemainder(dividingBy: 60)
        return (max(0, status.live - status.earned), Decimal(seconds / 60))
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
                Button("AltStore") {
                    if let url = URL(string: "altstore://") { openURL(url) }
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

    init() {}

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("Начало смены"), selection: $start, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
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
                        do {
                            try model.setActiveStart(start)
                            LiveActivityController.shared.syncSoon(model: model)
                            dismiss()
                        } catch {
                            self.error = L("В это время уже есть другая смена — часы посчитались бы дважды.")
                        }
                    }
                }
            }
            .onAppear { start = model.activeShift?.start ?? Date() }
        }
    }
}
