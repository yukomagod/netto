import SwiftUI
import NettoCore

/// Зарплата за месяц: брутто → удержания → на руки. Каждая строка раскрывается до формулы и правила.
struct PayView: View {
    @Environment(AppModel.self) private var model
    @State private var month = IsraelCalendar.shared.yearMonth(Date())
    /// Какой месяц был текущим, когда экран последний раз сверялся с часами: смотрел текущий месяц — после
    /// полуночи 1-го числа покажет новый; листал к другому — останется на нём.
    @State private var followedMonth = IsraelCalendar.shared.yearMonth(Date())
    @Environment(\.scenePhase) private var scenePhase
    /// Смахнули «Удалить» у доплаты — сначала вопрос.
    @State private var deletingExtra: MonthExtra?
    /// Открытые правила из «Законов и ставок» (по кнопке «Правило →»).
    @State private var path: [String] = []
    /// Отчёт, открытый в просмотре внутри Netto.
    @State private var preview: ReportPreviewItem?
    @State private var reportError: String?
    @State private var showDaysOff = false
    /// Месяц «вживую», как на «Сегодня»: полный расчёт — раз в минуту, во время смены каждую секунду — доля минуты.
    @State private var cache = MonthCardCache()
    /// «Зарплата» на экране: только тогда цифры тикают каждую секунду.
    @State private var onScreen = true
    /// Доплата, открытая в листе: новая или из списка. «Новая» запоминается при открытии: после сохранения
    /// доплата уже в данных, и лист, закрываясь, показал бы «Удалить».
    @State private var editingExtra: EditingExtra?
    /// Открыта статистика за год.
    @State private var showYear = false
    /// Открыт экран «Отпуск и больничные».
    @State private var showLeave = false

    init() {}

