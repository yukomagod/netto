import SwiftUI
import NettoCore

/// «Законы и ставки»: каждое правило, по которому считает Netto, со ссылками на официальные документы.
struct LawsView: View {
    var focus: String?
    private let facts = LawParams.params(for: 2026).params.facts

    init(focus: String? = nil) {
        self.focus = focus
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    Text("Правила и ставки, по которым считает Netto. У каждого — официальный документ и пересказ простым языком.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
            .navigationTitle("Законы и ставки 2026")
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
        switch topic {
        case .incomeTax: return "Подоходный налог"
        case .bituachLeumi: return "Битуах Леуми и здоровье"
        case .pension: return "Пенсия"
        case .minimumWage: return "Минимальная зарплата"
        case .travel: return "Проезд"
        case .hours: return "Часы и переработки"
        case .night: return "Ночные смены"
        case .restDays: return "Шабат"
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
