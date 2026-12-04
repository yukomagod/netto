import PhotosUI
import SwiftUI
import NettoCore

/// «Проверить тлуш»: строки тлуша против расчёта Netto за тот же месяц. Тлуш читает Claude по ключу; без ключа —
/// или чтобы поправить прочитанное — цифры вписывают руками.
struct PayslipCheckSheet: View {
    private typealias Field = PayslipDifference.Field

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var month: YearMonth
    /// Месяц по умолчанию — к нему возвращает «Другой тлуш».
    private let defaultMonth: YearMonth
    @State private var figures = PayslipFigures()
    @State private var step = Step.source
    /// Чтение (Claude или на телефоне): закрыли лист — отменяется, чтобы не тратить ключ и не менять закрытый экран.
    @State private var work: Task<Void, Never>?
    @State private var readByClaude = false
    @State private var photo: PhotosPickerItem?
    @State private var showFiles = false
    @State private var pending: DocumentPayload?
    @State private var error: String?

    private enum Step { case source, reading, privacy, entry, result }

    private struct Group {
        let title: String
        let fields: [Field]
    }

    /// Строки для ручного ввода — группами, как в тлуше. Названия — на языке приложения в эту минуту.
    private static var groups: [Group] {
        [Group(title: L("Ставка и часы"), fields: [.hourlyRate, .hours100, .hours125, .hours150, .hoursRest]),
         Group(title: L("Начисления"), fields: [.travel, .vacationPay, .sickPay, .holidayPay, .gross]),
         Group(title: L("Удержания"), fields: [.incomeTax, .bituachLeumi, .health, .pension]),
         Group(title: L("На руки"), fields: [.net])]
    }

    init(month: YearMonth) {
        defaultMonth = month
        _month = State(initialValue: month)
    }

