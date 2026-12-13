import MapKit
import SwiftUI
import UIKit
import NettoCore

extension Fmt {
    /// «12,4 км».
    static func km(_ meters: Double) -> String {
        L("%@ км", number(Decimal(meters / 1000), fraction: 1))
    }
}

extension String {
    var tripTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Название и пояснение суммы поездки на языке приложения.
enum TripText {
    static func title(_ trip: Trip, price: TripPrice) -> String {
        switch price.kind {
        case .toHome: return L("Дорога домой")
        case .fixed: return price.formula
        case .perKm, .noRate: return trip.placeName ?? L("По км")
        }
    }

    /// Км поездки для строки: «54,3 км от дома» или путь по GPS.
    static func distance(_ trip: Trip, settings: TripSettings) -> String {
        if settings.distanceMode == .fromHome, let home = trip.homeMeters {
            return L("%@ от дома", Fmt.km(home))
        }
        return Fmt.km(trip.meters)
    }

    static func formula(_ price: TripPrice) -> String {
        switch price.kind {
        case .toHome: return L("не оплачивается")
        case .fixed: return L("цена места")
        case .noRate: return L("впиши ставку за км в настройках поездок")
        case .perKm: return "\(CoreText.number(price.formula).leftToRightIsolated) = \(Fmt.money(price.amount))"
        }
    }
}

/// Карточка «Поездка» на экране «Сегодня».
struct TripCard: View {
    private let tracker = TripTracker.shared

    var body: some View {
        NavigationLink {
            TripsView()
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "car.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Поездка")).font(.headline)
                        if tracker.state == .running {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(L("Идёт: %@ · %@",
                                       tracker.countsFromHome ? L("%@ от дома", Fmt.km(tracker.shownMeters)) : Fmt.km(tracker.meters),
                                       Fmt.hms(seconds: Int(context.date.timeIntervalSince(tracker.start ?? context.date)))))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text(L("Старт, прикидка по адресу и поездки месяца"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tripCard")
    }
}

/// «Поездка»: GPS-поездка сейчас, прикидка по адресу и поездки месяца.
struct TripsView: View {
    @Environment(AppModel.self) private var model
    private let tracker = TripTracker.shared
    @State private var finishedID: UUID?
    /// Старт, «Закончить», «Отменить без записи», «Поехать» — подтверждаются вторым нажатием на ту же кнопку.
    @State private var confirm = ConfirmState()
    @State private var editing: Trip?
    /// «+»: поездка, которую забыл записать.
    @State private var adding = false
    /// Смахнули «Удалить» у поездки — сначала вопрос.
    @State private var deletingTrip: Trip?
    @State private var destination = ""
    @State private var estimate: Estimate?
    @State private var estimateError: String?
    @State private var estimating = false
    @State private var search = PlaceSearch()
    @Environment(\.openURL) private var openURL
    /// Месяц в списке поездок; nil — текущий.
    @State private var shownMonth: YearMonth?

    struct Estimate: Equatable {
        var title: String
        /// Куда ехать — для кнопки «Поехать» (у места без адреса на карте точки нет).
        var point: GeoPoint?
        /// Адрес, который нашли Apple Карты (может быть на иврите), — мелко под тем, что вписал человек.
        var found: String?
        var meters: Double?
        var seconds: Double?
        var price: TripPrice
    }

    private var settings: TripSettings { model.data.tripSettings }
    private var currentMonth: YearMonth { model.calendar.yearMonth(Date()) }
    private var listMonth: YearMonth { shownMonth ?? currentMonth }

    var body: some View {
        List {
            liveSection
            estimateSection
            monthSection
        }
        .navigationTitle(L("Поездка"))
        // На списке, а не на секции месяца: диалог на секции iOS показывает ненадёжно.
        .confirmationDialog(L("Удалить поездку?"), isPresented: Binding(get: { deletingTrip != nil },
                                                                       set: { if !$0 { deletingTrip = nil } }),
                            titleVisibility: .visible, presenting: deletingTrip) { trip in
            Button(L("Удалить"), role: .destructive) { model.deleteTrip(trip.id) }
            Button(L("Отмена"), role: .cancel) {}
        } message: { trip in
            Text(verbatim: Fmt.day(trip.start) + ", " + Fmt.time(trip.start))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L("Добавить пропущенную поездку"))
                    .accessibilityIdentifier("addTripButton")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    TripSettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(L("Настройки поездок"))
                .accessibilityIdentifier("tripSettingsButton")
            }
        }
        .sheet(item: $editing) { trip in
            TripEditSheet(trip: trip)
        }
        .sheet(isPresented: $adding) {
            TripEditSheet(trip: Trip.missed(now: Date()), isNew: true)
        }
        .onAppear {
            tracker.resumeIfNeeded()
            Task {
                await tracker.refinePending()
                await tracker.fillMissingCityNames()
            }
        }
    }

