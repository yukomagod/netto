import SwiftUI
import NettoCore

/// Правка смены. Сумма за смену пересчитывается сразу, при любом изменении, — с учётом других смен недели.
struct ShiftEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool
    private let original: Shift
    @State private var start: Date
    @State private var end: Date?
    @State private var breakMinutes: Int
    @State private var note: String
    @State private var error: String?

    init(shift: Shift, isNew: Bool) {
        self.isNew = isNew
        original = shift
        _start = State(initialValue: shift.start)
        _end = State(initialValue: shift.end)
        _breakMinutes = State(initialValue: shift.closedBreakMinutes)
        _note = State(initialValue: shift.note)
    }

    private var draft: Shift {
        var shift = original
        shift.start = start.flooredToMinute
        shift.end = end?.flooredToMinute
        shift.note = note
        if let end = shift.end, breakMinutes != original.closedBreakMinutes || isNew || shift.source == .manual {
            shift.breaks = Shift.manual(start: shift.start, end: end, breakMinutes: breakMinutes).breaks
        }
        return shift
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(L("Начало"), selection: $start, displayedComponents: [.date, .hourAndMinute])
                    if let end {
                        DatePicker(L("Конец"), selection: endBinding, in: start.addingTimeInterval(60)...,
                                   displayedComponents: [.date, .hourAndMinute])
                            .accessibilityIdentifier("endPicker")
                        HStack(spacing: 10) {
                            Button { shiftEnd(by: -15) } label: { Text(L("−15 мин")).fixedSize() }
                                .accessibilityLabel(L("Конец на 15 минут раньше"))
                                .accessibilityIdentifier("endMinusButton")
                            Button { shiftEnd(by: 15) } label: { Text(L("+15 мин")).fixedSize() }
                                .accessibilityLabel(L("Конец на 15 минут позже"))
                                .accessibilityIdentifier("endPlusButton")
                            Spacer(minLength: 8)
                            Text(L("длина %@ ч", Fmt.hm(seconds: Int(end.timeIntervalSince(start)))))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    } else {
                        LabeledContent(L("Конец"), value: L("идёт сейчас"))
                    }
                    Stepper(L("Перерыв: %@ мин", breakMinutes),
                            onIncrement: { breakMinutes = StepGrid.up(breakMinutes, step: 15, range: 0...240) },
                            onDecrement: { breakMinutes = StepGrid.down(breakMinutes, step: 15, range: 0...240) })
                        .disabled(end == nil)
                    TextField(L("Заметка"), text: $note)
                }
                Section(L("Как посчитается")) {
                    let preview = self.preview
                    ForEach(preview.lines) { line in
                        HStack {
                            Circle().fill(line.color).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line.title).font(.subheadline)
                                if let detail = line.detail {
                                    Text(detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(Fmt.money(line.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    HStack {
                        Text(L("Итого за смену")).font(.headline)
                        Spacer()
                        Text(Fmt.money(preview.total))
                            .font(.title3.bold())
                            .monospacedDigit()
                            .accessibilityIdentifier("shiftTotal")
                    }
                    .listRowSeparator(.hidden, edges: .top)
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if !isNew {
                    Section {
                        Button(L("Удалить смену"), role: .destructive) {
                            model.delete(original.id)
                            LiveActivityController.shared.syncSoon(model: model)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? L("Новая смена") : L("Смена"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: start) { old, new in moveEnd(from: old, to: new) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Отмена")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Готово")) { save() } }
            }
        }
    }

    private var endBinding: Binding<Date> {
        Binding(get: { end ?? start }, set: { end = max($0, start.addingTimeInterval(60)) })
    }

    /// Перенесли начало на другой день — конец переезжает на столько же дней (смена задним числом).
    /// Начало оказалось позже конца — конец сдвигается, длина смены сохраняется.
    private func moveEnd(from old: Date, to new: Date) {
        guard let current = end else { return }
        let cal = model.calendar.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: old), to: cal.startOfDay(for: new)).day ?? 0
        var moved = days == 0 ? current : (cal.date(byAdding: .day, value: days, to: current) ?? current)
        if moved < new.addingTimeInterval(60) {
            moved = new.addingTimeInterval(max(current.timeIntervalSince(old), 60))
        }
        if moved != current {
            end = moved
        }
    }

    private func shiftEnd(by minutes: Int) {
        guard let current = end else { return }
        let next = current.addingTimeInterval(Double(minutes) * 60)
        end = max(next, start.addingTimeInterval(60))
    }

    private struct PreviewLine: Identifiable {
        let id: String
        let title: String
        let detail: String?
        let amount: Decimal
        let color: Color
    }

    private var preview: (lines: [PreviewLine], total: Decimal) {
        let rules = model.data.job
        let shift = draft
        let status = ShiftProjection.status(shift, among: model.data.shifts, rules: rules, now: shift.end ?? Date(),
                                            calendar: model.calendar)
        var lines: [PreviewLine] = []
        for category in PayCategory.allCases {
            guard let amount = status.amounts[category], let percent = DaySplitter.percent(category, rules: rules) else { continue }
            let minutes = status.minutes[category] ?? 0
            lines.append(PreviewLine(id: category.rawValue,
                                     title: CoreText.payTitle(category, percent: percent, weekend: rules.restWindow == .weekend),
                                     detail: minutes > 0 ? "\(Fmt.hours(minutes)) × \(Fmt.number(percent))%" : nil,
                                     amount: amount, color: Palette.color(category)))
        }
        if case let .perWorkDay(perDay) = rules.travel, !lines.isEmpty {
            lines.append(PreviewLine(id: "travel", title: L("Проезд за день"), detail: nil, amount: perDay, color: Palette.travel))
        }
        return (lines, lines.reduce(Decimal(0)) { $0 + $1.amount })
    }

    private func save() {
        do {
            try model.save(draft)
            LiveActivityController.shared.syncSoon(model: model)
            dismiss()
        } catch let ShiftError.overlaps(id) {
            let other = model.data.shifts.first { $0.id == id }
            let when = other.map { " (\(Fmt.shortDay($0.start)), \(Fmt.time($0.start))–\($0.end.map(Fmt.time) ?? L("сейчас")))" } ?? ""
            error = L("Эта смена пересекается с другой%@. Поправь время.", when)
        } catch ShiftError.endBeforeStart {
            error = L("Конец смены раньше начала.")
        } catch {
            self.error = L("Не получилось сохранить.")
        }
    }
}
