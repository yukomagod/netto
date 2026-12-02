import SwiftUI
import NettoCore

/// Зарплата за месяц: брутто → удержания → на руки. Каждая строка раскрывается до формулы и правила.
struct PayView: View {
    @Environment(AppModel.self) private var model
    @State private var month = IsraelCalendar.shared.yearMonth(Date())

    init() {}

    var body: some View {
        NavigationStack {
            let result = model.month(month)
            List {
                Section {
                    HStack {
                        Button { month = month.adding(months: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Предыдущий месяц")
                        Spacer()
                        Text(Fmt.month(month)).font(.headline)
                        Spacer()
                        Button { month = month.adding(months: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Следующий месяц")
                    }
                    hero(result)
                }
                if result.paramsAreFallback {
                    Section {
                        Label("Ставки \(String(month.year)) ещё не опубликованы — считаем по \(String(result.paramsYear))",
                              systemImage: "info.circle")
                            .font(.footnote)
                    }
                }
                Section {
                    ForEach(result.lines) { line in
                        PayLineRow(line: line)
                    }
                    HStack {
                        Text("Брутто").font(.headline)
                        Spacer()
                        Text(Fmt.money(result.gross)).font(.headline).monospacedDigit()
                    }
                } header: {
                    Text("Начислено")
                }
                Section {
                    ForEach(result.taxLines) { line in
                        deduction(line.title, line.amount, color: Palette.deduction(line.id), note: line.note, fact: line.factID)
                    }
                    if result.taxLines.isEmpty {
                        Text("Удержаний нет").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Удержано")
                } footer: {
                    if result.country == .israel && !result.pensionActive {
                        Text("Пенсия в этом месяце ещё не удерживается: без прежнего фонда она начинается с 7-го месяца работы.")
                    }
                }
                if !result.employerLines.isEmpty {
                    Section("Работодатель дополнительно") {
                        ForEach(result.employerLines) { line in
                            row(line.title, line.amount)
                        }
                    }
                }
                Section {
                    ShareLink(item: MonthReportFile(month: month, data: model.data, result: result),
                              preview: SharePreview("Отчёт Netto · \(Fmt.month(month))", image: Image(systemName: "doc.richtext"))) {
                        Label("Отчёт PDF", systemImage: "doc.richtext")
                    }
                    .accessibilityIdentifier("exportPDF")
                    ShareLink(item: MonthCSVFile(month: month, result: result),
                              preview: SharePreview("Таблица Netto · \(Fmt.month(month))", image: Image(systemName: "tablecells"))) {
                        Label("Таблица CSV", systemImage: "tablecells")
                    }
                    .accessibilityIdentifier("exportCSV")
                } header: {
                    Text("Отчёт за месяц")
                } footer: {
                    Text("PDF: итоги, начисления, удержания и все смены. Это оценка по правилам и ставкам из раздела «Законы и ставки».")
                }
            }
            .navigationTitle("Зарплата")
            .navigationDestination(for: String.self) { id in LawsView(focus: id) }
        }
    }

    private func hero(_ result: MonthResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("На руки, оценка").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(Fmt.money(result.net))
                .font(.system(size: 36, weight: .bold).monospacedDigit())
                .accessibilityIdentifier("monthNet")
            Text("брутто \(Fmt.money(result.gross)) · удержано \(Fmt.money(result.gross - result.net))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            GeometryReader { geo in
                let parts: [(Decimal, Color)] = [(result.net, Palette.positive)]
                    + result.taxLines.map { ($0.amount, Palette.deduction($0.id)) }
                let total = max(NSDecimalNumber(decimal: result.gross).doubleValue, 1)
                HStack(spacing: 2) {
                    ForEach(0..<parts.count, id: \.self) { index in
                        let value = NSDecimalNumber(decimal: parts[index].0).doubleValue
                        if value > 0 {
                            parts[index].1.frame(width: max(2, geo.size.width * value / total))
                        }
                    }
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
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
                    NavigationLink(value: fact) { Text("Правило →").font(.caption.weight(.semibold)) }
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

/// Строка начисления: раскрывается до формулы и ссылки на правило.
struct PayLineRow: View {
    let line: PayLine
    @State private var open = false

    init(line: PayLine) {
        self.line = line
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 4) {
                Text(line.formula).font(.footnote.monospacedDigit())
                Text("Смен: \(line.shiftIDs.count)").font(.caption).foregroundStyle(.secondary)
                if let fact = line.factID {
                    NavigationLink(value: fact) { Text("Правило →").font(.caption.weight(.semibold)) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Palette.color(line.category)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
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
