import SwiftUI
import UniformTypeIdentifiers
import NettoCore

enum ReportError: Error {
    case cannotCreate
}

/// PDF-отчёт за месяц (A4): шапка, итоги, начисления, удержания, смены. Длинный месяц — на нескольких страницах.
enum MonthReportPDF {
    /// Смен на первой странице: над ними итоги, начисления, удержания и взносы работодателя.
    static let firstPageRows = 13
    static let otherPageRows = 30
    static let pageSize = CGSize(width: 595, height: 842)

    static func pageCount(shiftCount: Int) -> Int {
        guard shiftCount > firstPageRows else { return 1 }
        let rest = shiftCount - firstPageRows
        return 1 + (rest + otherPageRows - 1) / otherPageRows
    }

    /// `now` — момент, на который посчитан `result`: идущая смена в таблице — до него, как в итогах.
    @MainActor
    static func make(month: YearMonth, data: AppData, result: MonthResult, now: Date,
                     calendar: IsraelCalendar = .shared) throws -> URL {
        let range = calendar.monthRange(month)
        let shifts = MonthCalculator.shifts(in: month, data: data, calendar: calendar)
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
        // Поездки месяца — своими страницами после смен.
        let paysTrips = result.lines.contains { $0.id == "trips" }
        let trips = paysTrips ? data.trips.filter { range.contains($0.start) }.sorted { $0.start < $1.start } : []
        let tripRows = 28
        let tripChunks = stride(from: 0, to: trips.count, by: tripRows).map {
            Array(trips[$0..<min($0 + tripRows, trips.count)])
        }
        let pageTotal = chunks.count + tripChunks.count
        func addPage<Page: View>(_ page: Page) {
            let renderer = ImageRenderer(content: page
                .frame(width: pageSize.width, height: pageSize.height)
                .environment(\.colorScheme, .light)
                .environment(\.locale, Fmt.locale)
                .environment(\.layoutDirection, L10n.layoutDirection))
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        for (index, chunk) in chunks.enumerated() {
            addPage(ReportPage(month: month, data: data, result: result, shifts: chunk, now: now, isFirst: index == 0,
                               pageNumber: index + 1, pageTotal: pageTotal, calendar: calendar))
        }
        for (index, chunk) in tripChunks.enumerated() {
            addPage(ReportTripsPage(month: month, data: data, trips: chunk,
                                    pageNumber: chunks.count + index + 1, pageTotal: pageTotal, calendar: calendar))
        }
        pdf.closePDF()
        return url
    }
}

/// CSV для таблиц (разделитель «;» — так открывает Excel с русской локалью).
enum MonthReportCSV {
    /// `trips` — все поездки; в таблицу идут поездки месяца отчёта.
    static func text(result: MonthResult, trips: [Trip] = [], settings: TripSettings = TripSettings(),
                     shifts: [Shift] = [], calendar: IsraelCalendar = .shared) -> String {
        var lines = [L("Строка;Часы;Ставка;Процент;Сумма")]
        for line in result.lines {
            let hours = line.minutes.map { Fmt.plainNumber(Decimal($0) / 60) } ?? ""
            let rate = line.rate.map { Fmt.plainNumber($0) } ?? ""
            let percent = line.percent.map { Fmt.plainNumber($0) } ?? ""
            lines.append("\(field(line.localizedTitle));\(hours);\(rate);\(percent);\(Fmt.plainNumber(line.amount))")
        }
        lines.append(L("Брутто;;;;%@", Fmt.plainNumber(result.gross)))
        for tax in result.taxLines {
            lines.append("\(field(tax.localizedTitle));;;;\(Fmt.plainNumber(tax.amount))")
        }
        lines.append(L("На руки;;;;%@", Fmt.plainNumber(result.net)))
        if let average = ShiftAverage.of(shifts, in: result.month, calendar: calendar).averageSeconds {
            lines.append(L("Средняя смена") + ";" + Fmt.hm(seconds: average))
        }
        let range = calendar.monthRange(result.month)
        let monthTrips = trips.filter { range.contains($0.start) }.sorted { $0.start < $1.start }
        if !monthTrips.isEmpty, result.lines.contains(where: { $0.id == "trips" }) {
            lines.append("")
            lines.append(L("Поездка;Место;Км;Время;Сумма;Формула"))
            for trip in monthTrips {
                let price = TripPay.price(of: trip, settings: settings)
                lines.append([Fmt.shortDay(trip.start), TripText.title(trip, price: price),
                              Fmt.plainNumber(Decimal(trip.paidMeters(settings.distanceMode) / 1000), fraction: 1), Fmt.hm(seconds: Int(trip.seconds)),
                              Fmt.plainNumber(price.amount), TripText.formula(price)]
                    .map(field).joined(separator: ";"))
            }
        }
        return lines.joined(separator: "\n")
    }