    // MARK: - Сейчас

    /// «Сейчас»: всё в одной карточке — без линий между цифрами и кнопками.
    private var liveSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                switch tracker.state {
                case .running:
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let price = TripPay.price(km: Decimal(tracker.shownMeters) / 1000, place: nil, toHome: false, settings: settings)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top) {
                                stat(tracker.countsFromHome ? L("От дома") : L("Проехал"), Fmt.km(tracker.shownMeters))
                                stat(L("Время"), Fmt.hms(seconds: Int(context.date.timeIntervalSince(tracker.start ?? context.date))))
                                stat(L("По км"), Fmt.money(price.amount))
                            }
                            Text(liveHint(price))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if tracker.countsFromHome {
                                Text(L("Проехал по GPS: %@", Fmt.km(tracker.meters)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if tracker.preciseLocationOff {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("Точная геопозиция выключена — км не считаются."))
                                .font(.footnote)
                                .foregroundStyle(.orange)
                            Button(L("Точная — на эту поездку")) { tracker.requestPrecise() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    if tracker.startedAwayFromHome && !tracker.countsFromHome {
                        Text(L("Старт не из дома: км считаются от места старта."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        guard confirm.confirm("finish") else { return }
                        finishedID = tracker.finish()?.id
                    } label: {
                        ButtonLabel(confirm.isArmed("finish") ? L("Точно закончить поездку?") : L("Закончить поездку"),
                                    systemImage: "flag.checkered")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(confirm.isArmed("finish") ? Palette.ot1 : nil)
                    .controlSize(.large)
                    .accessibilityIdentifier("finishTripButton")
                    Button(confirm.isArmed("discard") ? L("Точно отменить без записи?") : L("Отменить без записи"),
                           role: .destructive) {
                        guard confirm.confirm("discard") else { return }
                        tracker.discard()
                    }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                case .denied:
                    Text(L("Netto не видит геопозицию. Разреши её: Настройки iPhone → Netto → Геопозиция → «При использовании»."))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(L("Открыть настройки")) { openSettings() }
                            .buttonStyle(.bordered)
                        Spacer()
                        Button(confirm.isArmed("start") ? L("Точно начать поездку?") : L("Старт поездки")) {
                            guard confirm.confirm("start") else { return }
                            finishedID = nil
                            tracker.begin()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(confirm.isArmed("start") ? Palette.ot1 : nil)
                    }
                case .idle:
                    Button {
                        guard confirm.confirm("start") else { return }
                        finishedID = nil
                        tracker.begin()
                    } label: {
                        ButtonLabel(confirm.isArmed("start") ? L("Точно начать поездку?") : L("Старт поездки"),
                                    systemImage: "car.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(confirm.isArmed("start") ? Palette.ot1 : nil)
                    .controlSize(.large)
                    .accessibilityIdentifier("startTripButton")
                    if settings.home == nil {
                        Text(L("Впиши адрес дома в настройках поездок — тогда Netto узнает дорогу домой и посчитает прикидку."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 6)
            if tracker.notRecorded {
                Text(L("Поездка не записана: GPS не дал ни одной точки — ни км, ни места в ней нет."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let id = finishedID, let trip = model.data.trips.first(where: { $0.id == id }) {
                Button { editing = trip } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Поездка записана")).font(.footnote).foregroundStyle(.secondary)
                        TripRow(trip: trip, settings: settings)
                    }
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(L("Сейчас"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Геопозиция включена только во время поездки, вверху горит синий значок. Вышел из машины — нажми «Закончить»."))
                Text(L("Чтобы iPhone не спрашивал разрешение каждый раз, выбери для Netto «При использовании», а не «Один раз»: Настройки iPhone → Netto → Геопозиция."))
            }
        }
    }

    private func liveHint(_ price: TripPrice) -> String {
        TripText.liveHint(price, meters: tracker.shownMeters, settings: settings)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Прикидка

    private var estimateSection: some View {
        Section {
            HStack {
                TextField(L("Куда? Место или адрес"), text: $destination)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.search)
                    .onSubmit { Task { await runEstimate() } }
                    .onChange(of: destination) { _, text in
                        if text.tripTrimmed != estimate?.title { estimate = nil }
                        search.update(text)
                    }
                    .accessibilityIdentifier("tripDestinationField")
                if estimating {
                    ProgressView()
                } else {
                    Button(L("Посчитать")) { Task { await runEstimate() } }
                        .buttonStyle(.borderless)
                        .disabled(destination.tripTrimmed.isEmpty)
                }
            }
            if estimate == nil, !estimating, !destination.tripTrimmed.isEmpty {
                ForEach(Array(search.results.prefix(5)), id: \.self) { item in
                    Button {
                        Task { await pick(item) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).foregroundStyle(.primary)
                            if !item.subtitle.isEmpty {
                                Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let estimate {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(estimate.title)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
                        Spacer()
                        Text("≈ \(Fmt.money(estimate.price.amount))").font(.title3.weight(.bold).monospacedDigit())
                    }
                    if let found = estimate.found, found != estimate.title {
                        Text(found)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let meters = estimate.meters {
                        Text(verbatim: estimate.seconds.map { L("≈ %@ от дома · ≈ %@ в пути", Fmt.km(meters), Fmt.hm(seconds: Int($0))) }
                            ?? "≈ " + L("%@ от дома", Fmt.km(meters)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text(TripText.formula(estimate.price)).font(.caption).foregroundStyle(.secondary)
                    if estimate.point != nil {
                        HStack(spacing: 10) {
                            Button {
                                guard confirm.confirm("go") else { return }
                                go(to: estimate, with: settings.navigator)
                            } label: {
                                ButtonLabel(confirm.isArmed("go") ? L("Точно поехать?") : L("Поехать: %@", settings.navigator.appTitle),
                                            systemImage: "arrow.triangle.turn.up.right.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(confirm.isArmed("go") ? Palette.ot1 : nil)
                            .accessibilityIdentifier("tripGoButton")
                            Menu {
                                ForEach(TripNavigator.allCases, id: \.self) { navigator in
                                    Button(navigator.appTitle) { go(to: estimate, with: navigator) }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle").font(.title2)
                            }
                            .accessibilityLabel(L("Другой навигатор"))
                        }
                        .padding(.top, 6)
                    }
                }
                .accessibilityIdentifier("tripEstimate")
            }
            if let estimateError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(estimateError).font(.footnote).foregroundStyle(.red)
                    Button(L("Искать в %@", settings.navigator.appTitle)) {
                        openURL(settings.navigator.searchURL(destination.tripTrimmed))
                    }
                    .buttonStyle(.bordered)
                }
            }
        } header: {
            Text(L("Прикидка заранее"))
        } footer: {
            Text(L("Место из списка — его цена. Другой адрес — км самого короткого маршрута на машине от дома по Apple Картам."))
        }
    }

    /// Подсказка из поиска выбрана: её точка — сразу в прикидку.
    @MainActor
    private func pick(_ item: MKLocalSearchCompletion) async {
        estimating = true
        let found = try? await search.resolve(item)
        estimating = false
        destination = item.title
        search.clear()
        await runEstimate(resolved: found)
    }

    /// «Поехать»: поездка начинается (если ещё не идёт), а дорога открывается в навигаторе.
    /// Остановки — заправку и т. п. — добавляют уже там; км от дома Netto считает сам.
    private func go(to estimate: Estimate, with navigator: TripNavigator) {
        guard let point = estimate.point else { return }
        if tracker.state != .running {
            finishedID = nil
            tracker.begin()
        }
        openURL(navigator.directionsURL(to: point))
    }

    @MainActor
    private func runEstimate(resolved: FoundPlace? = nil) async {
        let text = destination.tripTrimmed
        guard !text.isEmpty, !estimating else { return }
        estimating = true
        estimateError = nil
        estimate = nil
        defer { estimating = false }
        let named = settings.places.first { $0.name.localizedCaseInsensitiveCompare(text) == .orderedSame }
        guard let home = settings.home else {
            if let named, named.price != nil {
                estimate = Estimate(title: named.name, meters: nil, seconds: nil,
                                    price: TripPay.price(km: 0, place: named, toHome: false, settings: settings))
            } else {
                estimateError = L("Сначала впиши адрес дома в настройках поездок.")
            }
            return
        }
        do {
            let target: GeoPoint
            let title: String
            if let resolved {
                target = resolved.point
                title = resolved.title
            } else if let named, let point = named.point {
                target = point
                title = named.name
            } else {
                let found = try await PlaceFinder.find(text)
                target = found.point
                title = found.title
            }
            // Город целиком — по названию города точки, а не по кругу (круг задевает соседние города).
            var locality: String?
            if named == nil, settings.places.contains(where: { $0.area == .city }) {
                locality = await PlaceFinder.locality(at: target)
            }
            let place = named ?? TripPay.place(at: target, locality: locality, in: settings.places)
            let route = try await PlaceFinder.route(from: home, to: target)
            // Заголовок — то, что вписал человек (или место из списка); найденный адрес — мелко под ним.
            estimate = Estimate(title: place?.name ?? text, point: target, found: place == nil ? title : nil,
                                meters: route.meters, seconds: route.seconds,
                                price: TripPay.price(km: Decimal(route.meters) / 1000, place: place, toHome: false, settings: settings))
        } catch {
            if let named, named.price != nil {
                // Маршрут не посчитался, но у места своя цена — она и есть ответ.
                estimate = Estimate(title: named.name, meters: nil, seconds: nil,
                                    price: TripPay.price(km: 0, place: named, toHome: false, settings: settings))
            } else {
                estimateError = PlaceFinder.message(for: error)
            }
        }
    }

    // MARK: - Месяц

    private var monthSection: some View {
        let range = model.calendar.monthRange(listMonth)
        let trips = model.data.trips.filter { range.contains($0.start) }.sorted { $0.start > $1.start }
        let total = TripPay.total(model.data.trips, in: range, settings: settings)
        return Section {
            HStack {
                Button { shownMonth = listMonth.adding(months: -1) } label: { Image(systemName: "chevron.backward") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L("Предыдущий месяц"))
                    .accessibilityIdentifier("previousTripsMonth")
                Spacer()
                Text(verbatim: L10n.directionMark + "\(Fmt.month(listMonth)) · \(Fmt.money(total.amount))").font(.headline)
                Spacer()
                Button { shownMonth = listMonth.adding(months: 1) } label: { Image(systemName: "chevron.forward") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L("Следующий месяц"))
            }
            .listRowSeparator(.hidden)
            ForEach(trips) { trip in
                Button { editing = trip } label: {
                    TripRow(trip: trip, settings: settings)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tripRow")
                .swipeActions {
                    Button { deletingTrip = trip } label: {
                        Label(L("Удалить"), systemImage: "trash")
                    }
                    .tint(.red)
                }
            }
            if trips.isEmpty {
                Text(L("Поездок в этом месяце нет.")).foregroundStyle(.secondary)
            }
        } header: {
            Text(L("Поездки месяца"))
        }
    }
}

/// Строка поездки: место, дата, км, время, сумма и почему.
struct TripRow: View {
    let trip: Trip
    let settings: TripSettings

    var body: some View {
        let price = TripPay.price(of: trip, settings: settings)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(TripText.title(trip, price: price)).font(.body.weight(.semibold))
                Text(verbatim: L10n.directionMark + "\(Fmt.shortDay(trip.start)) · \(TripText.distance(trip, settings: settings)) · \(Fmt.hm(seconds: Int(trip.seconds)))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(TripText.formula(price)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.money(price.amount)).font(.body.weight(.semibold).monospacedDigit())
        }
        .contentShape(Rectangle())
    }
}

/// Поправить поездку: место, «дорога домой», км.
struct TripEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var trip: Trip
    /// Поездка, какой лист её открыл: «Сохранить» переносит в свежую запись только то, что поменяли здесь
    /// (пока лист открыт, поездку могли уточнить: км от дома маршрутом, город).
    private let opened: Trip
    @State private var km: Decimal?
    /// Км, с которыми лист открылся (как в поле): «Сохранить» пишет км, только если их поменяли.
    @State private var initialKm: Decimal?
    /// Поле правит км от дома (режим «от дома») или путь по GPS — решено при открытии листа.
    @State private var kmIsHome = false
    @State private var loaded = false
    @State private var newPlace: TripPlace?
    @State private var confirm = ConfirmState()

    /// Пропущенная поездка: её ещё нет в данных, время ставят руками, «Сохранить» её добавляет.
    private let isNew: Bool
    @State private var address = ""
    @State private var lookupError: String?
    @State private var looking = false

    init(trip: Trip, isNew: Bool = false) {
        _trip = State(initialValue: trip)
        opened = trip
        self.isNew = isNew
    }

    private var places: [TripPlace] { model.data.tripSettings.places }

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        DatePicker(L("Начало"), selection: startBinding, displayedComponents: [.date, .hourAndMinute])
                        DatePicker(L("Конец"), selection: $trip.end, in: trip.start..., displayedComponents: [.date, .hourAndMinute])
                    }
                    Section {
                        TextField(L("Адрес (куда ехали)"), text: $address)
                            .submitLabel(.search)
                            .onSubmit { Task { await lookUp() } }
                        Button(looking ? L("Ищу…") : L("Найти")) { Task { await lookUp() } }
                            .disabled(looking || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let lookupError {
                            Text(lookupError).font(.footnote).foregroundStyle(.red)
                        }
                    } footer: {
                        Text(L("Найдёт место из списка или посчитает км от дома по дороге. Км можно поправить руками."))
                    }
                }
                Section {
                    Picker(L("Место"), selection: placeBinding) {
                        Text(L("По км")).tag(UUID?.none)
                        ForEach(places) { place in
                            Text(place.name).tag(Optional(place.id))
                        }
                    }
                    Toggle(L("Дорога домой"), isOn: $trip.toHome)
                    LabeledContent(kmIsHome ? L("Км от дома") : L("Км")) {
                        NumberField("0", value: $km)
                    }
                }
                Section {
                    let price = TripPay.price(of: edited, settings: model.data.tripSettings)
                    LabeledContent(TripText.formula(price), value: Fmt.money(price.amount))
                }
                if trip.placeID == nil, !trip.toHome, let end = trip.endPoint {
                    Section {
                        Button(L("Сохранить конец поездки как место")) {
                            newPlace = TripPlace(name: trip.placeName ?? "", area: .address, point: end)
                        }
                    } footer: {
                        Text(L("Следующие поездки сюда узнаются сами и стоят цену этого места."))
                    }
                }
                if !isNew {
                    Section {
                        Button(confirm.isArmed("delete") ? L("Точно удалить поездку?") : L("Удалить поездку")) {
                            guard confirm.confirm("delete") else { return }
                            model.deleteTrip(trip.id)
                            dismiss()
                        }
                        .foregroundStyle(confirm.isArmed("delete") ? Palette.ot1 : Color.red)
                    }
                }
            }
            .navigationTitle(isNew ? L("Новая поездка") : Fmt.day(trip.start))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Отмена")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Сохранить")) {
                        if isNew { model.addTrip(edited) } else { model.updateTrip(edited) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                kmIsHome = model.data.tripSettings.distanceMode == .fromHome && !trip.toHome
                let meters = kmIsHome ? (trip.homeMeters ?? trip.meters) : trip.meters
                km = NumberField.rounded(Decimal(meters) / 1000, places: 1)
                initialKm = km
                loaded = true
            }
            .sheet(item: $newPlace) { place in
                PlaceEditor(place: place, lookUp: false) { saved in addPlace(saved) }
            }
        }
    }

    /// Новое место из конца поездки: сразу в список мест; поездка с ним — по «Сохранить» («Отмена» его не ставит).
    private func addPlace(_ place: TripPlace) {
        var settings = model.data.tripSettings
        settings.places.append(place)
        model.update(tripSettings: settings)
        trip.placeID = place.id
        trip.placeName = place.name
    }

    /// Поездка после «Сохранить»: свежая запись из данных плюс то, что поменяли на листе.
    private var edited: Trip {
        var value = model.data.trips.first { $0.id == trip.id } ?? trip
        if trip.placeID != opened.placeID {
            value.placeID = trip.placeID
            value.placeName = trip.placeName
            // Место выбрано руками — город по названию его уже не перепишет.
            value.cityPending = nil
        }
        if trip.toHome != opened.toHome {
            value.toHome = trip.toHome
        }
        // Км не трогали — не пишем: иначе ещё не посчитанные км от дома стали бы путём по GPS.
        if let km, km != initialKm {
            let meters = max(0, NSDecimalNumber(decimal: km * 1000).doubleValue)
            if kmIsHome {
                value.homeMeters = meters
                // Свои км — уже не прикидка: маршрут их не перепишет.
                value.routePending = nil
            } else {
                value.meters = meters
            }
        }
        return value
    }

    /// Адрес → место из списка (если попадает) и км от дома по дороге; без сети остаётся вписать км руками.
    private func lookUp() async {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        lookupError = nil
        looking = true
        defer { looking = false }
        let settings = model.data.tripSettings
        do {
            let found = try await PlaceFinder.find(text)
            var locality: String?
            if settings.places.contains(where: { $0.area == .city }) {
                locality = await PlaceFinder.locality(at: found.point)
            }
            let place = TripPay.place(at: found.point, locality: locality, in: settings.places)
            trip.endPoint = found.point
            trip.placeID = place?.id
            trip.placeName = place?.name ?? text
            guard let home = settings.home else {
                lookupError = L("Сначала впиши адрес дома в настройках поездок.")
                return
            }
            let route = try await PlaceFinder.route(from: home, to: found.point)
            km = NumberField.rounded(Decimal(route.meters) / 1000, places: 1)
        } catch {
            lookupError = PlaceFinder.message(for: error)
        }
    }

    /// Сдвинули начало за конец — конец едет следом: поездка не бывает отрицательной.
    private var startBinding: Binding<Date> {
        Binding(
            get: { trip.start },
            set: { value in
                trip.start = value
                if trip.end < value { trip.end = value }
            })
    }

    private var placeBinding: Binding<UUID?> {
        Binding(
            get: { trip.placeID },
            set: { id in
                trip.placeID = id
                trip.placeName = id.flatMap { id in places.first { $0.id == id }?.name }
            })
    }
}

extension Trip {
    /// Заготовка для пропущенной поездки: последний час, км и место человек впишет сам.
    static func missed(now: Date) -> Trip {
        Trip(start: now.addingTimeInterval(-3600), end: now, meters: 0)
    }
}