    var body: some View {
        NavigationStack(path: $path) {
            TimelineView(.periodic(from: .now, by: tickSeconds)) { context in
            let result = cache.live(model: model, month: month, now: context.date).result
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
                    .listRowSeparator(.hidden)
                    hero(result)
                }
                if result.paramsAreFallback {
                    Section {
                        Label(L("Ставки %@ ещё не опубликованы — считаем по %@", String(month.year), String(result.paramsYear)),
                              systemImage: "info.circle")
                            .font(.footnote)
                    }
                }
                Section {
                    ForEach(result.lines) { line in
                        PayLineRow(line: line) { path.append($0) }
                    }
                    HStack {
                        Text(L("Брутто")).font(.headline)
                        Spacer()
                        Text(Fmt.money(result.gross)).font(.headline).monospacedDigit()
                    }
                } header: {
                    Text(L("Начислено"))
                }
                extrasSection
                if result.country == .israel {
                    Section {
                        Button { showLeave = true } label: {
                            HStack {
                                Label(L("Отпуск, больничные, хавраа"), systemImage: "beach.umbrella")
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .accessibilityIdentifier("leaveButton")
                    } footer: {
                        Text(L("Сколько набрано и положено по закону; отметить отпуск или больничный."))
                    }
                }
                Section {
                    ForEach(result.taxLines) { line in
                        deduction(line.localizedTitle, line.amount, color: Palette.deduction(line.id), note: line.localizedNote, fact: line.factID)
                    }
                    if result.taxLines.isEmpty {
                        Text(L("Удержаний нет")).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L("Удержано"))
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if result.country == .israel,
                           let free = TaxFree.gross(year: month.year, pensionActive: result.pensionActive, profile: model.data.tax) {
                            Text(L("Без подоходного налога — до ≈ %@ брутто в месяц.", Fmt.wholeMoney(free)))
                            // Порог считает пенсию со всего брутто, расчёт месяца — со своей базы: «ещё без налога»
                            // показываем, только пока налога в расчёте нет, и только для идущего месяца.
                            if month == model.calendar.yearMonth(context.date), result.deductions.incomeTax == 0,
                               result.taxable < free, model.data.job.hourlyRate > 0 {
                                let left = free - result.taxable
                                Text(L("В этом месяце ещё ≈ %@ (≈ %@ ч) без налога.", Fmt.wholeMoney(left),
                                       Fmt.number(left / model.data.job.hourlyRate, fraction: 0)))
                            }
                        }
                        if result.country == .israel && !result.pensionActive,
                           let first = PensionEligibility.firstMonth(rules: model.data.job, profile: model.data.tax,
                                                                     calendar: model.calendar) {
                            Text(L("Пенсия в этом месяце ещё не удерживается: она начинается с %@.", Fmt.month(first)))
                        }
                    }
                }
                if !result.employerLines.isEmpty {
                    Section(L("Работодатель дополнительно")) {
                        ForEach(result.employerLines) { line in
                            row(line.localizedTitle, line.amount)
                        }
                    }
                }
                Section {
                    // Сначала посмотреть внутри Netto, «Экспорт» — уже из просмотра.
                    Button {
                        openReport(.pdf)
                    } label: {
                        Label(L("Отчёт PDF"), systemImage: "doc.richtext")
                    }
                    .accessibilityIdentifier("exportPDF")
                    Button {
                        openReport(.csv)
                    } label: {
                        Label(L("Таблица CSV"), systemImage: "tablecells")
                    }
                    .accessibilityIdentifier("exportCSV")
                    if let reportError {
                        Text(reportError).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text(L("Отчёт за месяц"))
                } footer: {
                    Text(L("PDF: итоги, начисления, удержания и все смены. Это оценка по правилам и ставкам из раздела «Законы и ставки»."))
                }
            }
            }
            .navigationTitle(L("Зарплата"))
            // На списке, а не на секции доплат: диалог на секции iOS показывает ненадёжно.
            .confirmationDialog(L("Удалить доплату?"), isPresented: Binding(get: { deletingExtra != nil },
                                                                           set: { if !$0 { deletingExtra = nil } }),
                                titleVisibility: .visible, presenting: deletingExtra) { extra in
                Button(L("Удалить"), role: .destructive) { model.deleteExtra(extra.id) }
                Button(L("Отмена"), role: .cancel) {}
            } message: { extra in
                Text(verbatim: extra.displayTitle + " · " + Fmt.money(extra.amount))
            }
            .navigationDestination(for: String.self) { id in LawsView(focus: id) }
            .navigationDestination(isPresented: $showLeave) { LeaveView() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showYear = true
                    } label: {
                        Label(L("Год"), systemImage: "chart.bar.xaxis")
                            .labelStyle(.titleAndIcon)
                    }
                    .accessibilityIdentifier("yearStatsButton")
                }
            }
            .sheet(item: $preview) { item in
                ReportPreviewSheet(item: item)
            }
            .sheet(item: $editingExtra) { item in
                ExtraEditSheet(extra: item.extra, isNew: item.isNew)
            }
            .sheet(isPresented: $showDaysOff) {
                PlannedOffSheet()
            }
            .sheet(isPresented: $showYear) {
                YearStatsView(year: month.year)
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

    /// Доплаты выбранного месяца: бонусы, чаевые, разовые. Нажатие — правка, свайп — удаление.
    private var extrasSection: some View {
        let extras = model.data.extras.filter { $0.month == month }
        let showPension = model.data.job.jurisdiction == .israel
        return Section {
            ForEach(extras) { extra in
                Button {
                    editingExtra = EditingExtra(extra: extra, isNew: false)
                } label: {
                    ExtraRow(extra: extra, showPension: showPension)
                }
                .accessibilityIdentifier("extraRow")
                .swipeActions {
                    Button { deletingExtra = extra } label: {
                        Label(L("Удалить"), systemImage: "trash")
                    }
                    .tint(.red)
                }
            }
            Button {
                editingExtra = EditingExtra(extra: MonthExtra(month: month, title: "", amount: 0, kind: .bonus), isNew: true)
            } label: {
                Label(L("Добавить доплату"), systemImage: "plus.circle")
            }
            .accessibilityIdentifier("addExtraButton")
        } header: {
            Text(L("Доплаты"))
        } footer: {
            Text(L("Бонус, чаевые или разовая доплата за этот месяц. Они входят в брутто; в налог и в пенсию — как отметишь."))
        }
    }

    /// Экран открыт, идёт смена этого месяца (месяц её рабочего дня), не перерыв и в настройках «каждую секунду» —
    /// каждую секунду, как «Заработано»; иначе — раз в минуту (так цифры не устаревают, даже если экран долго
    /// открыт). В демо (UI-тесты) — раз в минуту.
    private var tickSeconds: Double {
        let live = onScreen && MonthCardCache.ticks(model: model, month: month)
            && !ProcessInfo.processInfo.arguments.contains("-demoScenario")
        return live ? 1 : 60
    }

    /// Сделать файл отчёта за выбранный месяц и открыть его в просмотре.
    @MainActor
    private func openReport(_ kind: ReportPreviewItem.Kind) {
        // Точный расчёт месяца по полным минутам, а не «живой» с долей идущей минуты: в отчёте — те же цифры,
        // что и в расчёте, и строки складываются в брутто до копейки.
        // Один «сейчас» на итоги и таблицу смен: идущая смена в строках — до той же минуты, что в итогах.
        let now = model.clock.now
        let result = MonthCalculator.calculate(month: month, data: model.data, now: now, calendar: model.calendar)
        do {
            switch kind {
            case .pdf:
                let url = try MonthReportPDF.make(month: month, data: model.data, result: result, now: now)
                preview = ReportPreviewItem(kind: .pdf, url: url, title: L("Отчёт Netto · %@", Fmt.month(month)))
            case .csv:
                let url = try MonthReportCSV.write(month: month, result: result, trips: model.data.trips,
                                                   settings: model.data.tripSettings, shifts: model.data.shifts)
                preview = ReportPreviewItem(kind: .csv, url: url, title: L("Таблица Netto · %@", Fmt.month(month)))
            }
            reportError = nil
        } catch {
            reportError = L("Не получилось сделать отчёт: %@", error.localizedDescription)
        }
    }

    private func hero(_ result: MonthResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("На руки, оценка")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(Fmt.money(result.net))
                .font(.system(size: 36, weight: .bold).monospacedDigit())
                .accessibilityIdentifier("monthNet")
            Text(L("брутто %@ · удержано %@", Fmt.money(result.gross), Fmt.money(result.gross - result.net)))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let perHour = result.netPerHour {
                // С поездками — и время в дороге: деньги за них уже в «на руки».
                Text(result.tripMinutes > 0
                     ? L("≈ %@ на руки за час, с дорогой %@", Fmt.money(perHour), Fmt.hm(seconds: result.tripMinutes * 60))
                     : L("≈ %@ на руки за час", Fmt.money(perHour)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthNetPerHour")
            }
            if let average = ShiftAverage.of(model.data.shifts, in: month, calendar: model.calendar).averageSeconds {
                Text(L("Смен отработано %@ · средняя %@", ShiftAverage.of(model.data.shifts, in: month, calendar: model.calendar).count, Fmt.hm(seconds: average)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthAverageShift")
            }
            if let forecast = MonthForecast.total(soFar: result.net, month: month, now: model.clock.now, shifts: model.data.shifts, daysOff: model.data.plannedOff, calendar: model.calendar) {
                Text(L("Прогноз на месяц: на руки ≈ %@ (если и дальше в том же темпе)", Fmt.money(forecast)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthForecast")
                Button {
                    showDaysOff = true
                } label: {
                    Text(model.data.plannedOff.isEmpty ? L("Вписать свои выходные") : L("Мои выходные: %@", model.data.plannedOff.count))
                        .font(.footnote)
                }
                .accessibilityIdentifier("plannedOffButton")
            }
            // Из чего брутто — теми же цветами, что строки «Начислено» ниже и полоска месяца на «Сегодня».
            GrossStripe(lines: result.lines)
        }
        .padding(.vertical, 4)
    }

    private func deduction(_ title: String, _ amount: Decimal, color: Color, note: String?, fact: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                if let fact {
                    Button { path.append(fact) } label: { Text(L("Правило →")).font(.caption.weight(.semibold)) }
                        .buttonStyle(.borderless)
                }
            }
            Spacer()
            Text(Fmt.money(amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    private func row(_ title: String, _ amount: Decimal) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(Fmt.money(amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }
}

/// Доплата в листе правки и то, новая ли она, — как было, когда лист открыли.
struct EditingExtra: Identifiable {
    let extra: MonthExtra
    let isNew: Bool
    var id: UUID { extra.id }
}

/// Строка начисления: раскрывается до формулы и ссылки на правило.
struct PayLineRow: View {
    let line: PayLine
    var openFact: (String) -> Void = { _ in }
    @State private var open = false

    init(line: PayLine, openFact: @escaping (String) -> Void = { _ in }) {
        self.line = line
        self.openFact = openFact
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 4) {
                Text(line.localizedFormula).font(.footnote.monospacedDigit())
                if line.category != .extra {
                    Text(L("Смен: %@", line.shiftIDs.count)).font(.caption).foregroundStyle(.secondary)
                }
                if let fact = line.factID {
                    Button { openFact(fact) } label: { Text(L("Правило →")).font(.caption.weight(.semibold)) }
                        .buttonStyle(.borderless)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Palette.color(line.category)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.localizedTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if let minutes = line.minutes {
                        Text(Fmt.hours(minutes)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(Fmt.money(line.amount)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
            }
        }
    }
}