    static func write(month: YearMonth, result: MonthResult, trips: [Trip] = [],
                      settings: TripSettings = TripSettings(), shifts: [Shift] = []) throws -> URL {
        let name = String(format: "Netto-%04d-%02d.csv", month.year, month.month)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try ("\u{FEFF}" + text(result: result, trips: trips, settings: settings, shifts: shifts)).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Поле таблицы: с «;», кавычками или переносом — в кавычках.
    private static func field(_ value: String) -> String {
        guard value.contains(";") || value.contains("\"") || value.contains("\n") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Файлы для «Поделиться»: создаются в момент отправки.
struct MonthReportFile: Transferable {
    let month: YearMonth
    let data: AppData
    let result: MonthResult
    /// Момент, на который посчитан `result`.
    var now = Date()

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { report in
            let url = try await MainActor.run {
                try MonthReportPDF.make(month: report.month, data: report.data, result: report.result, now: report.now)
            }
            return SentTransferredFile(url)
        }
    }
}

struct MonthCSVFile: Transferable {
    let month: YearMonth
    let result: MonthResult
    var trips: [Trip] = []
    var tripSettings = TripSettings()
    var shifts: [Shift] = []

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            SentTransferredFile(try MonthReportCSV.write(month: file.month, result: file.result,
                                                         trips: file.trips, settings: file.tripSettings, shifts: file.shifts))
        }
    }
}

/// Одна страница отчёта.
private struct ReportPage: View {
    let month: YearMonth
    let data: AppData
    let result: MonthResult
    let shifts: [Shift]
    /// Идущая смена в таблице — до этого момента.
    let now: Date
    let isFirst: Bool
    let pageNumber: Int
    let pageTotal: Int
    let calendar: IsraelCalendar

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Netto").font(.system(size: 22, weight: .bold))
                Text(L("отчёт за %@", Fmt.month(month).lowercased())).font(.system(size: 16))
                Spacer()
                Text(([data.job.displayName, data.job.position].compactMap { $0 } + [L("%@/ч", Fmt.rate(data.job.hourlyRate))]).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if isFirst {
                HStack(spacing: 10) {
                    summary(L("Часы"), Fmt.hours(result.paidMinutes))
                    summary(L("Брутто"), Fmt.money(result.gross))
                    summary(L("Удержано"), Fmt.money(result.gross - result.net))
                    summary(L("На руки"), Fmt.money(result.net))
                    if let average = ShiftAverage.of(data.shifts, in: month, calendar: calendar).averageSeconds {
                        summary(L("Средняя смена"), Fmt.hm(seconds: average))
                    }
                }
                table(title: L("Начислено"), rows: result.lines.map { line in
                    (line.localizedTitle, line.minutes.map { Fmt.hours($0) } ?? "", Fmt.money(line.amount))
                } + [(L("Брутто"), "", Fmt.money(result.gross))])
                table(title: L("Удержано"), rows: result.taxLines.map { ($0.localizedTitle, "", Fmt.money($0.amount)) })
                // Взносы работодателя — сверху зарплаты, не из неё: отдельно, как в «Зарплате».
                if !result.employerLines.isEmpty {
                    table(title: L("Работодатель дополнительно"),
                          rows: result.employerLines.map { ($0.localizedTitle, "", Fmt.money($0.amount)) })
                }
            }
            Text(L("Смены")).font(.system(size: 13, weight: .semibold))
            VStack(spacing: 0) {
                ForEach(shifts) { shift in
                    shiftRow(shift)
                    Divider()
                }
                if shifts.isEmpty {
                    Text(L("Смен в этом месяце нет.")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text("Netto by yukoma · " + L("Оценка Netto по правилам и ставкам %@ года. Источники — раздел «Законы и ставки».", String(result.paramsYear)))
                Spacer()
                Text(L("стр. %@ из %@", pageNumber, pageTotal))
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
        let end = shift.end ?? max(now, shift.start)
        let minutes = PaidMinutes.minuteStarts(of: shift, now: end).count
        let amount = ShiftProjection.earned(shift, among: data.shifts, rules: data.job, now: end, calendar: calendar)
        return HStack {
            Text("\(Fmt.weekday(shift.start)) \(Fmt.shortDay(shift.start))").frame(width: 90, alignment: .leading)
            Text("\(Fmt.time(shift.start))–\(Fmt.time(end))").frame(width: 90, alignment: .leading)
            Text(shift.end == nil ? L("идёт сейчас")
                 : shift.closedBreakMinutes > 0 ? L("перерыв %@ мин", shift.closedBreakMinutes) : "")
                .foregroundStyle(.secondary)
            Spacer()
            Text(Fmt.hours(minutes)).frame(width: 60, alignment: .trailing)
            Text(Fmt.money(amount)).frame(width: 80, alignment: .trailing)
        }
        .font(.system(size: 10))
        .padding(.vertical, 3)
    }
}

/// Страница отчёта с поездками месяца: дата, место, км, время, почему столько и сумма.
struct ReportTripsPage: View {
    let month: YearMonth
    let data: AppData
    let trips: [Trip]
    let pageNumber: Int
    let pageTotal: Int
    let calendar: IsraelCalendar

    var body: some View {
        let total = TripPay.total(data.trips, in: calendar.monthRange(month), settings: data.tripSettings)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Netto").font(.system(size: 22, weight: .bold))
                Text(L("поездки за %@", Fmt.month(month).lowercased())).font(.system(size: 16))
                Spacer()
                Text(L("Поездок: %@ · %@", total.count, Fmt.money(total.amount)))
                    .font(.system(size: 11, weight: .semibold))
            }
            VStack(spacing: 0) {
                ForEach(trips) { trip in
                    let price = TripPay.price(of: trip, settings: data.tripSettings)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Fmt.shortDay(trip.start)).frame(width: 64, alignment: .leading)
                        Text(TripText.title(trip, price: price)).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Fmt.km(trip.paidMeters(data.tripSettings.distanceMode))).frame(width: 58, alignment: .trailing)
                        Text(Fmt.hm(seconds: Int(trip.seconds))).frame(width: 40, alignment: .trailing)
                        Text(TripText.formula(price)).frame(width: 150, alignment: .trailing)
                        Text(Fmt.money(price.amount)).frame(width: 64, alignment: .trailing)
                    }
                    .font(.system(size: 10))
                    .padding(.vertical, 4)
                    Divider()
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text("Netto by yukoma")
                Spacer()
                Text(L("стр. %@ из %@", pageNumber, pageTotal))
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
        .padding(36)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }
}
