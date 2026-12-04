import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import NettoCore

/// «Заполнить из тлуша / договора»: выбрать фото или PDF → Claude читает → выбрать, что перенести в настройки.
struct DocumentImportSheet: View {
    let kind: DocumentKind
    @Binding var job: JobRules
    @Binding var tax: TaxProfile
    @Binding var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var photo: PhotosPickerItem?
    @State private var showFiles = false
    @State private var pending: DocumentPayload?
    @State private var reading = false
    /// Чтение (Claude или на телефоне): закрыли лист — отменяется, чтобы не тратить ключ и не менять закрытый экран.
    @State private var work: Task<Void, Never>?
    @State private var error: String?
    @State private var suggestion: DocumentSuggestion?
    @State private var selected: Set<SuggestionField> = []
    @State private var started = false

    private let initial: DocumentPayload?
    private var calendar: IsraelCalendar { IsraelCalendar.shared }

    init(kind: DocumentKind, job: Binding<JobRules>, tax: Binding<TaxProfile>, settings: Binding<AppSettings>,
         initial: DocumentPayload? = nil) {
        self.kind = kind
        _job = job
        _tax = tax
        _settings = settings
        self.initial = initial
    }

    var body: some View {
        NavigationStack {
            Form {
                if let suggestion {
                    results(suggestion)
                } else if reading {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(L("Claude читает %@… Обычно это 20–60 секунд.", kind.title))
                        }
                    }
                } else if let pending, !settings.aiPrivacyAccepted {
                    privacy(pending)
                } else {
                    sources
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(kind == .payslip ? L("Из тлуша") : L("Из договора"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Закрыть")) { dismiss() } }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
                guard case let .success(url) = result else { return }
                do {
                    let payload = try DocumentLoader.load(from: url)
                    choose(payload)
                } catch {
                    self.error = ((error as? ClaudeError) ?? .unsupportedFile).message
                }
            }
            .onChange(of: photo) { _, item in
                // Сброс выбора после загрузки (чтобы то же фото выбиралось снова) — не новый выбор: не отменять чтение.
                guard let item else { return }
                work?.cancel(); work = Task { await loadPhoto(item) }
            }
            .onAppear {
                guard !started, let initial else { return }
                started = true
                choose(initial)
            }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: - Шаги

    private var sources: some View {
        Section {
            PhotosPicker(selection: $photo, matching: .images) {
                Label(L("Выбрать фото"), systemImage: "photo")
            }
            Button {
                showFiles = true
            } label: {
                Label(L("Выбрать файл (PDF или фото)"), systemImage: "doc")
            }
        } header: {
            Text(kind == .payslip ? L("Тлуш за любой месяц") : L("Договор с работодателем"))
        } footer: {
            Text(KeychainStore.load() == nil
                 ? L("Сначала добавь ключ Claude в Настройках — без него документ не прочитать.")
                 : L("Claude прочитает документ, а ты выберешь, что перенести в настройки. Стоит примерно $0.1–0.2."))
        }
    }

    private func privacy(_ payload: DocumentPayload) -> some View {
        Section {
            Text(L("Документ уйдёт в Claude (компания Anthropic) по твоему ключу, только чтобы его прочитать. Netto больше никуда его не отправляет и копию не хранит."))
            Button(L("Понятно, отправить")) {
                settings.aiPrivacyAccepted = true
                send(payload)
            }
        } header: {
            Text(L("Перед отправкой"))
        }
    }

    @ViewBuilder
    private func results(_ found: DocumentSuggestion) -> some View {
        let fields = found.fields(job: job, tax: tax, calendar: calendar)
        Section {
            if fields.isEmpty {
                Text(L("Всё, что есть в документе, уже совпадает с твоими настройками."))
            }
            ForEach(fields, id: \.self) { field in
                let row = describe(field, found)
                Toggle(isOn: Binding(
                    get: { selected.contains(field) },
                    set: { on in if on { selected.insert(field) } else { selected.remove(field) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                        Text(verbatim: L10n.directionMark + "\(row.old) \(L10n.arrow) \(row.new)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(L("Нашлось в документе"))
        } footer: {
            Text(L("Перенесётся только отмеченное. Потом всё можно поменять вручную."))
        }
        if !found.notes.isEmpty {
            Section(L("Заметки Claude")) {
                ForEach(found.notes, id: \.self) { Text($0).font(.footnote) }
            }
        }
        Section {
            Button(L("Применить")) {
                var newJob = job
                var newTax = tax
                found.apply(selected, job: &newJob, tax: &newTax, calendar: calendar)
                job = newJob
                tax = newTax
                if let minutes = found.goal, selected.contains(.dailyGoal), case let .hours(value) = minutes {
                    settings.lastGoalMinutes = value
                }
                dismiss()
            }
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("applyImportButton")
        }
    }

    // MARK: - Файлы

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let jpeg = ImagePrep.jpeg(image) else {
            error = ClaudeError.unreadable.message
            return
        }
        choose(.jpeg(jpeg))
    }

    private func choose(_ payload: DocumentPayload) {
        error = nil
        pending = payload
        if settings.aiPrivacyAccepted {
            send(payload)
        }
    }

    private func send(_ payload: DocumentPayload) {
        guard !Task.isCancelled else { return }
        reading = true
        error = nil
        work?.cancel()
        work = Task {
            do {
                let found = try await ClaudeClient.read(payload, kind: kind, key: KeychainStore.load())
                suggestion = found
                selected = Set(found.fields(job: job, tax: tax, calendar: calendar))
            } catch let failure as ClaudeError {
                error = failure.message
            } catch {
                self.error = ClaudeError.network.message
            }
            reading = false
            pending = nil
        }
    }

    // MARK: - Подписи «было → станет»

    private func describe(_ field: SuggestionField, _ found: DocumentSuggestion) -> (title: String, old: String, new: String) {
        func percent(_ value: Decimal?) -> String { value.map { "\(Fmt.number($0))%" } ?? "—" }
        switch field {
        case .employer:
            return (L("Название работы"), job.name, found.employer ?? "—")
        case .position:
            return (L("Должность"), job.position ?? "—", found.position ?? "—")
        case .hourlyRate:
            return (L("Ставка в час"), Fmt.rate(job.hourlyRate), found.hourlyRate.map { Fmt.rate($0) } ?? "—")
        case .creditPoints:
            return (L("Налоговые пункты (נקודות זיכוי)"), Fmt.number(tax.creditPoints),
                    found.creditPoints.map { Fmt.number($0) } ?? "—")
        case .pension:
            return (L("Пенсия работника"), percent(tax.pensionEmployeePercent), percent(found.pensionEmployeePercent))
        case .keren:
            return (L("Керен иштальмут"), percent(tax.kerenEmployeePercent), percent(found.kerenEmployeePercent))
        case .employmentStart:
            return (L("Начало работы"), job.employmentStart.map { Fmt.fullDay($0) } ?? "—",
                    found.startDate(calendar: calendar).map { Fmt.fullDay($0) } ?? "—")
        case .travel:
            return (L("Проезд"), travelText(job.travel), found.travelRule.map(travelText) ?? "—")
        case .overtimeTiers:
            return (L("Переработка"), tiersText(job.overtimeTiers), found.tiers.map(tiersText) ?? "—")
        case .restPercent:
            return (L("Шабат и праздники"), percent(job.percents.rest), percent(found.restPercent))
        case .dailyGoal:
            return (L("Цель на день"), goalText(job.dailyGoal), found.goal.map(goalText) ?? "—")
        }
    }

    private func travelText(_ rule: TravelRule) -> String {
        switch rule {
        case .none: return L("нет")
        case let .perWorkDay(value): return L("%@ за день", Fmt.money(value))
        case let .perMonth(value): return L("%@ за месяц", Fmt.money(value))
        case .trips: return L("по поездкам")
        }
    }

    private func tiersText(_ tiers: [OvertimeTier]) -> String {
        tiers.map { L("%@% после %@", Fmt.number($0.percent), Fmt.hm(minutes: $0.afterMinutes)) }.joined(separator: ", ")
    }

    private func goalText(_ goal: DailyGoal) -> String {
        switch goal {
        case let .hours(minutes): return L("%@ ч", Fmt.hm(minutes: minutes))
        case let .money(value): return Fmt.money(value)
        }
    }
}
