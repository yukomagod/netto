import SwiftUI
import NettoCore

/// Приветственный экран при первом открытии: язык, анимированный знак, три главные возможности,
/// страна, ставка в час и «Начать» (всегда видна внизу). Всё остальное — по закону, меняется в настройках.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    @State private var showMark = false
    @State private var showTitle = false
    @State private var visibleFeatures = 0
    @State private var showSetup = false
    @State private var rate: Decimal = 45
    @State private var welcomed = 0
    @State private var country: Country = .israel
    @State private var state: USState?

    init() {}

    private struct Feature {
        let icon: String
        let color: Color
        let title: String
        let text: String
    }

    /// Возможности — про выбранную страну (и на выбранном языке: считаются при каждой отрисовке).
    private var features: [Feature] {
        [
            Feature(icon: "timer", color: Palette.base, title: L("Смена в одно нажатие"),
                    text: L("Живой таймер на экране блокировки и в Dynamic Island")),
            payFeature,
            checkFeature
        ]
    }

    private var payFeature: Feature {
        switch country {
        case .israel:
            return Feature(icon: "shekelsign.circle", color: Palette.positive, title: L("Зарплата по закону Израиля"),
                           text: L("Переработки, шабат, налоги и пенсия — по ставкам 2026, каждая цифра с формулой"))
        case .ukraine:
            return Feature(icon: "hryvniasign.circle", color: Palette.positive, title: L("Зарплата по закону Украины"),
                           text: L("Сверхурочные, выходные, ночные, ПДФО и военный сбор — каждая цифра с формулой"))
        case .uk:
            return Feature(icon: "sterlingsign.circle", color: Palette.positive, title: L("Зарплата по закону Великобритании"),
                           text: L("PAYE, National Insurance и пенсия — по ставкам 2026/27, каждая цифра с формулой"))
        case .usa:
            return Feature(icon: "dollarsign.circle", color: Palette.positive, title: L("Зарплата по закону США"),
                           text: L("Переработка, федеральные налоги и налоги штата — каждая цифра с формулой"))
        }
    }

    private var checkFeature: Feature {
        country == .israel
            ? Feature(icon: "doc.text.magnifyingglass", color: Palette.rest, title: L("Проверка тлуша"),
                      text: L("Сверит тлуш и отчёт часов с расчётом Netto и покажет, где недоплатили"))
            : Feature(icon: "list.bullet.clipboard", color: Palette.rest, title: L("Сверка с отчётом часов"),
                      text: L("Сверит отчёт часов работодателя с твоими сменами и покажет, каких часов в нём нет"))
    }

    private var currentMonth: YearMonth { model.calendar.yearMonth(Date()) }

    /// Минимальная ставка выбранной страны (для США — штата).
    private var minimumWage: Decimal {
        minimum(country, state)
    }

    private func minimum(_ country: Country, _ state: USState?) -> Decimal {
        country.minimumHourly(state: country == .usa ? state : nil, month: currentMonth)
    }

    var body: some View {
        // Смена языка перерисовывает экран заново, не сбрасывая выбор (см. RootView).
        let _ = model.data.settings.language
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    Spacer()
                    languagePicker
                }
                NettoMark(drawn: drawn, showMark: showMark, symbol: country.symbol)
                    .frame(width: 132, height: 132)
                VStack(spacing: 6) {
                    Text(L("Добро пожаловать в Netto"))
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    Text(L("Сколько на руки — и честно ли"))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .opacity(showTitle ? 1 : 0)
                .offset(y: showTitle ? 0 : 14)

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(features.indices, id: \.self) { index in
                        let feature = features[index]
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: feature.icon)
                                .font(.title2)
                                .foregroundStyle(feature.color)
                                .frame(width: 44, height: 44)
                                .background(feature.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feature.title).font(.headline)
                                Text(feature.text).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .opacity(index < visibleFeatures ? 1 : 0)
                        .offset(y: index < visibleFeatures ? 0 : 18)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 12) {
                    countryCard
                    rateCard
                }
                .opacity(showSetup ? 1 : 0)
                .offset(y: showSetup ? 0 : 24)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("welcomeScreen")
        // «Начать» всегда на экране, а не под сгибом.
        .safeAreaInset(edge: .bottom) { startBar }
        // Прокрученный текст не залезает под часы и батарею: под строкой состояния — полоса фона.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(.bar)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .sensoryFeedback(.success, trigger: welcomed)
        .task { await play() }
        .onChange(of: country) { old, new in
            adjustRate(from: minimum(old, state), to: minimum(new, state))
        }
        .onChange(of: state) { old, new in
            adjustRate(from: minimum(country, old), to: minimum(country, new))
        }
    }

    // MARK: - Части экрана

    private var languagePicker: some View {
        Picker(L("Язык"), selection: language) {
            ForEach(AppLanguage.allCases, id: \.self) { item in
                Text(item.nativeName).tag(item)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("welcomeLanguagePicker")
    }

    private var language: Binding<AppLanguage> {
        Binding(
            get: { model.data.settings.language },
            set: { value in
                var settings = model.data.settings
                settings.language = value
                model.update(settings: settings)
            })
    }

    private var countryCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Где работаешь? Валюта выберет законы")).font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(Country.allCases, id: \.self) { item in
                        Button {
                            withAnimation(.snappy) { country = item }
                        } label: {
                            Text(verbatim: L10n.directionMark + "\(item.flag) \(item.symbol) \(item.title)")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(country == item ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(country == item ? Color.accentColor : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("welcomeCountry-\(item.rawValue)")
                    }
                }
                if country == .usa {
                    HStack {
                        Text(L("Штат")).font(.subheadline)
                        Spacer()
                        Picker(L("Штат"), selection: $state) {
                            Text(L("Другой — только федеральные")).tag(USState?.none)
                            ForEach(USState.allCases, id: \.self) { item in
                                Text(item.title).tag(Optional(item))
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("welcomeStatePicker")
                    }
                }
                Text(country.lawSummary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var rateCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Сколько тебе платят в час?")).font(.headline)
                HStack {
                    Button { rate = max(1, wholeStep(rate, by: -1)) } label: { Image(systemName: "minus.circle.fill") }
                        .accessibilityLabel(L("Меньше"))
                    Spacer()
                    TextField("35,40", value: $rate, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 34, weight: .bold).monospacedDigit())
                        .frame(maxWidth: 150)
                        .accessibilityIdentifier("welcomeRateField")
                    Text(country.symbol).font(.system(size: 28, weight: .bold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { rate = wholeStep(rate, by: 1) } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel(L("Больше"))
                }
                .font(.system(size: 34))
                .buttonStyle(.borderless)
                Text(L("Нажми на сумму, чтобы ввести точно, например 47,50."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(minimumWageText)
                    .font(.footnote)
                    .foregroundStyle(rate < minimumWage ? Color.red : Color.secondary)
            }
        }
    }

    /// Минимальная ставка страны в её валюте; ниже неё — предупреждение.
    private var minimumWageText: String {
        let amount = Fmt.rate(minimumWage, currency: country.currencyCode)
        guard rate < minimumWage else { return L("Минимальная ставка сейчас — %@ в час.", amount) }
        return country == .israel
            ? L("Это ниже минимальной ставки (%@). Netto подсветит это при проверке тлуша.", amount)
            : L("Это ниже минимальной ставки (%@).", amount)
    }

    private var startBar: some View {
        VStack(spacing: 6) {
            Button(L("Начать")) {
                welcomed += 1
                withAnimation(.easeInOut(duration: 0.45)) {
                    model.completeOnboarding(hourlyRate: rate, country: country, state: country == .usa ? state : nil)
                }
                AppIconSwitcher.sync(model)
            }
            .buttonStyle(FilledButtonStyle(background: .accentColor))
            .accessibilityIdentifier("welcomeStartButton")
            Text(L("Остальное поставлю по закону — поменяешь в настройках."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("Netto by yukoma")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .opacity(showSetup ? 1 : 0)
    }

    // MARK: - Ставка

    /// Ставку ещё не меняли (она равна минимальной прежней страны) — подставить минимальную новой.
    private func adjustRate(from oldMinimum: Decimal, to newMinimum: Decimal) {
        if rate == oldMinimum {
            rate = newMinimum
        }
    }

    /// ± на целую единицу валюты: 35,40 → 36 или 35.
    private func wholeStep(_ value: Decimal, by delta: Int) -> Decimal {
        var input = value
        var floor = Decimal()
        NSDecimalRound(&floor, &input, 0, .down)
        if delta > 0 { return floor + Decimal(delta) }
        return floor == value ? floor + Decimal(delta) : floor
    }

    @MainActor
    private func play() async {
        rate = model.data.job.hourlyRate
        if reduceMotion {
            withAnimation(.easeIn(duration: 0.3)) {
                drawn = true
                showMark = true
                showTitle = true
                visibleFeatures = features.count
                showSetup = true
            }
            return
        }
        drawn = true
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { showMark = true }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeOut(duration: 0.4)) { showTitle = true }
        for index in features.indices {
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { visibleFeatures = index + 1 }
        }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { showSetup = true }
    }
}
