# Возврат налога за год и «на руки за час» — план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** На экране «Год» показать, сколько подоходного удержали по месяцам и сколько положено, если считать месяцы вместе (переплату возвращают по форме 135); на «Зарплате» и в итогах года — сколько в среднем остаётся на руки за час.

**Architecture:** В NettoCore — `TaxYearCheck` из помесячных (налоговая база, подоходный, кредит за пенсию) по шкале, растянутой на n месяцев (общий код шкалы с `TaxCalculator.compute`), и `Money.perHour`. `YearCalculator` строит проверку из тех же двенадцати `MonthResult`, что и статистику. Экраны только показывают готовые числа; новое правило `tax_refund` — в «Законах и ставках».

**Tech Stack:** Swift 5, SwiftUI (iOS 17), XCTest; пакет `Packages/NettoCore`.

**Spec:** `docs/superpowers/specs/2026-12-03-netto-next-features-design.md`, разделы 8 и 9.

## Global Constraints

- Все тексты — `L("русский")` с переводами в `Shared/Localization/L10n+en.swift`, `+uk.swift`, `+he.swift`; `AppTests/LocalizationTests` проверяет и тексты правил, и названия источников.
- Новых сохраняемых полей нет: старые файлы данных читаются как раньше.
- Логика — в NettoCore с тестами; экраны — `App/`.
- Swift здесь не собирается: тесты проверяются в CI (красный прогон — на временной ветке, чтобы не сбивать прогон основной).
- Проверка налога — только Израиль и только при включённом израильском налоге; иначе `nil`, раздела нет.

## Review Focus

1. Год с одним месяцем дохода — переплаты быть не может: `due == withheld` (тест в задаче 1).
2. Месяц без дохода в Netto не входит в n (тест в задаче 1).
3. Доход выше порога надбавки 60 130 ₪ — порог растягивается на n так же, как шкала (тест в задаче 1, месяц 70 000 ₪).
4. Ноль оплаченных минут — строки «за час» нет, деления на ноль нет (тест в задаче 2).
5. Не Израиль или налог выключен — проверки нет (тест в задаче 1).

---

### Task 1: `TaxYearCheck` в NettoCore

**Files:**
- Modify: `Packages/NettoCore/Sources/NettoCore/Law/TaxCalculator.swift` (вынести шкалу)
- Create: `Packages/NettoCore/Sources/NettoCore/Law/TaxYearCheck.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/TaxYearCheckTests.swift`

**Interfaces:**
- Produces: `TaxCalculator.bracketTax(_ taxable: Decimal, params: YearParams, months: Int) -> Decimal` (шкала и надбавка, пороги × months; `compute` зовёт её с `months: 1`);
  `public struct TaxYearCheck: Equatable, Sendable { year: Int; months: Int; withheld: Decimal; due: Decimal; var overpaid: Decimal { max(0, withheld - due) } }`;
  `public struct TaxYearCheck.Month: Equatable, Sendable { taxable: Decimal; incomeTax: Decimal; pensionCredit: Decimal }`;
  `public static func TaxYearCheck.check(year: Int, months: [Month], profile: TaxProfile, params: YearParams) -> TaxYearCheck?` — nil без израильского налога или без месяцев с `taxable > 0`; `due = max(0, round2(bracketTax(Σtaxable, months: n) − points × pointValue × n − Σ pensionCredit))`.

- [ ] **Step 1: Тесты** (месяцы получаются через `TaxCalculator.compute` с `pensionBase = taxable`, пенсия активна, `TaxProfile()`, `YearParams.israel2026`):
  - `testRefundForUnevenMonths`: [9000, 0, 5000] → `months == 2`, `withheld == 246.10`, `due == 17.00`, `overpaid == 229.10`.
  - `testEvenMonthsHaveNoRefund`: [7000, 7000] → `withheld == 17.00`, `due == 17.00`, `overpaid == 0`.
  - `testOneMonthMatchesMonthlyTax`: [70000] → `due == withheld`, `overpaid == 0`.
  - `testNoCheckWithoutIsraeliTaxOrIncome`: `check(months: [])` → nil; `TaxProfile(applyIsraeliTax: false)` с [9000] → nil.
- [ ] **Step 2: Красный прогон** — коммит только с тестом на временную ветку; ожидается ошибка сборки «no member 'check'» / «cannot find 'TaxYearCheck'».
- [ ] **Step 3: Реализация** по Interfaces; `TaxTests` должны остаться зелёными (шкала не изменилась).
- [ ] **Step 4: Коммит** `feat(tax): year tax check — withheld by month vs. months counted together`.

