import SwiftUI
import NettoCore

/// Правка смены. Сумма за смену пересчитывается сразу, при любом изменении.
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
        shift.start = start
        shift.end = end
        shift.note = note
        if let end, breakMinutes != original.closedBreakMinutes || isNew || shift.source == .manual {
            shift.breaks = Shift.manual(start: start, end: end, breakMinutes: breakMinutes).breaks
        }
        return shift
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Начало", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    HStack {
                        Text("Конец")
                        Spacer()
                        if let end {
                            Button { shiftEnd(by: -15) } label: { Image(systemName: "minus.circle.fill") }
                                .buttonStyle(.borderless)
                                .font(.title3)
                                .accessibilityLabel("Конец на 15 минут раньше")
                                .accessibilityIdentifier("endMinusButton")
                            Text(Fmt.time(end) + (model.calendar.workDay(of: end) != model.calendar.workDay(of: start) ? " +1" : ""))
                                .font(.body.weight(.semibold).monospacedDigit())
                                .frame(minWidth: 70)
                            Button { shiftEnd(by: 15) } label: { Image(systemName: "plus.circle.fill") }
                                .buttonStyle(.borderless)
                                .font(.title3)
                                .accessibilityLabel("Конец на 15 минут позже")
                                .accessibilityIdentifier("endPlusButton")
                        } else {
                            Text("идёт сейчас").foregroundStyle(.secondary)
                        }
                    }
                    Stepper("Перерыв: \(breakMinutes) мин", value: $breakMinutes, in: 0...240, step: 15)
                        .disabled(end == nil)
                    TextField("Заметка", text: $note)
                }
                Section("Как посчитается") {
                    let preview = self.preview
                    ForEach(preview.lines, id: \.title) { line in
                        HStack {
                            Circle().fill(line.color).frame(width: 8, height: 8)
                            Text(line.title).font(.subheadline)
                            Spacer()
                            Text(Fmt.money(line.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    HStack {
                        Text("Итого за смену").font(.headline)
                        Spacer()
                        Text(Fmt.money(preview.total))
                            .font(.title3.bold())
                            .monospacedDigit()
                            .accessibilityIdentifier("shiftTotal")
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if !isNew {
                    Section {
                        Button("Удалить смену", role: .destructive) {
                            model.delete(original.id)
                            LiveActivityController.shared.sync(model: model)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Новая смена" : "Смена")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { save() } }
            }
        }
    }

    private func shiftEnd(by minutes: Int) {
        guard let current = end else { return }
        let next = current.addingTimeInterval(Double(minutes) * 60)
        end = max(next, start.addingTimeInterval(60))
    }

    private struct PreviewLine {
        let title: String
        let amount: Decimal
        let color: Color
    }

    private var preview: (lines: [PreviewLine], total: Decimal) {
        let rules = model.data.job
        let now = Date()
        let shift = draft
        let split = DaySplitter.split([shift], rules: rules, now: shift.end ?? now, calendar: model.calendar).first
        var lines: [PreviewLine] = []
        for category in PayCategory.allCases {
            guard let minutes = split?.minutes[category], minutes > 0,
                  let percent = DaySplitter.percent(category, rules: rules) else { continue }
            let amount = Money.amount(minutes: minutes, rate: rules.hourlyRate, percent: percent)
            lines.append(PreviewLine(title: "\(Fmt.hours(minutes)) × \(Fmt.number(percent))%", amount: amount,
                                     color: Palette.color(category)))
        }
        if case let .perWorkDay(perDay) = rules.travel, !lines.isEmpty {
            lines.append(PreviewLine(title: "Проезд за день", amount: perDay, color: Palette.travel))
        }
        return (lines, lines.reduce(Decimal(0)) { $0 + $1.amount })
    }

    private func save() {
        do {
            try model.save(draft)
            LiveActivityController.shared.sync(model: model)
            dismiss()
        } catch ShiftError.overlaps {
            error = "Эта смена пересекается с другой. Поправь время."
        } catch ShiftError.endBeforeStart {
            error = "Конец смены раньше начала."
        } catch {
            self.error = "Не получилось сохранить."
        }
    }
}
