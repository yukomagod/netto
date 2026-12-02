# Поездки — план реализации

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** деньги за поездку — по своему месту или по км (ставка, порог, туда/туда-обратно), GPS-поездка, прикидка по адресу; сумма месяца вместо дневного проезда, в «Зарплате» и отчётах.

**Architecture:** модель и все расчёты — в NettoCore (`Model/Trips.swift`, `Calc/TripPay.swift`, строка месяца в `MonthCalculator`). Приложение: `App/Trips/*` — GPS (`CLLocationUpdate.liveUpdates` + `CLBackgroundActivitySession`), поиск адреса и маршрута (`CLGeocoder`, `MKDirections`), экраны; данные — новые поля `AppData`.

**Tech Stack:** Swift 5, SwiftUI, iOS 17, CoreLocation, MapKit, XCTest; сборка и тесты только в CI (GitHub Actions macOS).

**Spec:** `docs/superpowers/specs/2026-12-02-netto-trips-design.md`

## Global Constraints

- iOS 17, Swift 5, `@Observable`; NettoCore без UIKit/CoreLocation (свои `GeoPoint`, формулы, тесты).
- Старые файлы данных читаются: новые поля `AppData` — `decodeIfPresent` со значениями по умолчанию.
- Тексты: ключ — русский, переводы en/uk, израильский русский «Несиот (поездки)»; `CFBundleLocalizations` ru/en/uk, разрешения в `App/{en,uk}.lproj/InfoPlist.strings`.
- Геопозиция — только во время начатой поездки; точки никуда не уходят.
- Деньги — `Money.round2`, формула видна у каждой суммы.
- Коммиты с noreply-почтой, перед пушем `tools/privacy-check.ps1`.

## Review Focus

1. Приложение закрыто iOS посреди поездки → при открытии поездка продолжается с накопленными км (тест: `ActiveTrip` сохраняется в `AppData` и читается обратно, задача 1).
2. Стоянка с «дрожащим» GPS → км не растут (тест `testParkedJitterAddsNothing`, задача 2).
3. Геопозиция запрещена → экран поездки говорит, как включить, «Старт» не ломается (состояние `TripTracker.denied`, задача 4).
4. Нет интернета или адрес не найден → «Не получилось посчитать маршрут», без числа (тест `PlaceFinder.message(for:)`, задача 4).
5. Поездка через полночь в конце месяца → идёт в месяц начала (тест `testTripCountsInMonthOfStart`, задача 3).

---

### Task 1: Модель поездок и чтение старых файлов

**Files:** Create `Packages/NettoCore/Sources/NettoCore/Model/Trips.swift`; Modify `Model/AppData.swift` (поля + `init(from:)`), `Model/JobRules.swift` (`TravelRule.trips`); Test `Tests/NettoCoreTests/TripPayTests.swift`.

**Produces:**
- `GeoPoint { latitude: Double; longitude: Double }`
- `PlaceArea { city, address }`
- `TripPlace { id: UUID; name: String; address: String; area: PlaceArea; point: GeoPoint?; radiusMeters: Double?; price: Decimal? }` — `price == nil` → по км
- `ThresholdMode { aboveOnly, allOnceReached }`, `TripPaidLegs { oneWay, roundTrip }`
- `TripSettings { homeAddress: String; home: GeoPoint?; places: [TripPlace]; ratePerKm: Decimal; thresholdKm: Decimal; thresholdMode; paidLegs }` (по умолчанию: пусто, 0, 0, `.aboveOnly`, `.oneWay`)
- `Trip { id; start: Date; end: Date; meters: Double; placeID: UUID?; placeName: String?; toHome: Bool; endPoint: GeoPoint? }`
- `ActiveTrip { start: Date; meters: Double; last: GeoPoint?; lastTime: Date?; startPoint: GeoPoint? }`
- `AppData.tripSettings: TripSettings`, `AppData.trips: [Trip]`, `AppData.activeTrip: ActiveTrip?`

- [ ] Тест `testOldFilesHaveNoTrips`: JSON `AppData` без новых ключей читается, `trips` пуст, `activeTrip == nil`, `tripSettings == TripSettings()`. Тест `testTripsRoundTrip`: данные с местом, поездкой и `ActiveTrip` кодируются и читаются без потерь.
- [ ] Реализация; коммит.

### Task 2: Цена поездки, место, км по GPS

**Files:** Create `Calc/TripPay.swift`, `Calc/TripDistance.swift`; Test `TripPayTests.swift`.

**Produces:**
- `TripPrice { amount: Decimal; paidKm: Decimal?; formula: String; kind: TripPriceKind }`, `TripPriceKind { fixed, perKm, toHome, noRate }`
- `TripPay.price(km: Decimal, place: TripPlace?, toHome: Bool, settings: TripSettings) -> TripPrice`
- `TripPay.price(of: Trip, settings: TripSettings) -> TripPrice` — км = `meters / 1000`, место по `placeID`
- `TripPay.place(at: GeoPoint, in: [TripPlace]) -> TripPlace?` — внутри круга (город: `radiusMeters ?? 5000`, адрес: 300), наименьший круг
- `TripPay.isHome(_: GeoPoint, settings:) -> Bool` — до 300 м
- `TripPay.distance(_: GeoPoint, _: GeoPoint) -> Double` — метры, гаверсинус
- `TripDistance { meters; mutating add(_ point: GeoPoint, accuracy: Double, at: Date) }` — точность > 50 м — мимо; шаг < 15 м — не считать и не двигать опорную точку; скорость > 70 м/с — скачок, мимо.

