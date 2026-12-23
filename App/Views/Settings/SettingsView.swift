import SwiftUI
import NettoCore

/// Настройки простыми словами. Всё можно менять самому; закон своей страны — отдельными кнопками.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(SigningMonitor.self) private var signing
    @Environment(\.openURL) private var openURL
    @State private var job = JobRules(hourlyRate: 0)
    @State private var tax = TaxProfile()
    @State private var settings = AppSettings()
    @State private var loaded = false
    @State private var confirmLaw = false
    @State private var importKind: DocumentKind?
    @State private var hasKey = false
    @State private var newKey = ""
    @State private var pendingCountry: Country?
    /// Удалить ключ, убрать уровень — второе нажатие подтверждает.
    @State private var confirm = ConfirmState()

    init() {}

    private var country: Country { job.jurisdiction }

    var body: some View {
        NavigationStack {
            Form {
                JobsSection()
                lawsSection
                appearanceSection
                AppLockSection(settings: $settings)
                countrySection
                quickSection
                keySection
                workSection
                overtimeSection
                restSection
                goalSection
                counterSection
                reminderSection
                taxSection
                BackupSection()
                AutoBackupSection()
                signingSection
                aboutSection
            }
            .navigationTitle(L("Настройки"))
            // Другая работа — другие ставка и налоги: форма читает их заново.
            .onChange(of: model.activeJobID) { _, _ in
                job = model.data.job
                tax = model.data.tax
                settings = model.data.settings
            }
            .sheet(item: $importKind) { kind in
                DocumentImportSheet(kind: kind, job: $job, tax: $tax, settings: $settings)
            }
            .confirmationDialog(L("Вернуть правила по закону?"), isPresented: $confirmLaw, titleVisibility: .visible) {
                Button(L("Вернуть по закону")) {
                    job = job.resettingRulesToLaw()
                    if country == .israel { tax.pensionEmployeePercent = 6 }
                }
                Button(L("Отмена"), role: .cancel) {}
            } message: {
                Text(L("Переработки, выходные, ночные, недельная норма и проезд — как по закону: %@.", country.title))
            }
            .confirmationDialog(L("Перейти на законы другой страны?"), isPresented: countryDialog, titleVisibility: .visible) {
                if let target = pendingCountry {
                    Button(L("Перейти: %@ %@", target.flag, target.title)) { switchCountry(to: target) }
                }
                Button(L("Отмена"), role: .cancel) { pendingCountry = nil }
            } message: {
                Text(L("Переработки, выходные, налоги и валюта станут как в выбранной стране. Смены, ставка, должность и цель останутся."))
            }
            .onAppear {
                hasKey = KeychainStore.load() != nil
                guard !loaded else { return }
                job = model.data.job
                tax = model.data.tax
                settings = model.data.settings
                loaded = true
            }
            .onChange(of: job) { _, value in
                guard loaded else { return }
                model.update(job: value)
                LiveActivityController.shared.syncSoon(model: model)
            }
            .onChange(of: tax) { _, value in if loaded { model.update(tax: value) } }
            // Изменения извне (импорт из «Поделиться», кнопки на экране блокировки) — в поля экрана.
            .onChange(of: model.data.job) { _, value in if loaded && value != job { job = value } }
            .onChange(of: model.data.tax) { _, value in if loaded && value != tax { tax = value } }
            .onChange(of: model.data.settings) { _, value in if loaded && value != settings { settings = value } }
            .onChange(of: settings) { _, value in
                guard loaded else { return }
                model.update(settings: value)
                LiveActivityController.shared.syncSoon(model: model)
            }
        }
    }

    // MARK: - Разделы

    private var lawsSection: some View {
        Section {
            NavigationLink {
                LawsView(focus: nil)
            } label: {
                Label(L("Законы и ставки"), systemImage: "building.columns")
            }
            .accessibilityIdentifier("lawsRow")
            NavigationLink {
                TripSettingsView()
            } label: {
                Label(L("Поездки: места и цены"), systemImage: "car")
            }
            .accessibilityIdentifier("tripSettingsRow")
        }
    }

    private var appearanceSection: some View {
        Section(L("Оформление")) {
            Picker(L("Тема"), selection: $settings.appearance) {
                ForEach(Appearance.allCases, id: \.self) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            Picker(L("Язык"), selection: $settings.language) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.nativeName).tag(language)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Цвет и значок"))
                HStack(spacing: 8) {
                    ForEach(AccentChoice.allCases, id: \.self) { choice in
                        Button {
                            settings.accent = choice
                            AppIconSwitcher.apply(choice, country: job.jurisdiction)
                        } label: {
                            Circle()
                                .fill(choice.color)
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(Color.primary, lineWidth: settings.accent == choice ? 3 : 0))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(choice.title)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var countrySection: some View {
        Section {
            Picker(L("Страна"), selection: countryChoice) {
                ForEach(Country.allCases, id: \.self) { item in
                    Text(verbatim: L10n.directionMark + "\(item.flag) \(item.title) · \(item.symbol)").tag(item)
                }
            }
            .accessibilityIdentifier("countryPicker")
            if country == .usa {
                Picker(L("Штат"), selection: stateChoice) {
                    Text(L("Другой — только федеральные")).tag(USState?.none)
                    ForEach(USState.allCases, id: \.self) { state in
                        Text(state.title).tag(Optional(state))
                    }
                }
            }
        } header: {
            Text(L("Страна и законы"))
        } footer: {
            Text(country.lawSummary)
        }
    }

    private var quickSection: some View {
        Section {
            // Чтение тлуша и договора настроено на израильские документы — в других странах его нет.
            if DocumentKind.isSupported(in: country) {
                Button {
                    importKind = .payslip
                } label: {
                    Label(L("Заполнить из тлуша"), systemImage: "doc.text.viewfinder")
                }
                .accessibilityIdentifier("importPayslipButton")
                Button {
                    importKind = .contract
                } label: {
                    Label(L("Заполнить из договора"), systemImage: "signature")
                }
                .accessibilityIdentifier("importContractButton")
            }
            Button {
                confirmLaw = true
            } label: {
                Label(L("Всё как по закону"), systemImage: "building.columns")
            }
            .accessibilityIdentifier("resetToLawButton")
        } header: {
            Text(L("Быстрая настройка"))
        } footer: {
            if DocumentKind.isSupported(in: country) {
                Text(L("Всё можно менять самому. Тлуш или договор прочитает Claude, а перенести ты выберешь сам. «Как по закону» вернёт правила расчёта своей страны; ставка, должность, цель и налоговые пункты останутся твоими."))
            } else {
                Text(L("Всё можно менять самому. «Как по закону» вернёт правила расчёта своей страны; ставка, должность и цель останутся твоими. Заполнение из расчётного листа или договора пока есть только для Израиля."))
            }
        }
    }

    private var keySection: some View {
        Section {
            if hasKey {
                LabeledContent(L("Ключ"), value: KeychainStore.load().flatMap(ClaudeClient.bridge(from:)) != nil
                               ? L("мост на ПК") : L("сохранён"))
                Button(confirm.isArmed("deleteKey") ? L("Точно удалить ключ?") : L("Удалить ключ")) {
                    guard confirm.confirm("deleteKey") else { return }
                    KeychainStore.delete()
                    hasKey = false
                }
                .foregroundStyle(confirm.isArmed("deleteKey") ? Palette.ot1 : Color.red)
                .accessibilityIdentifier("deleteKeyButton")
            } else {
                SecureField(L("Вставь ключ (sk-ant-…) или адрес моста"), text: $newKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(L("Сохранить ключ")) {
                    hasKey = KeychainStore.save(newKey.trimmingCharacters(in: .whitespacesAndNewlines))
                    newKey = ""
                }
                .disabled(newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text(L("Ключ Claude"))
        } footer: {
            if DocumentKind.isSupported(in: country) {
                Text(L("Нужен, чтобы читать тлуш и договор. Создай ключ на console.anthropic.com → API Keys. Хранится только в связке ключей этого iPhone; документ уходит в Claude, только когда ты сам его выберешь."))
            } else {
                Text(L("Нужен, чтобы читать смены из PDF и скриншотов. Создай ключ на console.anthropic.com → API Keys. Хранится только в связке ключей этого iPhone; файл уходит в Claude, только когда ты сам его выберешь."))
            }
        }
    }

    private var workSection: some View {
        Section(L("Работа")) {
            TextField(L("Название"), text: $job.name)
            TextField(L("Должность"), text: positionText)
                .accessibilityIdentifier("positionField")
            LabeledContent(L("Ставка в час, %@", country.symbol)) {
                NumberField("45", value: $job.hourlyRate)
            }
            Picker(L("Проезд"), selection: travelKind) {
                Text(L("за день")).tag(0)
                Text(L("за месяц")).tag(1)
                Text(L("нет")).tag(2)
                Text(L("по поездкам")).tag(3)
            }
            if travelKind.wrappedValue == 0 || travelKind.wrappedValue == 1 {
                LabeledContent(L("Сумма проезда, %@", country.symbol)) {
                    NumberField("22,60", value: travelAmount)
                }
            }
            if country == .israel {
                Stepper(L("Минимум за смену (השלמה): %@", job.hashlamaMinMinutes == 0 ? L("нет") : Fmt.hm(minutes: job.hashlamaMinMinutes)),
                        value: $job.hashlamaMinMinutes, in: 0...720, step: 30)
            }
        }
    }

    private var overtimeSection: some View {
        Section {
            // Привязки не читают массив по устаревшему номеру: уровни исчезают при «Убрать», законе, смене страны.
            ForEach(job.overtimeTiers.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 8) {
                    Stepper(L("Уровень %@: после %@ ч", index + 1, Fmt.hm(minutes: tierMinutes(index).wrappedValue)),
                            value: tierMinutes(index), in: 60...1440, step: 6)
                    Picker(L("Процент"), selection: tierPercent(index)) {
                        ForEach([125, 150, 175, 200], id: \.self) { value in
                            Text("\(value)%").tag(Decimal(value))
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            if job.overtimeTiers.count < 2 {
                Button(L("Добавить уровень")) {
                    let after = (job.overtimeTiers.last?.afterMinutes ?? 360) + 120
                    job.overtimeTiers.append(OvertimeTier(afterMinutes: after, percent: 150))
                }
            }
            if !job.overtimeTiers.isEmpty {
                Button(confirm.isArmed("removeTier") ? L("Точно убрать уровень?") : L("Убрать последний уровень")) {
                    guard confirm.confirm("removeTier"), !job.overtimeTiers.isEmpty else { return }
                    job.overtimeTiers.removeLast()
                }
                .foregroundStyle(confirm.isArmed("removeTier") ? Palette.ot1 : Color.red)
            }
            if country == .israel {
                Toggle(L("Ночью норма 7 ч"), isOn: $job.nightRule)
            }
            Toggle(L("Переработка сверх %@ ч в неделю", (job.weeklyNormMinutes ?? WeeklyOvertime.weeklyNormMinutes) / 60),
                   isOn: $job.weeklyOvertime)
            Button(confirm.isArmed("lawTiers") ? L("Точно вернуть как по закону?") : L("Вернуть как по закону")) {
                guard confirm.confirm("lawTiers") else { return }
                job.overtimeTiers = Country.lawRules(country, state: job.usState, hourlyRate: job.hourlyRate).overtimeTiers
            }
            .tint(confirm.isArmed("lawTiers") ? Palette.ot1 : nil)
        } header: {
            Text(L("Переработка"))
        } footer: {
            Text(country.overtimeFooter(state: job.usState))
        }
    }

    @ViewBuilder
    private var restSection: some View {
        switch job.restWindow {
        case .fixed:
            Section {
                Stepper(L("С пятницы %@", Fmt.hm(minutes: shabbatFrom.wrappedValue)), value: shabbatFrom, in: 600...1320, step: 15)
                Stepper(L("До субботы %@", Fmt.hm(minutes: shabbatTo.wrappedValue)), value: shabbatTo, in: 900...1439, step: 15)
                Toggle(L("Праздники как шабат"), isOn: $job.holidaysAsRest)
            } header: {
                Text(L("Шабат и праздники"))
            } footer: {
                Text(L("Часы в это время — %@%, переработка в них — %@% и %@%.", Fmt.number(job.percents.rest), Fmt.number(job.percents.restOt1), Fmt.number(job.percents.restOt2)))
            }
        case .weekend:
            Section {
                Stepper(L("Суббота и воскресенье: %@%", Fmt.number(job.percents.rest)), value: $job.percents.rest, in: 100...300, step: 25)
                Stepper(L("Ночные 22–06: +%@%", Fmt.number(nightPremium.wrappedValue)), value: nightPremium, in: 0...100, step: 5)
            } header: {
                Text(L("Выходные и ночь"))
            } footer: {
                Text(L("По закону Украины выходные оплачиваются вдвойне, ночные — не меньше +20%. В военное положение праздники — рабочие дни."))
            }
        case .none:
            Section {
                Stepper(L("Ночные 22–06: +%@%", Fmt.number(nightPremium.wrappedValue)), value: nightPremium, in: 0...100, step: 5)
            } header: {
                Text(L("Выходные и ночь"))
            } footer: {
                Text(L("Надбавок за выходные и ночь по закону нет. Поставь ночную, если она есть в договоре."))
            }
        }
    }

    private var goalSection: some View {
        Section {
            Picker(L("Цель"), selection: goalKind) {
                Text(L("часы")).tag(0)
                Text(country.symbol).tag(1)
            }
            .pickerStyle(.segmented)
            if goalKind.wrappedValue == 0 {
                Stepper(L("%@ ч", Fmt.hm(minutes: goalMinutes.wrappedValue)),
                        onIncrement: {
                            goalMinutes.wrappedValue = StepGrid.up(goalMinutes.wrappedValue, step: 15, range: 15...1440)
                        },
                        onDecrement: {
                            goalMinutes.wrappedValue = StepGrid.down(goalMinutes.wrappedValue, step: 15, range: 15...1440)
                        })
                if country == .israel && goalMinutes.wrappedValue != GoalEditing.lawMinutes {
                    Button(L("Как по закону — 8:36")) { goalMinutes.wrappedValue = GoalEditing.lawMinutes }
                }
            } else {
                LabeledContent(L("Сумма, %@", country.symbol)) {
                    NumberField("400", value: goalMoney)
                }
            }
        } header: {
            Text(L("Цель на день"))
        } footer: {
            Text(L("Цель твоя и сохраняется: для часов и для суммы — каждая своя."))
        }
    }

    /// Шаг округления смены в минутах: 0 — до секунды, не больше суток.
    private var roundingMinutes: Binding<Int> {
        Binding(get: { settings.shiftRoundingMinutes },
                set: { settings.shiftRoundingMinutes = min(max($0, 0), 1440) })
    }

    private var counterSection: some View {
        Section {
            Picker(L("Показывать"), selection: $settings.earningsDisplay) {
                Text(L("каждую секунду")).tag(EarningsDisplay.perSecond)
                Text(L("по минутам")).tag(EarningsDisplay.perMinute)
            }
            .accessibilityIdentifier("earningsDisplayPicker")
            HStack {
                Text(L("Округлять смену до, мин"))
                Spacer()
                TextField("0", value: roundingMinutes, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
            }
        } header: {
            Text(L("Счётчик «Заработано»"))
        } footer: {
            Text(L("Каждую секунду — видно, как растёт сумма. В зарплату идут только полные минуты, поэтому внутри минуты счётчик может обгонять расчёт на несколько %@. Месяц и отчёты — всегда по минутам.", country.minorUnit))
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle(L("Напомнить, если смена длиннее"), isOn: reminderOn)
            if let hours = settings.longShiftReminderHours {
                Stepper(L("%@ ч", hours), value: Binding(get: { hours }, set: { settings.longShiftReminderHours = $0 }), in: 1...36)
            }
        } header: {
            Text(L("Напоминание"))
        } footer: {
            Text(L("Лимита на длину смены нет. Напоминание — только если включишь."))
        }
    }

    @ViewBuilder
    private var taxSection: some View {
        switch country {
        case .israel:
            Section(L("Налоги")) {
                LabeledContent(L("Налоговые пункты (נקודות זיכוי)")) {
                    NumberField("2,25", value: $tax.creditPoints)
                }
                // Порог считается по этим пунктам и пенсии — меняется сразу, как поменяешь пункты. Месяц и
                // «пенсия уже удерживается» — как в расчёте идущего месяца: в «Зарплате» тот же порог.
                let thisMonth = model.calendar.yearMonth(model.clock.now)
                if let free = TaxFree.gross(year: thisMonth.year,
                                            pensionActive: PensionEligibility.isActive(in: thisMonth, rules: job, profile: tax,
                                                                                       calendar: model.calendar),
                                            profile: tax) {
                    LabeledContent(L("Без подоходного до"), value: L("≈ %@ брутто в месяц", Fmt.wholeMoney(free)))
                }
                Stepper(L("Пенсия работника: %@%", Fmt.number(tax.pensionEmployeePercent)), value: $tax.pensionEmployeePercent, in: 0...10, step: 0.5)
                Stepper(L("Керен иштальмут: %@%", Fmt.number(tax.kerenEmployeePercent)), value: $tax.kerenEmployeePercent, in: 0...5, step: 0.5)
                Toggle(L("Дата начала работы"), isOn: hasStart)
                if job.employmentStart != nil {
                    DatePicker(L("Начал работать"), selection: startDate, displayedComponents: .date)
                }
                Toggle(L("Раньше был пенсионный фонд"), isOn: $job.hadPensionFundBefore)
                Toggle(L("Дата рождения"), isOn: hasBirthDate)
                    .accessibilityIdentifier("birthDateToggle")
                if tax.birthDate != nil {
                    DatePicker(L("Родился"), selection: birthDate, in: ...model.clock.now, displayedComponents: .date)
                    Picker(L("Пол"), selection: sex) {
                        Text(L("Мужчина")).tag(Sex.male)
                        Text(L("Женщина")).tag(Sex.female)
                    }
                }
                pensionStatus(thisMonth)
            }
        case .ukraine:
            Section {
                Toggle(L("Податкова соціальна пільга"), isOn: uaBenefit)
            } header: {
                Text(L("Налоги"))
            } footer: {
                Text(L("ПДФО 18% и военный сбор 5% с брутто. Льгота уменьшает ПДФО при небольшой зарплате — только если ты подал заявление работодателю. ЄСВ 22% платит работодатель сверху."))
            }
        case .uk:
            Section {
                LabeledContent("Tax code") {
                    TextField("1257L", text: ukTaxCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }
                if !UK2026.isValidCode(ukTaxCode.wrappedValue, livesInScotland: tax.ukScotland ?? false) {
                    Text(L("Код не распознан — Netto считает по 1257L."))
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Toggle(L("Живу в Шотландии"), isOn: ukScotland)
                Picker(L("Студенческий заём"), selection: ukStudentLoan) {
                    Text(L("нет")).tag(UKStudentLoan?.none)
                    ForEach(UKStudentLoan.allCases, id: \.self) { plan in
                        Text(plan.title).tag(Optional(plan))
                    }
                }
                Stepper(L("Пенсия (auto-enrolment): %@%", Fmt.number(ukPension.wrappedValue)), value: ukPension, in: 0...20, step: 1)
            } header: {
                Text(L("Налоги"))
            } footer: {
                Text(L("PAYE по налоговому коду, National Insurance, пенсия на qualifying earnings. Код — в твоём payslip или письме HMRC."))
            }
        case .usa:
            Section {
                Picker(L("Статус в W-4"), selection: usFiling) {
                    ForEach(USFilingStatus.allCases, id: \.self) { status in
                        Text(status.title).tag(status)
                    }
                }
                Stepper(L("401(k) до налогов: %@%", Fmt.number(usRetirement.wrappedValue)), value: usRetirement, in: 0...50, step: 1)
                if job.usState == .newYork {
                    Toggle(L("Живу в Нью-Йорке (NYC)"), isOn: usNYC)
                }
            } header: {
                Text(L("Налоги"))
            } footer: {
                Text(L("Федеральный налог по таблицам IRS, Social Security и Medicare, налог и взносы штата."))
            }
        }
    }

    private var signingSection: some View {
        Section(L("Подпись приложения")) {
            if let expires = signing.expiresAt {
                LabeledContent(L("Подпись до"), value: Fmt.shortDay(expires))
                Button(L("Открыть AltStore")) {
                    if let url = URL(string: "altstore://") { openURL(url) }
                }
                Button(signing.isAcknowledged ? L("Отмечено: обновил в AltStore")
                       : confirm.isArmed("signing") ? L("Точно обновил в AltStore?") : L("Обновил в AltStore")) {
                    guard confirm.confirm("signing") else { return }
                    signing.markUpdated(using: NotificationScheduler.shared)
                }
                .disabled(signing.isAcknowledged)
            } else {
                Text(L("Сборка без подписи AltStore (симулятор)")).foregroundStyle(.secondary)
            }
        }
    }

    private var aboutSection: some View {
        Section {
            Text("Netto by yukoma")
                .font(.footnote.weight(.semibold))
                .accessibilityIdentifier("signature")
            Text(L("Netto %@ · всё бесплатно, без рекламы и подписок", NettoCore.version))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Страна

    private var countryChoice: Binding<Country> {
        Binding(get: { country }, set: { if $0 != country { pendingCountry = $0 } })
    }

    private var countryDialog: Binding<Bool> {
        Binding(get: { pendingCountry != nil }, set: { if !$0 { pendingCountry = nil } })
    }

    private var stateChoice: Binding<USState?> {
        Binding(get: { job.usState }, set: { job = job.adopting(.usa, state: $0) })
    }

    private func switchCountry(to target: Country) {
        job = job.adopting(target, state: target == .usa ? job.usState : nil)
        settings.currencyCode = target.currencyCode
        pendingCountry = nil
        AppIconSwitcher.apply(settings.accent, country: target)
    }

    // MARK: - Привязки к значениям внутри перечислений и необязательных полей

    private var travelKind: Binding<Int> {
        Binding(
            get: {
                switch job.travel {
                case .perWorkDay: return 0
                case .perMonth: return 1
                case .none: return 2
                case .trips: return 3
                }
            },
            set: { kind in
                // 22,60 ₪ — предел Израиля за день; в других странах проезда по закону нет, сумму вводят сами.
                let lawAmount = country == .israel ? Decimal(string: "22.60")! : 0
                let amount = travelAmount.wrappedValue == 0 ? lawAmount : travelAmount.wrappedValue
                switch kind {
                case 0: job.travel = .perWorkDay(amount)
                case 1: job.travel = .perMonth(amount)
                case 3: job.travel = .trips
                default: job.travel = .none
                }
            })
    }

    private var travelAmount: Binding<Decimal> {
        Binding(
            get: {
                switch job.travel {
                case let .perWorkDay(value), let .perMonth(value): return value
                case .none, .trips: return 0
                }
            },
            set: { value in
                switch job.travel {
                case .perWorkDay: job.travel = .perWorkDay(value)
                case .perMonth: job.travel = .perMonth(value)
                case .none, .trips: break
                }
            })
    }

    private var shabbatFrom: Binding<Int> {
        Binding(
            get: { if case let .fixed(from, _) = job.restWindow { return from }; return 960 },
            set: { value in
                if case let .fixed(_, to) = job.restWindow { job.restWindow = .fixed(fridayFromMinute: value, saturdayToMinute: to) }
            })
    }

    private var shabbatTo: Binding<Int> {
        Binding(
            get: { if case let .fixed(_, to) = job.restWindow { return to }; return 1140 },
            set: { value in
                if case let .fixed(from, _) = job.restWindow { job.restWindow = .fixed(fridayFromMinute: from, saturdayToMinute: value) }
            })
    }

    private var nightPremium: Binding<Decimal> {
        Binding(get: { job.nightPremiumPercent ?? 0 }, set: { job.nightPremiumPercent = $0 == 0 ? nil : $0 })
    }

    private var goalKind: Binding<Int> {
        Binding(
            get: { if case .money = job.dailyGoal { return 1 }; return 0 },
            set: { kind in GoalEditing.useMoney(kind == 1, job: &job, settings: &settings) })
    }

    private var goalMinutes: Binding<Int> {
        Binding(
            get: { if case let .hours(minutes) = job.dailyGoal { return minutes }; return country.lawDayMinutes },
            set: { GoalEditing.set(minutes: $0, job: &job, settings: &settings) })
    }

    /// Уровень переработки по номеру. Номер может устареть, пока строка исчезает (уровень убрали, сменили
    /// страну, вернули закон): тогда чтение даёт запасное значение, а запись ничего не делает — без падения.
    private func tierMinutes(_ index: Int) -> Binding<Int> {
        Binding(
            get: { job.overtimeTiers.indices.contains(index) ? job.overtimeTiers[index].afterMinutes : 0 },
            set: { value in
                guard job.overtimeTiers.indices.contains(index) else { return }
                job.overtimeTiers[index].afterMinutes = value
            })
    }

    private func tierPercent(_ index: Int) -> Binding<Decimal> {
        Binding(
            get: { job.overtimeTiers.indices.contains(index) ? job.overtimeTiers[index].percent : 150 },
            set: { value in
                guard job.overtimeTiers.indices.contains(index) else { return }
                job.overtimeTiers[index].percent = value
            })
    }

    private var goalMoney: Binding<Decimal> {
        Binding(
            get: { if case let .money(value) = job.dailyGoal { return value }; return GoalEditing.defaultMoney },
            set: { GoalEditing.set(money: $0, job: &job, settings: &settings) })
    }

    private var positionText: Binding<String> {
        Binding(get: { job.position ?? "" }, set: { job.position = $0.isEmpty ? nil : $0 })
    }

    private var reminderOn: Binding<Bool> {
        Binding(
            get: { settings.longShiftReminderHours != nil },
            set: { settings.longShiftReminderHours = $0 ? 12 : nil })
    }

    private var hasStart: Binding<Bool> {
        Binding(
            get: { job.employmentStart != nil },
            set: { job.employmentStart = $0 ? (job.employmentStart ?? Date()) : nil })
    }

    private var startDate: Binding<Date> {
        Binding(
            get: { job.employmentStart ?? Date() },
            set: { job.employmentStart = $0 })
    }

    /// Удерживается ли пенсия сейчас, а если нет — с какого месяца начнётся.
    private func pensionStatus(_ month: YearMonth) -> some View {
        let first = PensionEligibility.firstMonth(rules: job, profile: tax, calendar: model.calendar)
        let text: String
        if tax.pensionEmployeePercent == 0 {
            text = L("Пенсия не удерживается: стоит 0%")
        } else if let first, month < first {
            text = L("Пенсия начнёт удерживаться: %@", Fmt.month(first))
        } else {
            text = L("Пенсия сейчас удерживается")
        }
        return Text(text + ". " + L("По возрасту: мужчинам с 21 года, женщинам с 20 лет."))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("pensionStatus")
    }

    private var hasBirthDate: Binding<Bool> {
        Binding(
            get: { tax.birthDate != nil },
            set: { tax.birthDate = $0 ? (tax.birthDate ?? defaultBirthDate) : nil })
    }

    /// Пока дату не выбрали — 25 лет назад, чтобы не крутить колесо от сегодняшнего дня.
    private var defaultBirthDate: Date {
        let now = model.calendar.yearMonth(model.clock.now)
        return model.calendar.date(now.year - 25, 1, 1)
    }

    private var birthDate: Binding<Date> {
        Binding(get: { tax.birthDate ?? defaultBirthDate }, set: { tax.birthDate = $0 })
    }

    private var sex: Binding<Sex> {
        Binding(get: { tax.sex ?? .male }, set: { tax.sex = $0 })
    }

    private var uaBenefit: Binding<Bool> {
        Binding(get: { tax.uaTaxBenefit ?? false }, set: { tax.uaTaxBenefit = $0 })
    }

    private var ukTaxCode: Binding<String> {
        Binding(get: { tax.ukTaxCode ?? "1257L" }, set: { tax.ukTaxCode = $0.uppercased() })
    }

    private var ukScotland: Binding<Bool> {
        Binding(get: { tax.ukScotland ?? false }, set: { tax.ukScotland = $0 })
    }

    private var ukStudentLoan: Binding<UKStudentLoan?> {
        Binding(get: { tax.ukStudentLoan }, set: { tax.ukStudentLoan = $0 })
    }

    private var ukPension: Binding<Decimal> {
        Binding(get: { tax.ukPensionPercent ?? 5 }, set: { tax.ukPensionPercent = $0 })
    }

    private var usFiling: Binding<USFilingStatus> {
        Binding(get: { tax.usFilingStatus ?? .single }, set: { tax.usFilingStatus = $0 })
    }

    private var usNYC: Binding<Bool> {
        Binding(get: { tax.usNewYorkCity ?? false }, set: { tax.usNewYorkCity = $0 })
    }

    private var usRetirement: Binding<Decimal> {
        Binding(get: { tax.usRetirementPercent ?? 0 }, set: { tax.usRetirementPercent = $0 })
    }
}
