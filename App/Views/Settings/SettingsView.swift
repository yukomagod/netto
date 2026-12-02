import SwiftUI
import NettoCore

/// Настройки простыми словами. Всё, что не трогали, — по закону Израиля 2026.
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

    init() {}

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        LawsView(focus: nil)
                    } label: {
                        Label("Законы и ставки 2026", systemImage: "building.columns")
                    }
                    .accessibilityIdentifier("lawsRow")
                }

                Section("Оформление") {
                    Picker("Тема", selection: $settings.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Цвет и значок")
                        HStack(spacing: 8) {
                            ForEach(AccentChoice.allCases, id: \.self) { choice in
                                Button {
                                    settings.accent = choice
                                    AppIconSwitcher.apply(choice)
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

                Section {
                    Button {
                        importKind = .payslip
                    } label: {
                        Label("Заполнить из тлуша", systemImage: "doc.text.viewfinder")
                    }
                    .accessibilityIdentifier("importPayslipButton")
                    Button {
                        importKind = .contract
                    } label: {
                        Label("Заполнить из договора", systemImage: "signature")
                    }
                    .accessibilityIdentifier("importContractButton")
                    Button {
                        confirmLaw = true
                    } label: {
                        Label("Всё как по закону", systemImage: "building.columns")
                    }
                    .accessibilityIdentifier("resetToLawButton")
                } header: {
                    Text("Быстрая настройка")
                } footer: {
                    Text("Всё можно менять самому. Тлуш или договор прочитает Claude, а перенести ты выберешь сам. «Как по закону» вернёт правила расчёта по закону Израиля 2026; ставка, должность, цель и налоговые пункты останутся твоими.")
                }

                Section {
                    if hasKey {
                        LabeledContent("Ключ", value: "сохранён")
                        Button("Удалить ключ", role: .destructive) {
                            KeychainStore.delete()
                            hasKey = false
                        }
                    } else {
                        SecureField("Вставь ключ (sk-ant-…)", text: $newKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Сохранить ключ") {
                            hasKey = KeychainStore.save(newKey.trimmingCharacters(in: .whitespacesAndNewlines))
                            newKey = ""
                        }
                        .disabled(newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("Ключ Claude")
                } footer: {
                    Text("Нужен, чтобы читать тлуш и договор. Создай ключ на console.anthropic.com → API Keys. Хранится только в связке ключей этого iPhone; документ уходит в Claude, только когда ты сам его выберешь.")
                }

                Section("Работа") {
                    TextField("Название", text: $job.name)
                    TextField("Должность", text: positionText)
                        .accessibilityIdentifier("positionField")
                    LabeledContent("Ставка в час, ₪") {
                        TextField("45", value: $job.hourlyRate, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Проезд", selection: travelKind) {
                        Text("за день").tag(0)
                        Text("за месяц").tag(1)
                        Text("нет").tag(2)
                    }
                    if travelKind.wrappedValue != 2 {
                        LabeledContent("Сумма проезда, ₪") {
                            TextField("22,60", value: travelAmount, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Stepper("Минимум за смену (השלמה): \(job.hashlamaMinMinutes == 0 ? "нет" : Fmt.hm(minutes: job.hashlamaMinMinutes))",
                            value: $job.hashlamaMinMinutes, in: 0...720, step: 30)
                }

                Section {
                    ForEach(job.overtimeTiers.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            Stepper("Уровень \(index + 1): после \(Fmt.hm(minutes: job.overtimeTiers[index].afterMinutes)) ч",
                                    value: $job.overtimeTiers[index].afterMinutes, in: 60...1440, step: 6)
                            Picker("Процент", selection: $job.overtimeTiers[index].percent) {
                                ForEach([125, 150, 175, 200], id: \.self) { value in
                                    Text("\(value)%").tag(Decimal(value))
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    Toggle("Ночью норма 7 ч", isOn: $job.nightRule)
                    Toggle("Переработка сверх 42 ч в неделю", isOn: $job.weeklyOvertime)
                    Button("Вернуть как по закону") { job.overtimeTiers = OvertimeTier.law }
                } header: {
                    Text("Переработка")
                } footer: {
                    Text("По закону: после 8:36 смены — 125%, ещё через 2 ч — 150%. Поменяй, если у работодателя иначе.")
                }

                Section {
                    Stepper("С пятницы \(Fmt.hm(minutes: shabbatFrom.wrappedValue))", value: shabbatFrom, in: 600...1320, step: 15)
                    Stepper("До субботы \(Fmt.hm(minutes: shabbatTo.wrappedValue))", value: shabbatTo, in: 900...1439, step: 15)
                    Toggle("Праздники как шабат", isOn: $job.holidaysAsRest)
                } header: {
                    Text("Шабат и праздники")
                } footer: {
                    Text("Часы в это время — 150%, переработка в них — 175% и 200%.")
                }

                Section {
                    Picker("Цель", selection: goalKind) {
                        Text("часы").tag(0)
                        Text("₪").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if goalKind.wrappedValue == 0 {
                        Stepper("\(Fmt.hm(minutes: goalMinutes.wrappedValue)) ч",
                                onIncrement: {
                                    goalMinutes.wrappedValue = StepGrid.up(goalMinutes.wrappedValue, step: 15, range: 15...1440)
                                },
                                onDecrement: {
                                    goalMinutes.wrappedValue = StepGrid.down(goalMinutes.wrappedValue, step: 15, range: 15...1440)
                                })
                        if goalMinutes.wrappedValue != GoalEditing.lawMinutes {
                            Button("Как по закону — 8:36") { goalMinutes.wrappedValue = GoalEditing.lawMinutes }
                        }
                    } else {
                        LabeledContent("Сумма, ₪") {
                            TextField("400", value: goalMoney, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } header: {
                    Text("Цель на день")
                } footer: {
                    Text("Цель твоя и сохраняется: для часов и для суммы — каждая своя.")
                }

                Section {
                    Picker("Показывать", selection: $settings.earningsDisplay) {
                        Text("каждую секунду").tag(EarningsDisplay.perSecond)
                        Text("по минутам").tag(EarningsDisplay.perMinute)
                    }
                    .accessibilityIdentifier("earningsDisplayPicker")
                } header: {
                    Text("Счётчик «Заработано»")
                } footer: {
                    Text("Каждую секунду — видно, как растёт сумма. В зарплату идут только полные минуты, поэтому внутри минуты счётчик может обгонять расчёт на несколько агорот. Месяц, отчёты и проверка тлуша — всегда по минутам.")
                }

                Section {
                    Toggle("Напомнить, если смена длиннее", isOn: reminderOn)
                    if let hours = settings.longShiftReminderHours {
                        Stepper("\(hours) ч", value: Binding(get: { hours }, set: { settings.longShiftReminderHours = $0 }), in: 1...36)
                    }
                } header: {
                    Text("Напоминание")
                } footer: {
                    Text("Лимита на длину смены нет. Напоминание — только если включишь.")
                }

                Section("Налоги") {
                    LabeledContent("נקודות זיכוי") {
                        TextField("2,25", value: $tax.creditPoints, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Stepper("Пенсия работника: \(Fmt.number(tax.pensionEmployeePercent))%", value: $tax.pensionEmployeePercent, in: 0...10, step: 0.5)
                    Stepper("Керен иштальмут: \(Fmt.number(tax.kerenEmployeePercent))%", value: $tax.kerenEmployeePercent, in: 0...5, step: 0.5)
                    Toggle("Дата начала работы", isOn: hasStart)
                    if job.employmentStart != nil {
                        DatePicker("Начал работать", selection: startDate, displayedComponents: .date)
                    }
                    Toggle("Раньше был пенсионный фонд", isOn: $job.hadPensionFundBefore)
                }

                Section("Подпись приложения") {
                    if let expires = signing.expiresAt {
                        LabeledContent("Подпись до", value: Fmt.shortDay(expires))
                        Button("Открыть AltStore") {
                            if let url = URL(string: "altstore://") { openURL(url) }
                        }
                    } else {
                        Text("Сборка без подписи AltStore (симулятор)").foregroundStyle(.secondary)
                    }
                }

                Section {
                    Text("Netto \(NettoCore.version) · всё бесплатно, без рекламы и подписок")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Настройки")
            .sheet(item: $importKind) { kind in
                DocumentImportSheet(kind: kind, job: $job, tax: $tax, settings: $settings)
            }
            .confirmationDialog("Вернуть правила по закону?", isPresented: $confirmLaw, titleVisibility: .visible) {
                Button("Вернуть по закону") {
                    job = job.resettingRulesToLaw()
                    tax.pensionEmployeePercent = 6
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Переработки, шабат, ночные смены, недельная норма, השלמה, проезд и пенсия 6% — как по закону.")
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
            .onChange(of: settings) { _, value in
                guard loaded else { return }
                model.update(settings: value)
                LiveActivityController.shared.syncSoon(model: model)
            }
        }
    }

    // MARK: - Привязки к значениям внутри перечислений

    private var travelKind: Binding<Int> {
        Binding(
            get: {
                switch job.travel {
                case .perWorkDay: return 0
                case .perMonth: return 1
                case .none: return 2
                }
            },
            set: { kind in
                let amount = travelAmount.wrappedValue == 0 ? Decimal(string: "22.60")! : travelAmount.wrappedValue
                job.travel = kind == 0 ? .perWorkDay(amount) : (kind == 1 ? .perMonth(amount) : .none)
            })
    }

    private var travelAmount: Binding<Decimal> {
        Binding(
            get: {
                switch job.travel {
                case let .perWorkDay(value), let .perMonth(value): return value
                case .none: return 0
                }
            },
            set: { value in
                switch job.travel {
                case .perWorkDay: job.travel = .perWorkDay(value)
                case .perMonth: job.travel = .perMonth(value)
                case .none: break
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

    private var goalKind: Binding<Int> {
        Binding(
            get: { if case .money = job.dailyGoal { return 1 }; return 0 },
            set: { kind in GoalEditing.useMoney(kind == 1, job: &job, settings: &settings) })
    }

    private var goalMinutes: Binding<Int> {
        Binding(
            get: { if case let .hours(minutes) = job.dailyGoal { return minutes }; return GoalEditing.lawMinutes },
            set: { GoalEditing.set(minutes: $0, job: &job, settings: &settings) })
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
}
