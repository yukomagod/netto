import SwiftUI
import NettoCore

/// Отпуск, больничные, хавраа и праздничные: что набрано, взято и положено — по закону Израиля.
struct LeaveView: View {
    @Environment(AppModel.self) private var model
    @State private var fact: String?
    @State private var marking = false
    /// «Убрать остатки» — второе нажатие подтверждает.
    @State private var confirm = ConfirmState()

    var body: some View {
        let summary = LeaveCalculator.summary(data: model.data, now: model.clock.now, calendar: model.calendar)
        List {
            jobSection
            if let summary {
                openingSection(summary)
                vacationSection(summary)
                sickSection(summary)
                havraaSection(summary)
                holidaysSection(summary)
                Section {
                    row(L("Дневная ставка"), "≈ " + Fmt.money(summary.dailyValue))
                } footer: {
                    Text(L("Для отпуска, больничных и праздничных: обычные часы за 3 месяца до этого ÷ отработанные дни. Работодатели считают по-разному — сверь с тлушем."))
                }
            }
            Section {
                Button { marking = true } label: {
                    Label(L("Отметить отпуск или больничный"), systemImage: "calendar.badge.plus")
                }
                .accessibilityIdentifier("markAbsenceButton")
            }
        }
        .navigationTitle(L("Отпуск и больничные"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $fact) { id in LawsView(focus: id) }
        .sheet(isPresented: $marking) { AbsenceSheet() }
    }

    // MARK: - Работа

    private var startBinding: Binding<Date> {
        Binding(get: { model.data.job.employmentStart ?? model.calendar.workDay(of: model.clock.now) },
                set: { date in
                    var job = model.data.job
                    job.employmentStart = model.calendar.workDay(of: date)
                    model.update(job: job)
                })
    }

    private var orderBinding: Binding<Bool> {
        Binding(get: { model.data.job.vacationOrder1990 ?? false },
                set: { on in
                    var job = model.data.job
                    job.vacationOrder1990 = on ? true : nil
                    model.update(job: job)
                })
    }

    private var jobSection: some View {
        Section {
            if model.data.job.employmentStart == nil {
                Button(L("Указать дату начала работы")) {
                    var job = model.data.job
                    job.employmentStart = model.calendar.workDay(of: model.clock.now)
                    model.update(job: job)
                }
                .accessibilityIdentifier("setEmploymentStart")
            } else {
                DatePicker(L("Начало работы"), selection: startBinding, in: ...model.clock.now, displayedComponents: .date)
            }
            Toggle(L("Приказ 1990 года о пятидневке"), isOn: orderBinding)
        } footer: {
            Text(L("От даты начала работы считаются стаж, отпуск, больничные, хавраа и праздничные, а ещё — с какого месяца удерживается пенсия. Приказ 1990 года действует в части отраслей (промышленность, охрана, уборка и др.) от 4 работников: с 6-го года дней отпуска больше."))
        }
    }

    // MARK: - Остатки из тлуша

    private var openingDate: Binding<Date> {
        // Остатки в тлуше — на месяц: дата всегда 1-е число выбранного месяца.
        Binding(get: { model.data.job.leaveOpening?.date ?? model.calendar.workDay(of: model.clock.now) },
                set: { date in
                    let month = model.calendar.yearMonth(date)
                    updateOpening { $0.date = model.calendar.date(month.year, month.month, 1) }
                })
    }

    private var openingVacation: Binding<Decimal> {
        Binding(get: { model.data.job.leaveOpening?.vacationDays ?? 0 },
                set: { value in updateOpening { $0.vacationDays = value } })
    }

    private var openingSick: Binding<Decimal> {
        Binding(get: { model.data.job.leaveOpening?.sickDays ?? 0 },
                set: { value in updateOpening { $0.sickDays = value } })
    }

    private func updateOpening(_ change: (inout LeaveOpening) -> Void) {
        guard var opening = model.data.job.leaveOpening else { return }
        change(&opening)
        setOpening(opening)
    }

    private func setOpening(_ opening: LeaveOpening?) {
        var job = model.data.job
        job.leaveOpening = opening
        model.update(job: job)
    }

    /// Остатки отпуска и больничных из тлуша: от них Netto досчитывает сам, а без них предупреждает, если смен за
    /// прошлое в Netto нет.
    private func openingSection(_ s: LeaveSummary) -> some View {
        Section {
            if model.data.job.leaveOpening != nil {
                DatePicker(L("На дату"), selection: openingDate, in: ...model.clock.now, displayedComponents: .date)
                HStack {
                    Text(L("Отпуск, дн."))
                    Spacer()
                    NumberField("0", value: openingVacation).frame(maxWidth: 110)
                }
                HStack {
                    Text(L("Больничные, дн."))
                    Spacer()
                    NumberField("0", value: openingSick).frame(maxWidth: 110)
                }
                Button(confirm.isArmed("removeOpening") ? L("Точно убрать остатки?") : L("Убрать остатки")) {
                    guard confirm.confirm("removeOpening") else { return }
                    setOpening(nil)
                }
                .foregroundStyle(confirm.isArmed("removeOpening") ? Palette.ot1 : Color.red)
            } else {
                if s.historyMissing {
                    Text(s.dataFrom.map { L("Смены в Netto — только с %@. Что набралось раньше, Netto не знает: остатки ниже меньше настоящих.", Fmt.fullDay($0)) }
                         ?? L("В Netto ещё нет смен. Что набралось раньше, Netto не знает: остатки ниже меньше настоящих."))
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("leaveHistoryMissing")
                }
                Button(L("Вписать остатки из тлуша")) {
                    // Остатки на начало месяца, как в тлуше: оставишь как есть — «Осталось» не изменится.
                    setOpening(LeaveCalculator.openingSuggestion(data: model.data, now: model.clock.now,
                                                                 calendar: model.calendar))
                }
                .accessibilityIdentifier("addLeaveOpening")
            }
        } header: {
            Text(L("Остатки из тлуша"))
        } footer: {
            Text(L("В тлуше это строки יתרת חופשה и יתרת מחלה на конец месяца: впиши их с датой 1-го числа следующего месяца. Дальше Netto считает сам."))
        }
    }

    // MARK: - Разделы

    private func vacationSection(_ s: LeaveSummary) -> some View {
        Section {
            row(L("Стаж"), L("%@-й год", String(s.vacation.seniority)))
            row(L("Положено за год"), days(Decimal(s.vacation.yearDays)))
            if let from = s.vacation.countedFrom {
                row(L("Набрано с %@", Fmt.shortDay(from)), days(s.vacation.accruedThisYear))
                row(L("Взято с %@", Fmt.shortDay(from)), days(Decimal(s.vacation.takenThisYear)))
            } else {
                row(L("Набрано в этом году"), days(s.vacation.accruedThisYear))
                row(L("Взято в этом году"), days(Decimal(s.vacation.takenThisYear)))
            }
            row(L("Осталось"), days(s.vacation.balance) + " ≈ " + Fmt.money(s.vacation.balanceValue), bold: true)
                .accessibilityIdentifier("vacationBalance")
            ruleButton("vacation")
        } header: {
            Text(L("Отпуск"))
        } footer: {
            Text(L("Полный отпуск — за 200 отработанных дней в году (240, если начал работать в этом году), меньше — пропорционально. Остаток — от остатка из тлуша или за этот и 2 прошлых года; сверь с тлушем (יתרת חופשה)."))
        }
    }

    private func sickSection(_ s: LeaveSummary) -> some View {
        Section {
            row(L("Накоплено"), days(s.sick.accrued))
            row(L("Взято"), days(Decimal(s.sick.taken)))
            row(L("Осталось"), days(s.sick.balance), bold: true)
            ruleButton("sick")
        } header: {
            Text(L("Больничные"))
        } footer: {
            Text(L("1,5 дня за полный месяц работы, до 90. Оплата: 1-й день болезни — без оплаты, 2-й и 3-й — половина, дальше — полностью; нужна справка от врача."))
        }
    }

    private func havraaSection(_ s: LeaveSummary) -> some View {
        Section {
            if s.havraa.eligible {
                row(L("Дней за %@-й год работы", String(s.havraa.yearOfWork)), String(s.havraa.days))
                row(L("Доля ставки"), Fmt.number(s.havraa.fraction * 100, fraction: 0) + "%")
                row(L("Ставка дня"), Fmt.money(s.havraa.rate))
                row(L("Положено"), Fmt.money(s.havraa.amount), bold: true)
                    .accessibilityIdentifier("havraaAmount")
            } else {
                Text(L("Положена после года работы — с %@. За первый год — %@ дн.", Fmt.fullDay(s.havraa.eligibleFrom),
                       String(s.havraa.days)))
                    .font(.subheadline)
            }
            ruleButton("havraa")
        } header: {
            Text(L("Хавраа (оздоровительные)"))
        } footer: {
            Text(L("Платят раз в год, обычно с июня по сентябрь, отдельной строкой в тлуше. Почасовым — по доле ставки: средние часы в месяц за последний год (сколько его есть в Netto) ÷ 182."))
        }
    }

    private func holidaysSection(_ s: LeaveSummary) -> some View {
        Section {
            row(L("Положены с"), Fmt.fullDay(s.holidayPayFrom))
            ForEach(s.holidays, id: \.date) { holiday in
                HStack {
                    Text(verbatim: L10n.directionMark + "\(Fmt.weekday(holiday.date)) \(Fmt.shortDay(holiday.date))")
                    Spacer()
                    Text(reason(holiday)).foregroundStyle(holiday.paid ? Palette.positive : .secondary)
                }
                .font(.subheadline)
            }
            ruleButton("holidays")
        } header: {
            Text(L("Праздничные"))
        } footer: {
            Text(L("Почасовому после 3 месяцев работы платят обычный дневной заработок за праздник, если он не в субботу (и не в пятницу при работе вс–чт) и ты не пропустил день до или после без согласия. Работал в праздник не по своей воле — и 150%, и праздничные."))
        }
    }

    // MARK: - Помощники

    private func reason(_ holiday: LeaveSummary.Holiday) -> String {
        switch holiday.reason {
        case nil: return L("оплачивается")
        case .shabbat: return L("суббота")
        case .friday: return L("пятница")
        case .tooEarly: return L("до 3 месяцев работы")
        }
    }

    private func days(_ value: Decimal) -> String {
        L("%@ дн.", Fmt.number(value, fraction: value == value.rounded0 ? 0 : 1))
    }

    private func row(_ title: String, _ value: String, bold: Bool = false) -> some View {
        HStack {
            Text(title).font(bold ? .subheadline.weight(.semibold) : .subheadline)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    private func ruleButton(_ id: String) -> some View {
        Button { fact = id } label: {
            Text(L("Правило →")).font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderless)
    }
}

private extension Decimal {
    /// Целая часть (к нулю): 12,0 → 12, 4,5 → 4.
    var rounded0: Decimal {
        var input = self
        var result = Decimal()
        NSDecimalRound(&result, &input, 0, .down)
        return result
    }
}
