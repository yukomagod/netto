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
    @State private var error: String?
    @State private var suggestion: DocumentSuggestion?
    @State private var selected: Set<SuggestionField> = []

    private let calendar = IsraelCalendar.shared

    init(kind: DocumentKind, job: Binding<JobRules>, tax: Binding<TaxProfile>, settings: Binding<AppSettings>) {
        self.kind = kind
        _job = job
        _tax = tax
        _settings = settings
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
                            Text("Claude читает \(kind.title)… Обычно это 20–60 секунд.")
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
            .navigationTitle(kind == .payslip ? "Из тлуша" : "Из договора")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image]) { result in
                if case let .success(url) = result { loadFile(url) }
            }
            .onChange(of: photo) { _, item in
                Task { await loadPhoto(item) }
            }
        }
    }

    // MARK: - Шаги

    private var sources: some View {
        Section {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Выбрать фото", systemImage: "photo")
            }
            Button {
                showFiles = true
            } label: {
                Label("Выбрать файл (PDF или фото)", systemImage: "doc")
            }
        } header: {
            Text(kind == .payslip ? "Тлуш за любой месяц" : "Договор с работодателем")
        } footer: {
            Text(KeychainStore.load() == nil
                 ? "Сначала добавь ключ Claude в Настройках — без него документ не прочитать."
                 : "Claude прочитает документ, а ты выберешь, что перенести в настройки. Стоит примерно $0.1–0.2.")
        }
    }

    private func privacy(_ payload: DocumentPayload) -> some View {
        Section {
            Text("Документ уйдёт в Claude (компания Anthropic) по твоему ключу, только чтобы его прочитать. Netto больше никуда его не отправляет и копию не хранит.")
            Button("Понятно, отправить") {
                settings.aiPrivacyAccepted = true
                send(payload)
            }
        } header: {
            Text("Перед отправкой")
        }
    }

    @ViewBuilder
    private func results(_ found: DocumentSuggestion) -> some View {
        let fields = found.fields(job: job, tax: tax, calendar: calendar)
        Section {
            if fields.isEmpty {
                Text("Всё, что есть в документе, уже совпадает с твоими настройками.")
            }
            ForEach(fields, id: \.self) { field in
                let row = describe(field, found)
                Toggle(isOn: Binding(
                    get: { selected.contains(field) },
                    set: { on in if on { selected.insert(field) } else { selected.remove(field) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                        Text("\(row.old) → \(row.new)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Нашлось в документе")
        } footer: {
            Text("Перенесётся только отмеченное. Потом всё можно поменять вручную.")
        }
        if !found.notes.isEmpty {
            Section("Заметки Claude") {
                ForEach(found.notes, id: \.self) { Text($0).font(.footnote) }
            }
        }
        Section {
            Button("Применить") {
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

    private func loadFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            error = ClaudeError.unreadable.message
            return
        }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
            choose(.pdf(data))
        } else if let image = UIImage(data: data), let jpeg = ImagePrep.jpeg(image) {
            choose(.jpeg(jpeg))
        } else {
            error = ClaudeError.unreadable.message
        }
    }

    private func choose(_ payload: DocumentPayload) {
        error = nil
        pending = payload
        if settings.aiPrivacyAccepted {
            send(payload)
        }
    }

    private func send(_ payload: DocumentPayload) {
        reading = true
        error = nil
        Task {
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
            return ("Название работы", job.name, found.employer ?? "—")
        case .position:
            return ("Должность", job.position ?? "—", found.position ?? "—")
        case .hourlyRate:
            return ("Ставка в час", Fmt.rate(job.hourlyRate), found.hourlyRate.map { Fmt.rate($0) } ?? "—")
        case .creditPoints:
            return ("Налоговые пункты (נקודות זיכוי)", Fmt.number(tax.creditPoints),
                    found.creditPoints.map { Fmt.number($0) } ?? "—")
        case .pension:
            return ("Пенсия работника", percent(tax.pensionEmployeePercent), percent(found.pensionEmployeePercent))
        case .keren:
            return ("Керен иштальмут", percent(tax.kerenEmployeePercent), percent(found.kerenEmployeePercent))
        case .employmentStart:
            return ("Начало работы", job.employmentStart.map { Fmt.fullDay($0) } ?? "—",
                    found.startDate(calendar: calendar).map { Fmt.fullDay($0) } ?? "—")
        case .travel:
            return ("Проезд", travelText(job.travel), found.travelRule.map(travelText) ?? "—")
        case .overtimeTiers:
            return ("Переработка", tiersText(job.overtimeTiers), found.tiers.map(tiersText) ?? "—")
        case .restPercent:
            return ("Шабат и праздники", percent(job.percents.rest), percent(found.restPercent))
        case .dailyGoal:
            return ("Цель на день", goalText(job.dailyGoal), found.goal.map(goalText) ?? "—")
        }
    }

    private func travelText(_ rule: TravelRule) -> String {
        switch rule {
        case .none: return "нет"
        case let .perWorkDay(value): return "\(Fmt.money(value)) за день"
        case let .perMonth(value): return "\(Fmt.money(value)) за месяц"
        }
    }

    private func tiersText(_ tiers: [OvertimeTier]) -> String {
        tiers.map { "\(Fmt.number($0.percent))% после \(Fmt.hm(minutes: $0.afterMinutes))" }.joined(separator: ", ")
    }

    private func goalText(_ goal: DailyGoal) -> String {
        switch goal {
        case let .hours(minutes): return "\(Fmt.hm(minutes: minutes)) ч"
        case let .money(value): return Fmt.money(value)
        }
    }
}
