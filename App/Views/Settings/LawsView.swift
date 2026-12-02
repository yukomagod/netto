import SwiftUI
import NettoCore

/// «Законы и ставки»: каждое правило, по которому считает Netto, со ссылками на официальные документы.
/// Законы других стран можно почитать отдельно — переключатель сверху.
struct LawsView: View {
    var focus: String?
    @Environment(AppModel.self) private var model
    @State private var country: Country?

    init(focus: String? = nil) {
        self.focus = focus
    }

    private var shown: Country { country ?? model.data.job.jurisdiction }

    private var facts: [LegalFact] {
        switch shown {
        case .israel: return LawParams.params(for: 2026).params.facts
        case .ukraine: return Ukraine2026.facts
        case .uk: return UK2026.facts
        case .usa: return US2026.facts
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    Picker(L("Страна"), selection: Binding(get: { shown }, set: { country = $0 })) {
                        ForEach(Country.allCases, id: \.self) { item in
                            Text(item.flag).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("lawsCountryPicker")
                    Text(shown == model.data.job.jurisdiction
                         ? L("%@: правила и ставки, по которым считает Netto. У каждого — официальный документ.", shown.title)
                         : L("%@: почитать. Считает Netto по законам страны из настроек.", shown.title))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if facts.isEmpty {
                    Section { Text(L("Скоро: законы этой страны.")).foregroundStyle(.secondary) }
                }
                ForEach(LegalTopic.allCases, id: \.self) { topic in
                    let items = facts.filter { $0.topic == topic }
                    if !items.isEmpty {
                        Section(title(topic)) {
                            ForEach(items) { fact in
                                FactRow(fact: fact).id(fact.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L("Законы и ставки"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                // Список должен успеть построиться, иначе прокрутка к правилу не срабатывает.
                guard let focus else { return }
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation { proxy.scrollTo(focus, anchor: .top) }
            }
        }
    }

    private func title(_ topic: LegalTopic) -> String {
        let israel = shown == .israel
        switch topic {
        case .incomeTax: return israel ? L("Подоходный налог") : L("Налоги")
        case .bituachLeumi: return israel ? L("Битуах Леуми и здоровье") : L("Социальные взносы")
        case .pension: return L("Пенсия")
        case .minimumWage: return L("Минимальная зарплата")
        case .travel: return L("Проезд")
        case .hours: return L("Часы и переработки")
        case .night: return israel ? L("Ночные смены") : L("Ночные часы")
        case .restDays: return israel ? L("Шабат") : L("Выходные")
        case .holidays: return L("Праздники")
        case .havraa: return L("Дмей авраа")
        case .sick: return L("Больничные")
        case .vacation: return L("Отпуск")
        }
    }
}

struct FactRow: View {
    let fact: LegalFact

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(fact.localizedTitle).font(.headline)
                if !fact.verified {
                    Badge(text: L("не подтверждено"), color: Palette.ot1)
                }
            }
            Text(fact.localizedValue.keepingNumbersTogether).font(.subheadline)
            Text(fact.localizedEffective).font(.caption).foregroundStyle(.secondary)
            ForEach(fact.sources, id: \.url) { source in
                VStack(alignment: .leading, spacing: 1) {
                    Link(destination: source.url) {
                        Label(source.official ? L("Официальный документ") : L("Простым языком"),
                              systemImage: source.official ? "building.columns" : "text.book.closed")
                            .font(.subheadline.weight(.semibold))
                    }
                    // Две ссылки в одной строке списка: без этого стиля нажатие открывает обе.
                    .buttonStyle(.borderless)
                    Text(source.localizedTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lawFact-\(fact.id)")
    }
}

extension String {
    /// Пробелы внутри чисел и перед знаком валюты — неразрывные: «4 660 ₴» не делится на две строки.
    var keepingNumbersTogether: String {
        replacingOccurrences(of: #"(\d) (?=\d)"#, with: "$1\u{00A0}", options: .regularExpression)
            .replacingOccurrences(of: #"(\d) (?=[₪₴£$€%])"#, with: "$1\u{00A0}", options: .regularExpression)
    }
}
