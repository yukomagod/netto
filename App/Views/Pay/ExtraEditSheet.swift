import SwiftUI
import NettoCore

extension ExtraKind {
    /// Название вида доплаты — и название строки, если своё не введено.
    var title: String {
        switch self {
        case .bonus: return L("Бонус")
        case .tips: return L("Чаевые")
        case .oneTime: return L("Разовая доплата")
        }
    }

    /// Короткое название для переключателя.
    var shortTitle: String {
        switch self {
        case .bonus: return L("Бонус")
        case .tips: return L("Чаевые")
        case .oneTime: return L("Разовая")
        }
    }

    var symbolName: String {
        switch self {
        case .bonus: return "gift"
        case .tips: return "hand.thumbsup"
        case .oneTime: return "plus.circle"
        }
    }
}

extension MonthExtra {
    /// Название для экрана: своё, а если пусто — вид доплаты на языке приложения.
    var displayTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? resolvedKind.title : name
    }

    /// «Бонус · в налог · в пенсию» — что это за доплата и куда она идёт.
    func caption(showPension: Bool) -> String {
        var parts = [resolvedKind.title, taxable ? L("в налог") : L("без налога")]
        if showPension && pensionable { parts.append(L("в пенсию")) }
        return parts.joined(separator: " · ")
    }
}

/// Строка доплаты в «Зарплате».
struct ExtraRow: View {
    let extra: MonthExtra
    let showPension: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: extra.resolvedKind.symbolName)
                .foregroundStyle(Palette.extra)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                // Цвета текста — свои, а не кнопки: синий в Netto — это обычные часы.
                Text(extra.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                Text(extra.caption(showPension: showPension)).font(.caption).foregroundStyle(Color.secondary)
            }
            Spacer()
            Text(Fmt.money(extra.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Color.primary)
        }
    }
}

/// Лист доплаты: вид, название, сумма, месяц, «в налог», «в пенсию».
struct ExtraEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MonthExtra
    @State private var amount: Decimal?
    @State private var confirm = ConfirmState()
    private let isNew: Bool

    init(extra: MonthExtra, isNew: Bool) {
        _draft = State(initialValue: extra)
        _amount = State(initialValue: extra.amount > 0 ? extra.amount : nil)
        self.isNew = isNew
    }

    private var country: Country { model.data.job.jurisdiction }

    private var kind: Binding<ExtraKind> {
        Binding(get: { draft.resolvedKind }, set: { draft.kind = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Вид доплаты"), selection: kind) {
                        ForEach(ExtraKind.allCases, id: \.self) { item in
                            Text(item.shortTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("extraKindPicker")
                    TextField(L("Название (необязательно)"), text: $draft.title)
                        .accessibilityIdentifier("extraTitleField")
                    LabeledContent(L("Сумма, %@", country.symbol)) {
                        NumberField("500", value: $amount)
                            .accessibilityIdentifier("extraAmountField")
                    }
                    HStack {
                        Button { draft.month = draft.month.adding(months: -1) } label: { Image(systemName: "chevron.backward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Предыдущий месяц"))
                        Spacer()
                        Text(Fmt.month(draft.month))
                        Spacer()
                        Button { draft.month = draft.month.adding(months: 1) } label: { Image(systemName: "chevron.forward") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Следующий месяц"))
                    }
                }
                Section {
                    Toggle(L("В налог"), isOn: $draft.taxable)
                        .accessibilityIdentifier("extraTaxableToggle")
                    if country == .israel {
                        Toggle(L("В пенсию"), isOn: $draft.pensionable)
                            .accessibilityIdentifier("extraPensionableToggle")
                    }
                } footer: {
                    Text(country == .israel
                         ? L("Доплата всегда входит в брутто. «В налог» — с неё считаются налоги и взносы. «В пенсию» — с неё идут пенсионные отчисления.")
                         : L("Доплата всегда входит в брутто. «В налог» — с неё считаются налоги и взносы."))
                }
                if !isNew {
                    Section {
                        Button(confirm.isArmed("delete") ? L("Точно удалить?") : L("Удалить доплату")) {
                            guard confirm.confirm("delete") else { return }
                            model.deleteExtra(draft.id)
                            dismiss()
                        }
                        .foregroundStyle(confirm.isArmed("delete") ? Palette.ot1 : Color.red)
                        .accessibilityIdentifier("extraDeleteButton")
                    }
                }
            }
            .navigationTitle(isNew ? L("Новая доплата") : L("Доплата"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Отмена")) { dismiss() }
                        .accessibilityIdentifier("extraCancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Сохранить")) { save() }
                        .disabled((amount ?? 0) <= 0)
                        .accessibilityIdentifier("extraSaveButton")
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: confirm.armed)
        }
    }

    @MainActor
    private func save() {
        guard let amount, amount > 0 else { return }
        var saved = draft
        saved.amount = NumberField.rounded(amount, places: 2)
        saved.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.kind = draft.resolvedKind
        if country != .israel { saved.pensionable = false }
        model.saveExtra(saved)
        dismiss()
    }
}
