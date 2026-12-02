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
                    Picker("Страна", selection: Binding(get: { shown }, set: { country = $0 })) {
                        ForEach(Country.allCases, id: \.self) { item in
                            Text(item.flag).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("lawsCountryPicker")
                    Text(shown == model.data.job.jurisdiction
                         ? "\(shown.title): правила и ставки, по которым считает Netto. У каждого — официальный документ."
                         : "\(shown.title): почитать. Считает Netto по законам страны из настроек.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if facts.isEmpty {
                    Section { Text("Скоро: законы этой страны.").foregroundStyle(.secondary) }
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
            .navigationTitle("Законы и ставки")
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
        case .incomeTax: return israel ? "Подоходный налог" : "Налоги"
        case .bituachLeumi: return israel ? "Битуах Леуми и здоровье" : "Социальные взносы"
        case .pension: return "Пенсия"
        case .minimumWage: return "Минимальная зарплата"
        case .travel: return "Проезд"
        case .hours: return "Часы и переработки"
        case .night: return israel ? "Ночные смены" : "Ночные часы"
        case .restDays: return israel ? "Шабат" : "Выходные"
        case .holidays: return "Праздники"
        case .havraa: return "Дмей авраа"
        case .sick: return "Больничные"
        case .vacation: return "Отпуск"
        }
    }
}

struct FactRow: View {
    let fact: LegalFact

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(fact.title).font(.headline)
                if !fact.verified {
                    Badge(text: "не подтверждено", color: Palette.ot1)
                }
            }
            Text(fact.value).font(.subheadline)
            Text(fact.effective).font(.caption).foregroundStyle(.secondary)
            ForEach(fact.sources, id: \.url) { source in
                VStack(alignment: .leading, spacing: 1) {
                    Link(destination: source.url) {
                        Label(source.official ? "Официальный документ" : "Простым языком",
                              systemImage: source.official ? "building.columns" : "text.book.closed")
                            .font(.subheadline.weight(.semibold))
                    }
                    // Две ссылки в одной строке списка: без этого стиля нажатие открывает обе.
                    .buttonStyle(.borderless)
                    Text(source.title)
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
