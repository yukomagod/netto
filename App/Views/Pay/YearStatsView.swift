import Charts
import SwiftUI
import NettoCore

/// Столбик графика: месяц, ряд (например, «Брутто») и значение.
struct StatBar: Identifiable {
    let id: String
    /// Номер месяца — подпись по оси.
    let month: String
    let series: String
    let value: Double

    init(month: Int, series: String, value: Double) {
        id = "\(month)-\(series)"
        self.month = String(month)
        self.series = series
        self.value = value
    }
}

/// График по месяцам: столбики одного или нескольких рядов. `grouped` — ряды рядом, иначе — друг на друге.
struct StatChart: View {
    let bars: [StatBar]
    let series: [String]
    let colors: [Color]
    var grouped = false

    var body: some View {
        Group {
            if grouped {
                Chart(bars) { bar in
                    BarMark(x: .value(L("Месяц"), bar.month), y: .value(L("Значение"), bar.value))
                        .foregroundStyle(by: .value(L("Ряд"), bar.series))
                        .position(by: .value(L("Ряд"), bar.series))
                }
                .chartForegroundStyleScale(domain: series, range: colors)
            } else {
                Chart(bars) { bar in
                    BarMark(x: .value(L("Месяц"), bar.month), y: .value(L("Значение"), bar.value))
                        .foregroundStyle(by: .value(L("Ряд"), bar.series))
                }
                .chartForegroundStyleScale(domain: series, range: colors)
            }
        }
        .chartLegend(series.count > 1 ? .visible : .hidden)
        .frame(height: 180)
        .padding(.vertical, 4)
    }
}

/// Статистика за год: итоги и графики по месяцам — часы по ставкам, брутто и на руки, переработки,
/// проезд и поездки, доплаты. Каждый месяц считается так же, как на экране «Зарплата».
struct YearStatsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var year: Int
    @State private var stats: YearStats?

    init(year: Int) {
        _year = State(initialValue: year)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { year -= 1 } label: { Image(systemName: "chevron.backward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Предыдущий год"))
                            .accessibilityIdentifier("previousYear")
                        Spacer()
                        Text(String(year)).font(.headline).accessibilityIdentifier("yearTitle")
                        Spacer()
                        Button { year += 1 } label: { Image(systemName: "chevron.forward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Следующий год"))
                            .accessibilityIdentifier("nextYear")
                    }
                    .listRowSeparator(.hidden)
                    if let stats, stats.year == year {
                        totals(stats)
                    } else {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                } header: {
                    Text(L("Итоги года"))
                }
                if let stats, stats.year == year {
                    if stats.isEmpty {
                        Section {
                            Text(L("За %@ год записей нет.", String(year)))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("yearEmpty")
                        }
                    } else {
                        charts(stats)
                    }
                }
            }
            .navigationTitle(L("Статистика за год"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Готово")) { dismiss() }
                        .accessibilityIdentifier("yearStatsDone")
                }
            }
            .task(id: year) {
                await load(year)
            }
        }
    }

    /// Двенадцать месяцев считаются не на главном потоке: экран открывается сразу.
    @MainActor
    private func load(_ year: Int) async {
        let data = model.data
        let now = model.clock.now
        let calendar = model.calendar
        let result = await Task.detached(priority: .userInitiated) {
            YearCalculator.calculate(year: year, data: data, now: now, calendar: calendar)
        }.value
        guard !Task.isCancelled else { return }
        stats = result
    }

    @ViewBuilder
    private func totals(_ stats: YearStats) -> some View {
        total(L("Часы"), Fmt.hours(stats.paidMinutes))
        total(L("Брутто"), Fmt.money(stats.gross), id: "yearGross")
        total(L("На руки"), Fmt.money(stats.net))
        if stats.overtimeMinutes > 0 {
            total(L("Переработка"), Fmt.hours(stats.overtimeMinutes) + " · " + Fmt.money(stats.overtimePay))
        }
        if stats.travel > 0 {
            total(L("Проезд и поездки"), Fmt.money(stats.travel))
        }
        if stats.extras > 0 {
            total(L("Доплаты"), Fmt.money(stats.extras))
        }
    }

    private func total(_ title: String, _ value: String, id: String = "yearTotal") -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier(id)
        }
    }

    @ViewBuilder
    private func charts(_ stats: YearStats) -> some View {
        let regular = L("Обычные")
        let overtime = L("Переработка")
        let rest = model.data.job.restWindow == .weekend ? L("Выходные") : L("Шабат и праздники")
        let gross = L("Брутто")
        let net = L("На руки")
        Section {
            StatChart(bars: Self.bars(stats, [gross, net]) { item in
                [Self.number(item.gross), Self.number(item.net)]
            }, series: [gross, net], colors: [Palette.base, Palette.positive], grouped: true)
        } header: {
            Text(L("Брутто и на руки"))
        }
        Section {
            StatChart(bars: Self.bars(stats, [regular, overtime, rest]) { item in
                [Self.hours(item.regularMinutes), Self.hours(item.overtimeMinutes), Self.hours(item.restMinutes)]
            }, series: [regular, overtime, rest], colors: [Palette.base, Palette.ot1, Palette.rest])
        } header: {
            Text(L("Часы по ставкам"))
        }
        if stats.overtimeMinutes > 0 {
            Section {
                StatChart(bars: Self.bars(stats, [overtime]) { item in [Self.number(item.overtimePay)] },
                          series: [overtime], colors: [Palette.ot1])
            } header: {
                Text(L("Переработки, %@", model.data.job.jurisdiction.symbol))
            }
        }
        if stats.travel > 0 {
            let travel = L("Проезд и поездки")
            Section {
                StatChart(bars: Self.bars(stats, [travel]) { item in [Self.number(item.travel)] },
                          series: [travel], colors: [Palette.travel])
            } header: {
                Text(L("Проезд и поездки, %@", model.data.job.jurisdiction.symbol))
            }
        }
        if stats.extras > 0 {
            let extras = L("Доплаты")
            Section {
                StatChart(bars: Self.bars(stats, [extras]) { item in [Self.number(item.extras)] },
                          series: [extras], colors: [Palette.extra])
            } header: {
                Text(L("Доплаты, %@", model.data.job.jurisdiction.symbol))
            }
        }
    }

    /// Столбики по месяцам: `values` даёт значения месяца в порядке рядов `series`.
    private static func bars(_ stats: YearStats, _ series: [String], values: (MonthStat) -> [Double]) -> [StatBar] {
        var result: [StatBar] = []
        for item in stats.months {
            let numbers = values(item)
            for (index, name) in series.enumerated() where index < numbers.count {
                result.append(StatBar(month: item.month.month, series: name, value: numbers[index]))
            }
        }
        return result
    }

    private static func number(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    private static func hours(_ minutes: Int) -> Double {
        Double(minutes) / 60
    }
}
