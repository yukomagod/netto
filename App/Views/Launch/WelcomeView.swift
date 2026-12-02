import SwiftUI
import NettoCore

/// Приветственный экран при первом открытии: анимированный знак, три главные возможности,
/// ставка в час и «Начать». Всё остальное — по закону, меняется в настройках.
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

    private let features: [Feature] = [
        Feature(icon: "timer", color: Palette.base, title: L("Смена в одно нажатие"),
                text: L("Живой таймер на экране блокировки и в Dynamic Island")),
        Feature(icon: "shekelsign.circle", color: Palette.positive, title: L("Зарплата по закону Израиля"),
                text: L("Переработки, шабат, налоги и пенсия — по ставкам 2026, каждая цифра с формулой")),
        Feature(icon: "doc.text.magnifyingglass", color: Palette.rest, title: L("Проверка тлуша"),
                text: L("Скоро: нейросеть сверит тлуш и отчёт часов с расчётом и найдёт недоплату"))
    ]

    private var minimumWage: Decimal {
        LawParams.params(for: 2026).params.minimumHourly(for: model.calendar.yearMonth(Date()))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                NettoMark(drawn: drawn, showMark: showMark)
                    .frame(width: 132, height: 132)
                    .padding(.top, 24)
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
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("Где работаешь? Валюта выберет законы")).font(.headline)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(Country.allCases, id: \.self) { item in
                                    Button {
                                        withAnimation(.snappy) { country = item }
                                    } label: {
                                        Text("\(item.flag) \(item.symbol) \(item.title)")
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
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
                                Picker(L("Штат"), selection: $state) {
                                    Text(L("Другой — только федеральные")).tag(USState?.none)
                                    ForEach(USState.allCases, id: \.self) { item in
                                        Text(item.title).tag(Optional(item))
                                    }
                                }
                            }
                            Text(country.lawSummary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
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
                            if country == .israel {
                                Text(rate < minimumWage
                                     ? L("Это ниже минимальной ставки (%@). Netto подсветит это при проверке тлуша.", Fmt.rate(minimumWage))
                                     : L("Минимальная ставка сейчас — %@ в час.", Fmt.rate(minimumWage)))
                                    .font(.footnote)
                                    .foregroundStyle(rate < minimumWage ? Color.red : Color.secondary)
                            }
                        }
                    }
                    Button(L("Начать")) {
                        welcomed += 1
                        withAnimation(.easeInOut(duration: 0.45)) {
                            model.completeOnboarding(hourlyRate: rate, country: country, state: country == .usa ? state : nil)
                        }
                    }
                    .buttonStyle(FilledButtonStyle(background: .accentColor))
                    .accessibilityIdentifier("welcomeStartButton")
                    Text(L("Остальное поставлю по закону — поменяешь в настройках."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .opacity(showSetup ? 1 : 0)
                .offset(y: showSetup ? 0 : 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .sensoryFeedback(.success, trigger: welcomed)
        .accessibilityIdentifier("welcomeScreen")
        .task { await play() }
    }

    /// ± на целый шекель: 35,40 → 36 или 35.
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
