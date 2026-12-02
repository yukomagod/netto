import SwiftUI
import UniformTypeIdentifiers
import NettoCore

enum ReportError: Error {
    case cannotCreate
}

/// PDF-отчёт за месяц (A4): шапка, итоги, начисления, удержания, смены. Длинный месяц — на нескольких страницах.
enum MonthReportPDF {
    static let firstPageRows = 14
    static let otherPageRows = 30
    static let pageSize = CGSize(width: 595, height: 842)

    static func pageCount(shiftCount: Int) -> Int {
        guard shiftCount > firstPageRows else { return 1 }
        let rest = shiftCount - firstPageRows
        return 1 + (rest + otherPageRows - 1) / otherPageRows
    }

    @MainActor
    static func make(month: YearMonth, data: AppData, result: MonthResult,
                     calendar: IsraelCalendar = .shared) throws -> URL {
        let range = calendar.monthRange(month)
        let shifts = data.shifts
            .filter { range.contains($0.start) && $0.end != nil }
            .sorted { $0.start < $1.start }
        var chunks: [[Shift]] = [Array(shifts.prefix(firstPageRows))]
        var rest = Array(shifts.dropFirst(firstPageRows))
        while !rest.isEmpty {
            chunks.append(Array(rest.prefix(otherPageRows)))
            rest = Array(rest.dropFirst(otherPageRows))
        }

        let name = String(format: "Netto-%04d-%02d.pdf", month.year, month.month)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ReportError.cannotCreate }
        for (index, chunk) in chunks.enumerated() {
            let page = ReportPage(month: month, data: data, result: result, shifts: chunk, isFirst: index == 0,
                                  pageNumber: index + 1, pageTotal: chunks.count, calendar: calendar)
                .frame(width: pageSize.width, height: pageSize.height)
                .environment(\.colorScheme, .light)
                .environment(\.locale, Fmt.ru)
            let renderer = ImageRenderer(content: page)
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }
}

/// CSV для таблиц (разделитель «;» — так открывает Excel с русской локалью).
enum MonthReportCSV {
    static func text(result: MonthResult) -> String {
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

    static func write(month: YearMonth, result: MonthResult) throws -> URL {
        let name = String(format: "Netto-%04d-%02d.csv", month.year, month.month)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try ("\u{FEFF}" + text(result: result)).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// Файлы для «Поделиться»: создаются в момент отправки.
struct MonthReportFile: Transferable {
    let month: YearMonth
    let data: AppData
    let result: MonthResult

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { report in
            let url = try await MainActor.run {
                try MonthReportPDF.make(month: report.month, data: report.data, result: report.result)
            }
            return SentTransferredFile(url)
        }
    }
}

struct MonthCSVFile: Transferable {
    let month: YearMonth
    let result: MonthResult

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            SentTransferredFile(try MonthReportCSV.write(month: file.month, result: file.result))
        }
    }
}

/// Одна страница отчёта.
private struct ReportPage: View {
    let month: YearMonth
    let data: AppData
    let result: MonthResult
    let shifts: [Shift]
    let isFirst: Bool
    let pageNumber: Int
    let pageTotal: Int
    let calendar: IsraelCalendar

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Netto").font(.system(size: 22, weight: .bold))
                Text("отчёт за \(Fmt.month(month).lowercased())").font(.system(size: 16))
                Spacer()
                Text(([data.job.name, data.job.position].compactMap { $0 } + ["\(Fmt.rate(data.job.hourlyRate))/ч"]).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if isFirst {
                HStack(spacing: 10) {
                    summary("Часы", Fmt.hours(result.paidMinutes))
                    summary("Брутто", Fmt.money(result.gross))
                    summary("Удержано", Fmt.money(result.deductions.total))
                    summary("На руки", Fmt.money(result.net))
                }
                table(title: "Начислено", rows: result.lines.map { line in
                    (line.title, line.minutes.map { Fmt.hours($0) } ?? "", Fmt.money(line.amount))
                } + [("Брутто", "", Fmt.money(result.gross))])
                table(title: "Удержано", rows: [
                    ("Подоходный налог", "", Fmt.money(result.deductions.incomeTax)),
                    ("Битуах Леуми", "", Fmt.money(result.deductions.bituachLeumi)),
                    ("Налог на здоровье", "", Fmt.money(result.deductions.health)),
                    ("Пенсия работника", "", Fmt.money(result.deductions.pensionEmployee)),
                    ("Работодатель: пенсия и выходное пособие", "", Fmt.money(result.employer.pension + result.employer.severance))
                ])
            }
            Text("Смены").font(.system(size: 13, weight: .semibold))
            VStack(spacing: 0) {
                ForEach(shifts) { shift in
                    shiftRow(shift)
                    Divider()
                }
                if shifts.isEmpty {
                    Text("Смен в этом месяце нет.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text("Оценка Netto по правилам и ставкам \(String(result.paramsYear)) года. Источники — раздел «Законы и ставки».")
                Spacer()
                Text("стр. \(pageNumber) из \(pageTotal)")
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
        .padding(36)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: 8))
    }

    private func table(title: String, rows: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold))
            ForEach(rows.indices, id: \.self) { index in
                HStack {
                    Text(rows[index].0)
                    Spacer()
                    Text(rows[index].1).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
                    Text(rows[index].2).frame(width: 90, alignment: .trailing)
                }
                .font(.system(size: 11))
            }
        }
    }

    private func shiftRow(_ shift: Shift) -> some View {
        let end = shift.end ?? shift.start
        let minutes = PaidMinutes.minuteStarts(of: shift, now: end).count
        let amount = ShiftProjection.earned(shift, among: data.shifts, rules: data.job, now: end, calendar: calendar)
        return HStack {
            Text("\(Fmt.weekday(shift.start)) \(Fmt.shortDay(shift.start))").frame(width: 90, alignment: .leading)
            Text("\(Fmt.time(shift.start))–\(Fmt.time(end))").frame(width: 90, alignment: .leading)
            Text(shift.closedBreakMinutes > 0 ? "перерыв \(shift.closedBreakMinutes) мин" : "").foregroundStyle(.secondary)
            Spacer()
            Text(Fmt.hours(minutes)).frame(width: 60, alignment: .trailing)
            Text(Fmt.money(amount)).frame(width: 80, alignment: .trailing)
        }
        .font(.system(size: 10))
        .padding(.vertical, 3)
    }
}