### Task 2: «на руки за час» и проверка налога в статистике года

**Files:**
- Modify: `Packages/NettoCore/Sources/NettoCore/Calc/Money.swift`, `.../Calc/MonthCalculator.swift` (`MonthResult`), `.../Calc/YearStats.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/ExtrasBackupYearTests.swift`, `TaxYearCheckTests.swift`

**Interfaces:**
- Consumes: `TaxYearCheck.check` (задача 1).
- Produces: `Money.perHour(_ amount: Decimal, minutes: Int) -> Decimal?` (nil при minutes ≤ 0, иначе round2(amount × 60 / minutes)); `MonthResult.netPerHour: Decimal?`; `YearStats.netPerHour: Decimal?`; `YearStats.taxCheck: TaxYearCheck?` (новое поле с умолчанием nil в `init`); `YearCalculator.calculate` заполняет `taxCheck` из месяцев с `country == .israel` и параметров `LawParams.params(for: year).params`.

- [ ] **Step 1: Тесты:** `testPerHour` — `Money.perHour(d("282.07"), minutes: 333) == d("50.82")`, `perHour(100, minutes: 0) == nil`; в `testYearStatsByMonth` — `stats.netPerHour == Money.perHour(stats.net, minutes: stats.paidMinutes)`, `stats.taxCheck?.months == 2`, у пустого 2024 — `taxCheck == nil`.
- [ ] **Step 2: Реализация**, коммит `feat(pay): take-home per hour; the year carries its tax check`.

### Task 3: правило `tax_refund`

**Files:** `Packages/NettoCore/Sources/NettoCore/Law/Israel2026.swift`, `.../Law/LegalSources2026.swift`, `docs/research/legal-sources-2026.json`, `Shared/Localization/L10n+en.swift`, `+uk.swift`, `+he.swift`; тест — `Packages/NettoCore/Tests/NettoCoreTests/TaxYearCheckTests.swift`.

- Факт: id `tax_refund`, тема `.incomeTax`, название «Возврат подоходного налога (форма 135)»; значение — «Работодатель удерживает налог помесячно. Если за год удержали больше, чем положено по годовой шкале и налоговым пунктам, переплату возвращают по заявлению — форма 135, до 6 лет назад, с индексацией и процентами.»; действует — «действует; 6 лет после конца налогового года (ст. 160)».
- Источники: официальный «Налоговое управление: заявление на возврат налога (форма 135)» — `https://www.gov.il/he/service/itc135`; простым языком «Коль-Зхут: возврат подоходного налога» — `https://www.kolzchut.org.il/ru/%D0%92%D0%BE%D0%B7%D0%B2%D1%80%D0%B0%D1%82_%D0%BF%D0%BE%D0%B4%D0%BE%D1%85%D0%BE%D0%B4%D0%BD%D0%BE%D0%B3%D0%BE_%D0%BD%D0%B0%D0%BB%D0%BE%D0%B3%D0%B0`.
- [ ] Тест `testTaxRefundFactHasSources`: факт есть в фактах 2026, тема `.incomeTax`, два источника, первый официальный. Переводы — en/uk/he для названия, значения, «действует» и обоих названий источников. Коммит `feat(laws): the income tax refund rule with sources`.

### Task 4: экраны

**Files:** `App/Views/Pay/YearStatsView.swift`, `App/Views/Pay/PayView.swift`, словари en/uk/he.

- «Год», после «Итоги года»: раздел «Подоходный налог за год» (если `stats.taxCheck` есть): строки «Удержано по месяцам», «Если считать месяцы вместе», затем «Можно вернуть ≈ X» (цвет `Palette.positive`, id `yearTaxRefund`) или «Переплаты нет»; подвал — пояснение из спеки с числом месяцев, для текущего года ещё «Год ещё идёт: это пока с начала года.»; «Правило →» — `NavigationLink` на `LawsView(focus: "tax_refund")`.
- «Итоги года»: строка «На руки за час», если `stats.netPerHour` есть.
- `PayView.hero`: под «брутто · удержано» — «≈ %@ на руки за час», если `result.netPerHour` есть.
- [ ] Коммит `feat(ui): year tax section and take-home per hour`.

### Task 5: проверка

- [ ] Пуш, CI зелёный (core, app с UI-тестами, обе сборки).
- [ ] Скриншоты: «Зарплата» (строка за час), «Год» (раздел налога) на русском и иврите — без обрезанного текста, числа слева направо.
- [ ] Финальное ревью ветки свежим ревьюером.
