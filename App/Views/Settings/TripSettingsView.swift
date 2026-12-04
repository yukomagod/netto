import SwiftUI
import NettoCore

/// Настройки поездок: дом, «платят за», свои места с ценами и правило по км.
/// Как только есть ставка или место, проезд за день сменяется поездками (`TravelRule.trips`).
struct TripSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = TripSettings()
    @State private var loaded = false
    @State private var homeText = ""
    @State private var homeStatus: String?
    @State private var findingHome = false
    @State private var editingPlace: TripPlace?
    /// Смахнули «Удалить» у места — сначала вопрос.
    @State private var deletingPlace: TripPlace?

    private var symbol: String { model.data.job.jurisdiction.symbol }

    var body: some View {
        Form {
            homeSection
            Section {
                Picker(L("Платят за"), selection: $settings.paidLegs) {
                    Text(L("туда")).tag(TripPaidLegs.oneWay)
                    Text(L("туда и обратно")).tag(TripPaidLegs.roundTrip)
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L("Платят за"))
            } footer: {
                Text(L("«Туда и обратно» — км умножаются на 2 (обратно той же дорогой), потом порог. Цена места берётся как вписана."))
            }
            Section {
                Picker(L("Км считать"), selection: $settings.distanceMode) {
                    Text(L("от дома по дороге")).tag(TripDistanceMode.fromHome)
                    Text(L("по пути GPS")).tag(TripDistanceMode.gpsPath)
                }
            } footer: {
                Text(L("«От дома по дороге» — км самого короткого маршрута на машине от дома до места, где закончил поездку (по Apple Картам, без пробок): объезды, заезды и место «Старт» не важны, одно место — всегда одни и те же км. «По пути GPS» — сколько на самом деле проехал."))
            }
            Section {
                Picker(L("Навигатор"), selection: $settings.navigator) {
                    ForEach(TripNavigator.allCases, id: \.self) { navigator in
                        Text(navigator.appTitle).tag(navigator)
                    }
                }
            } footer: {
                Text(L("«Поехать» в прикидке начнёт поездку и откроет дорогу в этом навигаторе. Остановки — заправку и т. п. — добавляй в нём: деньги от них не меняются, км от дома Netto считает сам."))
            }
            placesSection
            Section {
                LabeledContent(L("Ставка за км, %@", symbol)) {
                    NumberField("0,34", value: $settings.ratePerKm)
                        .accessibilityIdentifier("ratePerKmField")
                }
                LabeledContent(L("Порог, км")) {
                    NumberField("75", value: $settings.thresholdKm)
                }
                Picker(L("Считать"), selection: $settings.thresholdMode) {
                    Text(L("только км сверх порога")).tag(ThresholdMode.aboveOnly)
                    Text(L("все км, если порог набран")).tag(ThresholdMode.allOnceReached)
                }
            } header: {
                Text(L("Остальные места — по км"))
            } footer: {
                Text(example)
            }
            Section {
                Text(L("Поездки платятся вместо проезда за день: в «Зарплате» и отчётах — строка «Поездки»."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L("Поездки"))
        // На форме, а не на секции мест: диалог на секции iOS показывает ненадёжно.
        .confirmationDialog(L("Удалить место?"), isPresented: Binding(get: { deletingPlace != nil },
                                                                     set: { if !$0 { deletingPlace = nil } }),
                            titleVisibility: .visible, presenting: deletingPlace) { place in
            Button(L("Удалить"), role: .destructive) { settings.places.removeAll { $0.id == place.id } }
            Button(L("Отмена"), role: .cancel) {}
        } message: { place in
            Text(verbatim: place.name)
        }
        .sheet(item: $editingPlace) { place in
            PlaceEditor(place: place) { upsert($0) }
        }
        .onAppear {
            guard !loaded else { return }
            settings = model.data.tripSettings
            homeText = settings.homeAddress
            loaded = true
        }
        .onChange(of: settings) { _, value in
            if loaded { model.update(tripSettings: value) }
        }
        .onChange(of: model.data.tripSettings) { _, value in
            // Места могли добавить не здесь (конец поездки как место), город — узнать в фоне: не затирать их.
            if loaded, value != settings { settings = value }
        }
    }

    private var homeSection: some View {
        Section {
            TextField(L("Адрес дома"), text: $homeText)
                .textContentType(.fullStreetAddress)
                .accessibilityIdentifier("homeAddressField")
            HStack {
                Button(L("Найти")) { Task { await findHome() } }
                    .disabled(homeText.tripTrimmed.isEmpty || findingHome)
                Spacer()
                if findingHome { ProgressView() }
                Spacer()
                Button(L("Я сейчас дома")) { Task { await useCurrentLocation() } }
                    .disabled(findingHome)
            }
            .buttonStyle(.borderless)
            if let homeStatus {
                Text(homeStatus).font(.footnote).foregroundStyle(.secondary)
            } else if settings.home != nil {
                Text(L("Дом найден на карте.")).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(L("Дом"))
        } footer: {
            Text(L("Адрес хранится только на телефоне. От дома считаются км прикидки, а поездка, которая кончилась у дома, — дорога домой."))
        }
    }

    private var placesSection: some View {
        Section {
            ForEach(settings.places) { place in
                Button { editingPlace = place } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(.body.weight(.semibold))
                            Text(place.area == .city ? L("город целиком") : L("точный адрес"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(place.price.map { Fmt.money($0) } ?? L("по км"))
                            .foregroundStyle(place.price == nil ? .secondary : .primary)
                        if place.point == nil {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                                .accessibilityLabel(L("Не найдено на карте"))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button { deletingPlace = place } label: {
                        Label(L("Удалить"), systemImage: "trash")
                    }
                    .tint(.red)
                }
            }
            Button {
                editingPlace = TripPlace(name: "")
            } label: {
                Label(L("Добавить место"), systemImage: "plus")
            }
            .accessibilityIdentifier("addPlaceButton")
        } header: {
            Text(L("Места"))
        } footer: {
            Text(settings.places.isEmpty
                 ? L("Например: «Склад» — 70 %@, «Офис в центре» — 90 %@. Место без цены считается по км.", symbol, symbol)
                 : L("Поездка, которая кончилась в городе из списка или рядом с адресом (до 300 м), стоит цену места."))
        }
    }

    private var example: String {
        guard settings.ratePerKm > 0 else { return L("Впиши ставку — тогда здесь появится пример.") }
        // 150 км — чтобы пример был выше обычного порога и показывал деньги, а не 0.
        let km: Decimal = 150
        let price = TripPay.price(km: km, place: nil, toHome: false, settings: settings)
        let legs = settings.paidLegs == .roundTrip ? L("туда и обратно") : L("туда")
        return L("Пример: место в %@ км, платят за «%@»: %@ = %@.", Fmt.number(km, fraction: 0), legs,
                 CoreText.number(price.formula).leftToRightIsolated,
                 Fmt.money(price.amount))
    }

    private func upsert(_ place: TripPlace) {
        if let index = settings.places.firstIndex(where: { $0.id == place.id }) {
            settings.places[index] = place
        } else {
            settings.places.append(place)
        }
    }

    @MainActor
    private func findHome() async {
        findingHome = true
        defer { findingHome = false }
        do {
            let found = try await PlaceFinder.find(homeText)
            settings.homeAddress = homeText.tripTrimmed
            settings.home = found.point
            homeStatus = L("Найдено: %@", found.title)
        } catch {
            homeStatus = PlaceFinder.message(for: error)
        }
    }

    @MainActor
    private func useCurrentLocation() async {
        findingHome = true
        defer { findingHome = false }
        do {
            // Точка никуда не отправляется: дом — просто «моё место по GPS», если адрес не вписан.
            let point = try await PlaceFinder.currentLocation()
            if homeText.tripTrimmed.isEmpty { homeText = L("Моё место") }
            settings.homeAddress = homeText.tripTrimmed
            settings.home = point
            homeStatus = L("Дом найден на карте.")
        } catch {
            homeStatus = PlaceFinder.message(for: error)
        }
    }
}

/// Место: название, адрес или город, своя цена или по км. При сохранении адрес ищется на Apple Картах.
struct PlaceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var place: TripPlace
    @State private var hasPrice: Bool
    @State private var saving = false
    @State private var status: String?
    /// Искать адрес на Apple Картах при сохранении; у места из конца поездки точка уже есть.
    let lookUp: Bool
    let onSave: (TripPlace) -> Void
    /// Каким место было, когда редактор открыли: поменяли, где его искать, — старая точка уже не про него.
    private let original: TripPlace

    init(place: TripPlace, lookUp: Bool = true, onSave: @escaping (TripPlace) -> Void) {
        _place = State(initialValue: place)
        original = place
        _hasPrice = State(initialValue: place.price != nil || place.name.isEmpty)
        self.lookUp = lookUp
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Название"), text: $place.name)
                        .accessibilityIdentifier("placeNameField")
                    TextField(L("Адрес или город"), text: $place.address)
                    Picker(L("Это"), selection: $place.area) {
                        Text(L("город целиком")).tag(PlaceArea.city)
                        Text(L("точный адрес")).tag(PlaceArea.address)
                    }
                } footer: {
                    Text(L("Адрес пустой — ищется по названию."))
                }
                Section {
                    Toggle(L("Своя цена"), isOn: $hasPrice)
                    if hasPrice {
                        LabeledContent(L("Цена за поездку")) {
                            NumberField("70", value: $place.price)
                        }
                    }
                } footer: {
                    Text(hasPrice ? L("Поездка сюда стоит эту сумму.") : L("Без цены — по км, как остальные места."))
                }
                if let status {
                    Section {
                        Text(status).font(.footnote)
                    }
                }
            }
            // Поправил название или адрес после «не нашлось» — «Сохранить» снова ищет.
            .onChange(of: place.address) { _, _ in status = nil }
            .onChange(of: place.name) { _, _ in status = nil }
            .navigationTitle(place.name.tripTrimmed.isEmpty ? L("Новое место") : place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Отмена")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button(status == nil ? L("Сохранить") : L("Сохранить так")) { Task { await save() } }
                            .disabled(place.name.tripTrimmed.isEmpty)
                    }
                }
            }
        }
    }

    @MainActor
    private func save() async {
        var result = place
        result.name = place.name.tripTrimmed
        result.address = place.address.tripTrimmed
        // Цена 0 — это «по км», а не бесплатная поездка.
        result.price = hasPrice ? place.price.flatMap { $0 > 0 ? $0 : nil } : nil
        // Название города узнаётся заново при поиске; не нашлось — спросим потом.
        result.locality = nil
        // Второе нажатие после «не нашлось» — сохранить без точки на карте: если адрес (или название, когда адреса
        // нет) поменяли, старая точка — про прежнее место, и конец поездки узнавался бы не там.
        func lookupText(_ place: TripPlace) -> String {
            place.address.tripTrimmed.isEmpty ? place.name.tripTrimmed : place.address.tripTrimmed
        }
        if status != nil, lookUp, lookupText(result) != lookupText(original) {
            result.point = nil
            result.radiusMeters = nil
        }
        // Место из конца поездки (точка уже есть) ищется, только если вписали адрес.
        if status == nil, lookUp || !result.address.isEmpty {
            saving = true
            defer { saving = false }
            do {
                let found = try await PlaceFinder.find(result.address.isEmpty ? result.name : result.address)
                result.point = found.point
                result.radiusMeters = found.radiusMeters
                // Город целиком узнаётся по названию города, а не по кругу: круг задевает соседние города.
                if result.area == .city {
                    result.locality = await PlaceFinder.cityLocality(of: found)
                }
            } catch {
                status = PlaceFinder.message(for: error) + " "
                    + L("Можно сохранить так: цена сработает в прикидке по названию, но конец поездки здесь не узнается.")
                return
            }
        }
        onSave(result)
        dismiss()
    }
}