    private var hasKey: Bool { KeychainStore.load() != nil }

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case .source:
                    monthPicker
                    sources
                case .reading:
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(L("Читаю тлуш…"))
                        }
                    }
                case .privacy:
                    privacy
                case .entry:
                    monthPicker
                    entry
                case .result:
                    monthPicker
                    results
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(L("Проверка тлуша"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Закрыть")) { dismiss() } }
                if step == .entry {
                    // Наверху, а не под полями: клавиатура цифр её не закрывает.
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Сверить")) {
                            error = nil
                            step = .result
                        }
                        .disabled(Field.allCases.allSatisfy { figures[keyPath: $0.figure] == nil })
                        .accessibilityIdentifier("payslipCompare")
                    }
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
                guard case let .success(url) = result else { return }
                do {
                    choose(try DocumentLoader.load(from: url))
                } catch {
                    self.error = ((error as? ClaudeError) ?? .unsupportedFile).message
                }
            }
            .onChange(of: photo) { _, item in
                // Сброс выбора после загрузки (чтобы то же фото выбиралось снова) — не новый выбор: не отменять чтение.
                guard let item else { return }
                work?.cancel(); work = Task { await loadPhoto(item) }
            }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: - Шаги

    private var monthPicker: some View {
        Section {
            Picker(L("Месяц"), selection: $month) {
                ForEach(months, id: \.self) { Text(Fmt.month($0)).tag($0) }
            }
        } footer: {
            Text(L("Netto сверит тлуш со своим расчётом за этот месяц."))
        }
    }

    /// Последние два года, новые сверху; месяц тлуша, если он старше, — тоже.
    private var months: [YearMonth] {
        let now = model.calendar.yearMonth(Date())
        var list = (0..<24).map { now.adding(months: -$0) }
        if !list.contains(month) {
            list.append(month)
            list.sort(by: >)
        }
        return list
    }

    private var sources: some View {
        Section {
            if hasKey {
                Button { showFiles = true } label: {
                    Label(L("Файл тлуша: PDF или фото"), systemImage: "doc")
                }
                .accessibilityIdentifier("payslipFile")
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(L("Фото тлуша"), systemImage: "photo")
                }
            }
            Button {
                figures = PayslipFigures()
                readByClaude = false
                error = nil
                step = .entry
            } label: {
                Label(L("Вписать цифры вручную"), systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("payslipManual")
        } header: {
            Text(L("Тлуш"))
        } footer: {
            Text(hasKey
                 ? L("Claude прочитает строки тлуша по твоему ключу (примерно $0.1), а сверит их Netto.")
                 : L("Впиши строки тлуша, которые хочешь проверить. С ключом Claude в Настройках Netto прочитает тлуш сам."))
        }
    }

    private var privacy: some View {
        Section {
            Text(L("Документ уйдёт в Claude (компания Anthropic) по твоему ключу, только чтобы его прочитать. Netto больше никуда его не отправляет и копию не хранит."))
            Button(L("Понятно, отправить")) {
                var settings = model.data.settings
                settings.aiPrivacyAccepted = true
                model.update(settings: settings)
                if let pending { send(pending) }
            }
            Button(L("Отмена"), role: .cancel) {
                pending = nil
                step = .source
            }
        } header: {
            Text(L("Перед отправкой"))
        }
    }

    @ViewBuilder
    private var entry: some View {
        ForEach(Self.groups, id: \.title) { group in
            Section {
                ForEach(group.fields, id: \.self) { field in
                    HStack {
                        Text(field.title)
                        Spacer()
                        NumberField("—", value: $figures[dynamicMember: field.figure])
                            .frame(maxWidth: 130)
                            .accessibilityIdentifier("payslip-\(field.rawValue)")
                    }
                }
            } header: {
                Text(group.title)
            } footer: {
                if group.fields == [.net] {
                    Text(L("Впиши только строки, которые есть в тлуше: пустые Netto не сверяет. Часы — десятичными: 8:30 — это 8,5."))
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let result = model.month(month)
        let rows = PayslipCheck.compare(figures, with: result, rules: model.data.job)
        Section {
            if result.gross == 0 {
                Text(L("В Netto нет смен за этот месяц — сверять не с чем. Проверь, что выбран месяц тлуша."))
                    .foregroundStyle(.orange)
            } else if rows.contains(where: \.againstWorker) {
                Text(L("Есть строки не в твою пользу — они отмечены оранжевым. Покажи их работодателю вместе с расчётом Netto."))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("payslipAgainst")
            } else if rows.allSatisfy(\.matches) {
                Label(L("Тлуш совпадает с расчётом Netto."), systemImage: "checkmark.seal")
                    .foregroundStyle(Palette.positive)
            } else {
                Text(L("Есть расхождения, но не в убыток тебе."))
            }
        } header: {
            Text(L("Итог"))
        } footer: {
            Text(readByClaude ? L("Тлуш прочитал Claude — сверь цифры с тлушем.") : L("Цифры вписаны вручную."))
        }
        Section {
            ForEach(rows) { row($0) }
        } header: {
            Text(L("Тлуш и Netto"))
        } footer: {
            Text(L("Netto считает по твоим сменам и настройкам: если смена или ставка записаны не так, расхождение будет и здесь."))
        }
        if !figures.notes.isEmpty {
            Section {
                ForEach(figures.notes, id: \.self) { Text($0) }
            } header: {
                Text(L("Заметки Claude"))
            }
        }
        Section {
            Button(L("Поправить цифры")) { step = .entry }
            Button(L("Другой тлуш")) {
                figures = PayslipFigures()
                month = defaultMonth
                readByClaude = false
                error = nil
                step = .source
            }
        }
    }

    private func row(_ row: PayslipDifference) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.field.title)
                Spacer()
                Image(systemName: row.matches ? "checkmark" : "exclamationmark.triangle")
                    .foregroundStyle(row.matches ? Palette.positive : row.againstWorker ? Color.orange : Color.secondary)
            }
            Text(detail(row))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(row.againstWorker ? Color.orange : Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ row: PayslipDifference) -> String {
        let values = L("в тлуше %@ · в Netto %@", row.field.text(row.payslip), row.field.text(row.netto))
        guard !row.matches else { return values }
        var difference = signed(row.delta, row.field.text(row.delta))
        if let money = row.money(rules: model.data.job) {
            difference += " ≈ " + signed(money, Fmt.money(money))
        }
        return values + " · " + L("разница %@", difference)
    }

    /// «+2,2 ч», «−137,50 ₪»: у прибавки — плюс, минус даёт само число.
    private func signed(_ value: Decimal, _ text: String) -> String {
        value > 0 ? "+" + text : text
    }

    // MARK: - Чтение

    private func choose(_ payload: DocumentPayload) {
        error = nil
        pending = payload
        if model.data.settings.aiPrivacyAccepted {
            send(payload)
        } else {
            step = .privacy
        }
    }

    private func send(_ payload: DocumentPayload) {
        guard !Task.isCancelled else { return }
        step = .reading
        error = nil
        work?.cancel()
        work = Task {
            do {
                let found = try await ClaudeClient.readPayslip(payload, key: KeychainStore.load())
                if Field.allCases.allSatisfy({ found[keyPath: $0.figure] == nil }) {
                    error = ClaudeError.unreadable.message
                    step = .source
                } else {
                    figures = found
                    readByClaude = true
                    if let read = found.yearMonth { month = read }
                    step = .result
                }
            } catch let failure as ClaudeError {
                error = failure.message
                step = .source
            } catch {
                self.error = ClaudeError.network.message
                step = .source
            }
            pending = nil
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        photo = nil
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let jpeg = ImagePrep.jpeg(image) else {
            error = ClaudeError.unreadable.message
            return
        }
        choose(.jpeg(jpeg))
    }
}

extension PayslipDifference.Field {
    /// Название строки — как в расчёте Netto.
    var title: String {
        switch self {
        case .hourlyRate: return L("Ставка в час")
        case .hours100: return L("Обычные часы")
        case .hours125: return L("Переработка %@%", Fmt.number(125))
        case .hours150: return L("Переработка %@%", Fmt.number(150))
        case .hoursRest: return L("Шабат и праздники")
        case .travel: return L("Проезд")
        case .vacationPay: return L("Отпуск")
        case .sickPay: return L("Больничный")
        case .holidayPay: return L("Праздничные")
        case .gross: return L("Брутто")
        case .incomeTax: return L("Подоходный налог")
        case .bituachLeumi: return L("Битуах Леуми")
        case .health: return L("Налог на здоровье")
        case .pension: return L("Пенсия работника")
        case .net: return L("На руки")
        }
    }

    /// Число строки: ставка, часы или деньги.
    func text(_ value: Decimal) -> String {
        switch self {
        case .hourlyRate: return Fmt.rate(value)
        case .hours100, .hours125, .hours150, .hoursRest: return Fmt.number(value) + L(" ч")
        default: return Fmt.money(value)
        }
    }
}