Формулы (числа через `Format.number`): по км `"(120 − 75) × 0,34"`; без порога `"120 × 0,34"`; ниже порога при `allOnceReached` — `"70 < 75"`; фикс — название места; домой — `"дорога домой"`.

- [ ] Тесты: `testAboveThresholdRoundTrip` (60 км, туда-обратно, 0,34, 75 → 15,30; формула «(120 − 75) × 0,34»), `testOneWayBelowThresholdPaysNothing` (60 км, туда → 0), `testAllKmOnceReached` (100 → 34,00; 70 → 0), `testFixedPlaceIgnoresKmAndLegs` (70 ₪ при туда-обратно → 70), `testTripHomeIsFree`, `testNoRateIsZero` (ставка 0 → `.noRate`, 0), `testSmallestCircleWins`, `testOutsideAllPlacesIsNil`, `testDistanceTelAvivJerusalem` (≈ 54 км ± 2), `testParkedJitterAddsNothing`, `testPathSumsSteps`, `testJumpIsIgnored`.
- [ ] Реализация; коммит.

### Task 3: Строка «Поездки» вместо проезда

**Files:** Modify `Calc/MonthCalculator.swift`; Test `TripPayTests.swift`.

- `case .trips` в `rules.travel`: поездки с `start` в месяце → `PayLine(id: "trips", category: .travel, … amount: сумма, title: "Поездки", formula: "\(n) поездок")`; нет поездок — нет строки. Налог — в брутто, в пенсию не идёт (как проезд).
- [ ] Тесты: `testMonthUsesTripsInsteadOfDailyTravel` (2 смены, проезд `.trips`, поездка 60 км туда-обратно → строка 15,30, строки «Проезд» за день нет, `pensionBase` без неё), `testTripCountsInMonthOfStart` (поездка 31-го 23:30 → 1-го 00:40 — в месяце 31-го).
- [ ] Реализация; коммит.

### Task 4: Данные, GPS и Apple Карты в приложении

**Files:** Modify `App/AppModel.swift`; Create `App/Trips/TripTracker.swift`, `App/Trips/PlaceFinder.swift`; Modify `project.yml` (`NSLocationWhenInUseUsageDescription`, `UIBackgroundModes: [location]`), `App/{en,uk}.lproj/InfoPlist.strings`; Test `AppTests/TripModelTests.swift`.

**Produces:**
- `AppModel.update(tripSettings:)` (непустая ставка или место → `job.travel = .trips`, если было не `.trips`), `addTrip(_:)`, `updateTrip(_:)`, `deleteTrip(_:)`, `setActiveTrip(_:)`.
- `TripTracker` (@MainActor @Observable, `shared`): `state: .idle | .running | .denied`, `start()`, `finish() -> Trip?`, `resumeIfNeeded()`; обновления — `CLLocationUpdate.liveUpdates(.automotiveNavigation)` под `CLBackgroundActivitySession`; `ActiveTrip` пишется в модель не чаще раза в 20 с.
- `PlaceFinder`: `find(_ address: String) async throws -> FoundPlace { point; radiusMeters?; title }`, `route(from: GeoPoint, to: GeoPoint) async throws -> (meters: Double, seconds: Double)`, `static message(for: Error) -> String`.
- [ ] Тесты: `testTripSettingsSwitchTravelToTrips`, `testActiveTripSurvivesReload` (через `JSONFileStore`), `testDeleteTrip`, `testFinderMessages`.
- [ ] Реализация; коммит.

### Task 5: Экраны

**Files:** Create `App/Trips/TripsView.swift` (поездка сейчас, итог, прикидка, список), `App/Views/Settings/TripSettingsView.swift`; Modify `TodayView.swift` (карточка «Поездка»), `SettingsView.swift` (проезд «по поездкам» tag 3, ссылка «Поездки»), `CoreText.swift` (`id == "trips"` → «Поездки»), `L10n+en/uk/ruIsrael.swift`, `DemoData.swift` (демо-поездки), `AppUITests/ScreenshotTests.swift`.

- [ ] UI-тест `testTripsScreens`: «Сегодня» → «Поездка» → список с демо-поездкой и формулой; «Настройки» → «Поездки» → места и ставка; скриншоты 31-trips, 32-trip-settings.
- [ ] Реализация; коммит.

### Task 6: Отчёты

**Files:** Modify `App/Reports/MonthReport.swift`; Test `AppTests/ReportTests.swift`.

- PDF: раздел «Поездки» на первой странице после строк зарплаты (дата, место, км, время, ₪, формула). CSV: после «На руки» — пустая строка и таблица `Поездка;Место;Км;Время;Сумма;Формула`.
- [ ] Тест `testCSVListsTrips`: месяц с поездкой → строка с местом, км и суммой.
- [ ] Реализация; коммит.
