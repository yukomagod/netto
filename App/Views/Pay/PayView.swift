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
                    deduction("Подоходный налог", result.deductions.incomeTax, color: Color(hex: 0xE11D48),
                              note: "шкала − \(Fmt.number(model.data.tax.creditPoints)) נקודות זיכוי − кредит за пенсию \(Fmt.money(result.deductions.pensionCredit))",
                              fact: "tax_brackets")
                    deduction("Битуах Леуми", result.deductions.bituachLeumi, color: Palette.ot1, note: "две ставки: до порога и выше", fact: "bl_health")
                    deduction("Налог на здоровье", result.deductions.health, color: Palette.ot1, note: nil, fact: "bl_health")
                    if result.pensionActive {
                        deduction("Пенсия", result.deductions.pensionEmployee, color: Palette.base,
                                  note: "от базы \(Fmt.money(result.pensionBase))", fact: "pension")
                    }
                    if result.deductions.keren > 0 {
                        deduction("Керен иштальмут", result.deductions.keren, color: Palette.base, note: nil, fact: nil)
                    }
                } header: {
                    Text("Удержано")
                } footer: {
                    if !result.pensionActive {
                        Text("Пенсия в этом месяце ещё не удерживается: без прежнего фонда она начинается с 7-го месяца работы.")
                    }
                }
                Section("Работодатель дополнительно") {
                    row("Пенсия работодателя", result.employer.pension)
                    row("Выходное пособие (פיצויים)", result.employer.severance)
                }
                Section {
                    ShareLink(item: csv(result)) {
                        Label("Экспорт CSV", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("Это оценка по правилам и ставкам из раздела «Законы и ставки».")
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
            Text("брутто \(Fmt.money(result.gross)) · удержано \(Fmt.money(result.deductions.total))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            GeometryReader { geo in
                let parts: [(Decimal, Color)] = [
                    (result.net, Palette.positive),
                    (result.deductions.incomeTax, Color(hex: 0xE11D48)),
                    (result.deductions.bituachLeumi + result.deductions.health, Palette.ot1),
                    (result.deductions.pensionEmployee + result.deductions.keren, Palette.base)
                ]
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

    private func csv(_ result: MonthResult) -> String {
        var lines = ["Строка;Часы;Ставка;Процент;Сумма"]
        for line in result.lines {
            let hours = line.minutes.map { Fmt.number(Decimal($0) / 60) } ?? ""
            let rate = line.rate.map { Fmt.number($0) } ?? ""
            let percent = line.percent.map { Fmt.number($0) } ?? ""
            lines.append("\(line.title);\(hours);\(rate);\(percent);\(Fmt.number(line.amount))")
        }
        lines.append("Брутто;;;;\(Fmt.number(result.gross))")
        lines.append("Подоходный налог;;;;\(Fmt.number(result.deductions.incomeTax))")
        lines.append("Битуах Леуми;;;;\(Fmt.number(result.deductions.bituachLeumi))")
        lines.append("Налог на здоровье;;;;\(Fmt.number(result.deductions.health))")
        lines.append("Пенсия;;;;\(Fmt.number(result.deductions.pensionEmployee))")
        lines.append("На руки;;;;\(Fmt.number(result.net))")
        return lines.joined(separator: "\n")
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
