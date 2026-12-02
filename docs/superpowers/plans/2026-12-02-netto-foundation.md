# Netto Foundation (v0.1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An installable Netto v0.1. The user sideloads it with AltStore. With it they can:
- start and stop a shift, with a live timer on the lock screen and in the Dynamic Island;
- edit any shift for free;
- see the month's gross and net under the 2026 Israeli rules;
- browse «Законы и ставки» with clickable official links;
- get a warning before the free signing expires.

**Architecture:**
- A pure Swift package `NettoCore` holds models, time math, pay rules, 2026 law params with sources, the month calculator, the JSON store and the provisioning-profile parser.
- A SwiftUI app and a WidgetKit extension (Live Activity) sit on top.
- Xcode on Windows is impossible, so every build, test and screenshot runs in GitHub Actions on macOS. The CI also emits an unsigned `.ipa`, which AltStore re-signs.

**Tech Stack:** Swift 5 language mode (Xcode 16+ toolchain), SwiftUI, Observation, ActivityKit, WidgetKit, AppIntents, UserNotifications, XCTest, XcodeGen, GitHub Actions (macOS), PowerShell for the PC-side update script. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-02-netto-design.md` (sections 2, 5, 7, 10, 12, 14, 15). Facts: `docs/research/israel-payroll-2026.md`.

## Global Constraints

- **Platform:** iPhone only, deployment target iOS 17.0.
- **Identifiers:** bundle ids `com.yukomagod.netto` and `com.yukomagod.netto.widgets`. Version `0.1.0`, build number = `GITHUB_RUN_NUMBER`.
- **No paid entitlements:** no App Groups, push, iCloud entitlements, Keychain sharing. Live Activity data comes only through ActivityKit.
- **Time:** all classification happens in `TimeZone(identifier: "Asia/Jerusalem")`, week starts Sunday. Times are stored as absolute `Date`.
- **Money:** `Decimal` everywhere. Round half-up to 0.01 only at a pay line, a deduction, net and employer totals. Hours are integer minutes.
- **UI language:** Russian. Hebrew terms only where payslips use them.
- **Category colors:** base `#3B82F6`, ot125 `#F59E0B`, ot150 `#EA580C`, rest (shabbat/holiday) `#A855F7`, night `#334155`, travel `#14B8A6`.
- **Privacy:**
  - Never commit anything from `C:\Vibecodes\Netto-private`.
  - No real payslip numbers in the repo.
  - Commits use the noreply email.
  - `tools/privacy-check.ps1` must exit 0 before every push.
- **Repo visibility:** `yukomagod/netto` is public only while work is in progress. At the end of the session run `gh repo edit yukomagod/netto --visibility private --accept-visibility-change-consequences`.
- **CI is the test runner.** "Run tests" means push to `main` and run `gh run watch --exit-status` on the newest run. On failure, `gh run view --log-failed | tail -n 120`.

## Review Focus

1. **App killed during an active shift.**
   - Relaunch restores the active shift with its original start, so the elapsed time is right.
   - The Live Activity keeps counting from that start.
   - Test: Task 8 `testActiveShiftSurvivesRelaunch`.
2. **Crash mid-save or a corrupted `data.json`.** The app loads the newest valid backup instead of starting empty. Test: Task 7 `testCorruptMainFallsBackToBackup`.
3. **Edited shift overlaps another shift.** Saving is refused with a clear error, so data is never double-counted. Test: Task 8 `testOverlappingShiftRejected`.
4. **Very long shift (10, 14, 30 hours).**
   - It is never refused or flagged: there is no work limit.
   - The lock-screen card gets «Продлить» at 7 h 30 min (`staleDate`), with a fallback notification at 7 h 45 min.
   - The optional «Ты ещё на смене?» reminder fires only if the user turned it on.
   - Tests: Task 8 `testNoLengthLimit` and `testLongShiftReminderOptional`, Task 10 `testStaleDate` and `testRefreshReminderScheduled`.
5. **Shift crossing midnight, DST or a month boundary.**
   - It belongs to its start day and month.
   - Duration is real elapsed time.
   - Tests: Task 2 `testSpringForwardNight` and `testFallBackNight`, Task 6 `testShiftCrossingMonthEndCountsInStartMonth`.

---

### Task 1: Repository, project skeleton and CI that emits an unsigned IPA

**Files:**
- Create:
  - `project.yml`
  - `App/NettoApp.swift`
  - `App/Info.plist` (via XcodeGen `info:`)
  - `Widgets/NettoWidgetsBundle.swift`
  - `Shared/ShiftActivityAttributes.swift`
  - `Packages/NettoCore/Package.swift`
  - `Packages/NettoCore/Sources/NettoCore/NettoCore.swift`
  - `Packages/NettoCore/Tests/NettoCoreTests/SmokeTests.swift`
  - `AppTests/AppSmokeTests.swift`
  - `AppUITests/ScreenshotTests.swift`
  - `tools/ci/pick_sim.py`
  - `.github/workflows/ci.yml`
  - `README.md`
- Modify: git history (see Step 1).

**Interfaces:**
- Produces:
  - targets `Netto` (app), `NettoWidgets` (app extension, embedded), `NettoTests`, `NettoUITests`; local package product `NettoCore`;
  - CI artifacts `Netto-ipa` (contains `Netto.ipa`) and `screenshots`;
  - compilation condition `WIDGET_EXTENSION` on the widget target.

Steps:

- [ ] **Step 1: Privacy gate before the first push.**
  - Commits use the noreply email (`git config user.email` is set locally to `284427036+yukomagod@users.noreply.github.com`).
  - Run `powershell -ExecutionPolicy Bypass -File tools/privacy-check.ps1`. Expected: «Чисто…», exit code 0.
  - The script checks history, staged and unstaged changes against the private list `C:\Vibecodes\Netto-private\forbidden.txt`, plus commit emails and image/PDF files. Run it before every push in every task.
- [ ] **Step 2: Write the smoke tests.**
  - `SmokeTests.testCoreVersion` asserts `NettoCore.version == "0.1.0"`.
  - `AppSmokeTests.testAppLaunchesModel` asserts the app module imports `NettoCore` and `NettoCore.version` is not empty.
  - `ScreenshotTests.testLaunchScreenshot` launches the app, asserts `app.staticTexts["Netto"].waitForExistence(timeout: 10)`, and attaches `XCUIScreen.main.screenshot()` with `lifetime = .keepAlways` and name `00-launch`.
- [ ] **Step 3: Write the project.**
  - `project.yml`: iOS 17.0, Swift 5, bundle ids as in the Global Constraints.
  - The app embeds `NettoWidgets`. `INFOPLIST_KEY_NSSupportsLiveActivities: YES` on the app. The widget gets `SWIFT_ACTIVE_COMPILATION_CONDITIONS: WIDGET_EXTENSION`.
  - `Shared/` is compiled into both targets.
  - `MARKETING_VERSION 0.1.0`, `CURRENT_PROJECT_VERSION` from the environment with default `1`.
  - `NettoApp` shows `Text("Netto")`; `NettoWidgetsBundle` is an empty `WidgetBundle` for now.
- [ ] **Step 4: Write the CI** in `.github/workflows/ci.yml`. Trigger: push to `main` plus `workflow_dispatch`. Runner: newest available `macos-*` image, falling back to `macos-15`; the first run records which one exists. Steps:
  1. Select the newest Xcode (`sudo xcode-select -s "$(ls -d /Applications/Xcode_*.app | sort -V | tail -1)"`).
  2. `swift test --package-path Packages/NettoCore`.
  3. `brew install xcodegen && xcodegen generate`.
  4. `xcodebuild test` on the simulator id printed by `tools/ci/pick_sim.py`, which picks the newest available iPhone whose name contains "Pro" and does not contain "Max". Use `-resultBundlePath TestResults.xcresult`.
  5. `xcrun xcresulttool export attachments --path TestResults.xcresult --output-path screenshots`.
  6. Upload `screenshots`.
  7. Release build for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`, then `Payload/Netto.app` zipped to `Netto.ipa`.
  8. Upload `Netto-ipa` with `retention-days: 30`.
- [ ] **Step 5: Create the repo and push.** `gh repo create yukomagod/netto --public --source . --push`. Expected: the repo URL is printed.
- [ ] **Step 6: Run CI.** `gh run watch --exit-status`. Expected: success. Then `gh run download --name Netto-ipa` produces `Netto.ipa`, and `unzip -l Netto.ipa` lists both `Payload/Netto.app/Netto` and `Payload/Netto.app/PlugIns/NettoWidgets.appex/`.
- [ ] **Step 7: Commit** any CI fixes with `fix(ci): …`.

### Task 2: Core models, Israel calendar, paid minutes

**Files:**
- Create:
  - `Packages/NettoCore/Sources/NettoCore/Model/Shift.swift`
  - `Packages/NettoCore/Sources/NettoCore/Model/JobRules.swift`
  - `Packages/NettoCore/Sources/NettoCore/Model/AppData.swift`
  - `Packages/NettoCore/Sources/NettoCore/Time/IsraelCalendar.swift`
  - `Packages/NettoCore/Sources/NettoCore/Time/PaidMinutes.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/PaidMinutesTests.swift`

**Interfaces:**
- Produces, all `public`, `Codable`, `Equatable`, `Sendable`:
  - `struct Shift: Identifiable` — `id: UUID`, `start: Date`, `end: Date?` (nil = active), `breaks: [BreakPeriod]`, `note: String`, `source: ShiftSource`, `updatedAt: Date`; plus `static func manual(start:end:breakMinutes:) -> Shift`, which places one break centred on the shift midpoint.
  - `struct BreakPeriod` — `start: Date`, `end: Date?`.
  - `enum ShiftSource: String` — `timer`, `manual`, `report`.
  - `enum WeekType: String` — `fiveDay`, `sixDay`.
  - `enum RestWindowRule` — `case fixed(fridayFromMinute: Int, saturdayToMinute: Int)`.
  - `enum TravelRule` — `none`, `perWorkDay(Decimal)`, `perMonth(Decimal)`.
  - `struct OvertimePercents` — `base 100`, `ot1 125`, `ot2 150`, `rest 150`, `restOt1 175`, `restOt2 200`.
  - `struct JobRules`. Defaults:
    - `name "Работа"`, `hourlyRate` (change 02.12: `weekType` and `otTier1Minutes` were replaced by `overtimeTiers: [OvertimeTier]`, default `OvertimeTier.law` = 516 min → 125 %, 636 min → 150 %);
    - `restWindow .fixed(960, 1140)`, `holidaysAsRest true`, `nightRule true`, `weeklyOvertime true`;
    - `hashlamaMinMinutes 0`, `travel .perWorkDay(22.60)`, `otTier1Minutes 120`, `percents .standard`;
    - `employmentStart: Date?`, `hadPensionFundBefore false`;
    - `dailyGoal: DailyGoal = .hours(minutes: 516)`.
  - `enum DailyGoal` — `case hours(minutes: Int)`, `case money(Decimal)`.
  - `struct TaxProfile` — `creditPoints 2.25`, `pensionEmployeePercent 6`, `kerenEmployeePercent 0`, `applyIsraeliTax true`.
  - `struct YearMonth: Hashable, Comparable` — `year`, `month`.
  - `struct MonthExtra: Identifiable` — `month`, `title`, `amount`, `taxable`, `pensionable`.
  - `struct AppSettings` — `currencyCode "ILS"`, `onboardingDone false`, `longShiftReminderHours: Int? = nil` (nil = off).
  - `struct AppData` — `schemaVersion 1`, `job`, `tax`, `shifts`, `extras`, `settings`.
  - `struct IsraelCalendar` with `static let shared` and:
    - `func workDay(of: Date) -> Date` (start of local day);
    - `func weekStart(of: Date) -> Date` (Sunday 00:00);
    - `func minuteOfDay(_: Date) -> Int`;
    - `func weekday(_: Date) -> Int` (1 = Sun … 7 = Sat);
    - `func yearMonth(_: Date) -> YearMonth`;
    - `func monthRange(_: YearMonth) -> Range<Date>`;
    - `func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date`.
  - `enum PaidMinutes { static func minuteStarts(of: Shift, now: Date) -> [Date] }` — one `Date` per paid minute, chronological, breaks excluded, an open shift/break runs to `now`.

Steps:

- [ ] **Step 1: Write the failing tests** (`let c = IsraelCalendar.shared`):
  - `testSimpleShiftWithCentredBreak`: `Shift.manual(start: c.date(2026,11,12,8,0), end: c.date(2026,11,12,19,30), breakMinutes: 30)` gives `minuteStarts.count == 660`, and `c.date(2026,11,12,13,30)` is not contained while `c.date(2026,11,12,13,29)` is.
  - `testSpringForwardNight`: Thu 2026-03-26 22:00 → Fri 2026-03-27 06:00 local gives `count == 420`.
  - `testFallBackNight`: Sat 2026-10-24 22:00 → Sun 2026-10-25 06:00 local gives `count == 540`.
  - `testActiveShiftCountsToNow`: start 08:00, `end nil`, now 10:15 gives `135`.
  - `testWorkDayOfMidnightCrossing`: `c.workDay(of: c.date(2026,11,10,23,0)) == c.date(2026,11,10)` and `c.weekday(c.date(2026,11,14)) == 7`.
- [ ] **Step 2: Push** and confirm the tests fail to compile or fail.
- [ ] **Step 3: Implement** the types and functions above. `IsraelCalendar` uses a gregorian `Calendar` with the Jerusalem time zone and `firstWeekday = 1`. `PaidMinutes` steps by 60 s from `start` to `end`, skipping any minute that lies inside a break.
- [ ] **Step 4: Push.** Expected: the `core` step passes these 5 tests.
- [ ] **Step 5: Commit** `feat(core): models, Israel calendar, paid minutes`.

### Task 3: Rest windows (shabbat, holidays) and night detection

**Files:**
- Create:
  - `Packages/NettoCore/Sources/NettoCore/Rules/Holidays.swift`
  - `Packages/NettoCore/Sources/NettoCore/Rules/RestWindows.swift`
  - `Packages/NettoCore/Sources/NettoCore/Rules/NightRule.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/RestWindowTests.swift`

**Interfaces:**
- Consumes: `IsraelCalendar`, `RestWindowRule`, `JobRules`.
- Produces:
  - `enum Holidays { static func restDays(year: Int) -> [DateComponents]?; static let coveredYears: ClosedRange<Int> = 2026...2027 }` — the 9 rest days per year exactly as research §9 lists them (2026: 04-02, 04-08, 04-22, 05-22, 09-12, 09-13, 09-21, 09-26, 10-03; 2027: 04-22, 04-28, 05-12, 06-11, 10-02, 10-03, 10-11, 10-16, 10-23);
  - `struct RestWindows { init(rule: RestWindowRule, holidaysAsRest: Bool, calendar: IsraelCalendar); func isRest(_ minuteStart: Date) -> Bool }`. A minute is rest if it falls in Fri `fridayFromMinute` → Sat `saturdayToMinute`, or, for each holiday day `d`, in (d−1) `fridayFromMinute` → d `saturdayToMinute`;
  - `enum NightRule { static func isNightShift(_ paid: [Date], calendar: IsraelCalendar) -> Bool }` — at least 120 paid minutes in 22:00–06:00.

Steps:

- [ ] **Step 1: Write the failing tests** (rule `.fixed(960, 1140)`):
  - `testShabbatBoundaries`: Fri 2026-11-20 15:59 → false; 16:00 → true; Sat 2026-11-21 18:59 → true; 19:00 → false.
  - `testYomKippurWindow`: Sun 2026-09-20 15:59 → false; 16:00 → true; Mon 2026-09-21 18:59 → true; 19:00 → false.
  - `testRoshHashanaJoinsShabbat`: Sun 2026-09-13 12:00 → true; 19:30 → false.
  - `testHolidaysOff`: with `holidaysAsRest false`, Mon 2026-09-21 10:00 → false.
  - `testNightNeedsTwoHours`: paid minutes 20:30–22:59 (149 min, 59 of them in the window) → false; 21:00–23:59 (179 min, 119 in the window) → false; 21:00–00:00 (180 min, 120 in the window) → true.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement** as specified. `restDays` returns nil outside `coveredYears`.
- [ ] **Step 4: Push**; expect the 5 tests to pass.
- [ ] **Step 5: Commit** `feat(core): shabbat/holiday windows, night rule`.

### Task 4: Day split (daily and rest tiers), weekly overtime, hashlama

**Files:**
- Create:
  - `Packages/NettoCore/Sources/NettoCore/Calc/PayCategory.swift`
  - `Packages/NettoCore/Sources/NettoCore/Calc/DaySplitter.swift`
  - `Packages/NettoCore/Sources/NettoCore/Calc/WeeklyOvertime.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/DaySplitterTests.swift`

**Interfaces:**
- Consumes: `PaidMinutes`, `RestWindows`, `NightRule`, `JobRules`.
- Produces:
  - `enum PayCategory: String, Codable, CaseIterable` — `base`, `ot125`, `ot150`, `rest150`, `rest175`, `rest200`, `hashlama`, `travel`, `extra`;
  - `struct DaySplit: Equatable` — `day: Date`, `minutes: [PayCategory: Int]`, `shiftIDs: [UUID]`, `isNight: Bool`;
  - `enum DaySplitter { static func split(_ shifts: [Shift], rules: JobRules, now: Date, calendar: IsraelCalendar) -> [DaySplit] }`, sorted by day;
  - `enum WeeklyOvertime { static func apply(_ days: [DaySplit], rules: JobRules, calendar: IsraelCalendar) -> [DaySplit] }`.

  Rules:
  - The norm in minutes is 420 for a night day; otherwise 516 for `fiveDay`, and for `sixDay` 420 on Friday and 480 on other days.
  - The c-th paid minute of the day (all shifts of that work day, chronological) gets tier 0 if c ≤ norm, tier 1 if c ≤ norm + `otTier1Minutes`, else tier 2.
  - A rest minute maps tier 0/1/2 to rest150/rest175/rest200; any other minute maps to base/ot125/ot150.
  - Weekly overtime: within each Sun–Sat week, after 2,520 `base` minutes, the later `base` minutes move to ot125 (the first 120 of them) and then to ot150.
  - Hashlama: a shift whose paid minutes are under `hashlamaMinMinutes` adds the difference to `hashlama` on its day.

Steps:

- [ ] **Step 1: Write the failing tests** (rate does not matter here):
  - `testLongWeekday`: Thu 2026-11-12 08:00–19:30 with a 30 min break → `[.base: 516, .ot125: 120, .ot150: 24]`.
  - `testShabbatOvertime`: Sat 2026-11-14 06:00–18:00, no break → `[.rest150: 516, .rest175: 120, .rest200: 84]`.
  - `testNightShiftNorm`: Tue 2026-11-10 22:00 → Wed 06:00, 30 min break → `[.base: 420, .ot125: 30]`, `isNight == true`, `day` = Tue.
  - `testTwoShiftsSameDayCombine`: Mon 2026-11-09 06:00–12:00 and 14:00–18:00 → `[.base: 516, .ot125: 84]`.
  - `testWeeklyOvertime`: Sun–Thu 2026-11-15…19, each 08:00–16:36 → Thu `[.base: 456, .ot125: 60]`, other days `[.base: 516]`.
  - `testSixDayFriday`: `sixDay`, Fri 2026-11-13 08:00–16:00 → `[.base: 420, .ot125: 60]`.
  - `testHashlama`: min 240, Mon 08:00–10:30 → `[.base: 150, .hashlama: 90]`.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement** the rules above.
- [ ] **Step 4: Push**; expect the 7 tests to pass.
- [ ] **Step 5: Commit** `feat(core): daily/rest tiers, weekly overtime, hashlama`.

### Task 5: Law params 2026 with official sources, tax calculator, pension eligibility

**Files:**
- Create:
  - `Packages/NettoCore/Sources/NettoCore/Law/LegalFacts.swift`
  - `Packages/NettoCore/Sources/NettoCore/Law/YearParams.swift`
  - `Packages/NettoCore/Sources/NettoCore/Law/Israel2026.swift`
  - `Packages/NettoCore/Sources/NettoCore/Law/TaxCalculator.swift`
  - `Packages/NettoCore/Sources/NettoCore/Law/PensionEligibility.swift`
  - `Packages/NettoCore/Sources/NettoCore/Calc/Money.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/TaxTests.swift`

**Interfaces:**
- Produces:
  - `struct SourceRef` — `title: String`, `url: URL`, `official: Bool`.
  - `enum LegalTopic: String, CaseIterable` — `incomeTax`, `bituachLeumi`, `pension`, `minimumWage`, `travel`, `hours`, `night`, `restDays`, `holidays`, `havraa`, `sick`, `vacation`.
  - `struct LegalFact: Identifiable` — `id: String`, `topic`, `title`, `value`, `effective`, `sources: [SourceRef]`, `verified: Bool`. Fact ids: `tax_brackets`, `credit_point`, `bl_health`, `pension`, `pension_credit`, `minimum_wage`, `travel`, `hours_overtime`, `night`, `rest_days`, `holidays`, `havraa`, `sick`, `vacation`.
  - `struct TaxBracket` — `upTo: Decimal?`, `rate: Decimal`.
  - `struct YearParams`:
    - `year`, `incomeTaxBrackets` (monthly), `surtaxThreshold 60130`, `surtaxRate 0.03`, `creditPointValue 242`;
    - `blReducedThreshold 7703`, `blMaxIncome 51910`;
    - `blEmployee (0.0104, 0.07)`, `health (0.0323, 0.0517)`, `blEmployer (0.0451, 0.076)`;
    - `pensionEmployee 0.06`, `pensionEmployer 0.065`, `severance 0.06`, `pensionBaseCap 13769`;
    - `pensionCreditRate 0.35`, `pensionCreditMaxShare 0.07`, `pensionCreditSalaryCap 9700`;
    - `minimumHourly(for: YearMonth) -> Decimal` (35.40 from 2026-04, 34.32 before), `travelDailyMax 22.60`, `havraaDaily 451.50`;
    - `facts: [LegalFact]`.
  - `enum LawParams { static func params(for year: Int) -> (params: YearParams, isFallback: Bool) }` — 2026 → (2026, false); 2027 → (2026, true); before 2026 → (2026, true).
  - `struct Deductions: Equatable` — `incomeTax`, `bituachLeumi`, `health`, `pensionEmployee`, `keren`, `pensionCredit`, `creditPointsValue`.
  - `struct EmployerContributions: Equatable` — `pension`, `severance`, `bituachLeumi`.
  - `enum TaxCalculator { static func compute(taxable: Decimal, pensionBase: Decimal, pensionActive: Bool, profile: TaxProfile, params: YearParams) -> (Deductions, EmployerContributions) }`:
    - income tax = max(0, bracketTax − creditPoints × 242 − 0.35 × min(employee pension, 0.07 × min(pensionBase, 9700)));
    - BL and health on `min(taxable, 51910)`, split at 7703;
    - pension base capped at 13769.
  - `enum PensionEligibility { static func firstPensionMonth(employmentStart: Date, hadFundBefore: Bool, calendar: IsraelCalendar) -> YearMonth }` — the start month + 6, or the start month if `hadFundBefore`.
  - `enum Money { static func round2(_: Decimal) -> Decimal; static func amount(minutes: Int, rate: Decimal, percent: Decimal) -> Decimal }` — half-up.

Steps:

- [ ] **Step 1: Write the failing tests:**
  - `testRound2HalfUp`: `Money.round2(64.965) == 64.97`; `Money.amount(minutes: 450, rate: 45, percent: 150) == 506.25`.
  - `testTaxExample`: taxable 10393.75, pension base 7560, active, profile default → incomeTax 491.49, bituachLeumi 268.46, health 387.92, pensionEmployee 453.60, pensionCredit 158.76; employer pension 491.40, severance 453.60, bituachLeumi 551.90.
  - `testLowIncomeNoTax`: taxable 5000, pension inactive → incomeTax 0, bituachLeumi 52.00, health 161.50, pensionEmployee 0; employer bituachLeumi 225.50.
  - `testPensionEligibility`: start 2026-05-01, no fund → 2026-11; start 2026-05-15 → 2026-11; with fund → 2026-05.
  - `testFallback`: `params(for: 2027).isFallback == true`; `minimumHourly(for: 2026-03) == 34.32`; `(for: 2026-04) == 35.40`.
  - `testEveryFactHasHttpsSource`: every fact has at least one source, every URL scheme is `https`, and each `LegalTopic` has at least one fact.
- [ ] **Step 2: Collect official links.**
  - Pick the most official reachable URL for each topic (gov.il, taxes.gov.il, btl.gov.il, the official text of the law or צו הרחבה; a Kol-Zchut page as the "простым языком" source). Start from the URLs in research «Источники».
  - Check each with `curl -s -o /dev/null -w "%{http_code} %{url_effective}\n" -L "<url>"`; it must end in 200.
  - A topic with no official page gets `official: false` on its only source.
  - Facts that research marks UNVERIFIED get `verified: false`.
- [ ] **Step 3: Push**; expect failures.
- [ ] **Step 4: Implement** the values from research §1–§9, the facts with the checked links, and the calculator.
- [ ] **Step 5: Push**; expect the 6 tests to pass.
- [ ] **Step 6: Commit** `feat(core): 2026 law params with sources, tax calculator, pension eligibility`.

### Task 6: Month calculator

**Files:**
- Create: `Packages/NettoCore/Sources/NettoCore/Calc/MonthCalculator.swift`
- Test: `Packages/NettoCore/Tests/NettoCoreTests/MonthCalculatorTests.swift`

**Interfaces:**
- Consumes: `DaySplitter`, `WeeklyOvertime`, `TaxCalculator`, `LawParams`, `PensionEligibility`, `Money`.
- Produces:
  - `struct PayLine: Equatable, Identifiable` — `id: PayCategory`/`String`, `category`, `minutes: Int?`, `rate: Decimal?`, `percent: Decimal?`, `amount: Decimal`, `title: String`, `formula: String`, `shiftIDs: [UUID]`, `factID: String?`.
  - `struct MonthResult: Equatable` — `month`, `lines: [PayLine]`, `gross`, `taxable`, `pensionBase`, `pensionActive: Bool`, `deductions`, `net`, `employer`, `paramsYear`, `paramsAreFallback`.
  - `enum MonthCalculator { static func calculate(month: YearMonth, data: AppData, now: Date, calendar: IsraelCalendar = .shared) -> MonthResult }`.
  - `enum ShiftProjection` (file `Calc/ShiftProjection.swift`):
    - `static func earned(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Decimal` — pay so far for the shift's work day (travel excluded);
    - `static func goalReachedAt(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Date?` — for `.hours(m)` the moment paid minutes reach `m`; for `.money(x)` it steps minute by minute from `now` with the current tier and rest rules, up to 24 h ahead, and returns the end of the minute where earned ≥ x. Nil if not reached within 24 h. A break in progress means projection continues from `now`.

  Rules:
  - Split all shifts from 7 days before to 7 days after the month, apply weekly overtime, keep the days inside the month.
  - One line per non-zero category in `PayCategory` order. The amount comes from `Money.amount`. The formula looks like `"25,7 ч × 45 ₪ × 100%"`.
  - Travel per work day with paid minutes > 0, or the monthly amount. Extras become lines.
  - Pension base = (base + rest150 + hashlama minutes) at 100% plus pensionable extras.
  - `pensionActive` = no `employmentStart`, or the month ≥ `firstPensionMonth`.
  - With `applyIsraeliTax == false`, deductions are zero and net = gross.

Steps:

- [ ] **Step 1: Write the failing tests** (data: rate 45, `fiveDay`, travel `.perWorkDay(20)`, credit 2.25, no `employmentStart`; shifts with 30 min breaks: Sun 2026-11-08 08:00–17:00, Mon 11-09 08:00–17:30, Thu 11-12 08:00–19:30, Sat 11-14 10:00–18:00):
  - `testNovemberExample`:
    - lines `base 1156.50`, `ot125 135.00`, `ot150 27.00`, `rest150 506.25`, `travel 80.00`;
    - gross 1904.75, pensionBase 1494.00;
    - deductions: incomeTax 0, bituachLeumi 19.81, health 61.52, pensionEmployee 89.64;
    - net 1733.78; employer pension 97.11.
  - `testShiftCrossingMonthEndCountsInStartMonth`: Mon 2026-11-30 22:00 → Tue 12-01 06:00 counts in November only; December has no lines.
  - `testPensionWaiting`: `employmentStart` 2026-05-01, no fund → October result `pensionActive == false`, November `true`.
  - `testNonIsraeliTax`: `applyIsraeliTax false` → `net == gross`.
  - `testGoalHours`: active shift from 08:00, no breaks, goal `.hours(516)`, now 10:00 → `goalReachedAt` 16:36.
  - `testGoalMoney`: same shift, rate 45, goal `.money(450)` → 17:44 (516 min regular = 387; 63 more at 0.9375 ₪/min → 68 min).
  - `testEarnedSoFar`: start 08:00, now 17:06 (546 paid min) → `earned` 415.13.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push**; expect the 7 tests to pass.
- [ ] **Step 5: Commit** `feat(core): month calculator, shift projection to the daily goal`.

### Task 7: JSON store with backups, provisioning-profile expiry

**Files:**
- Create:
  - `Packages/NettoCore/Sources/NettoCore/Storage/JSONFileStore.swift`
  - `Packages/NettoCore/Sources/NettoCore/Signing/ProvisioningProfile.swift`
- Test:
  - `Packages/NettoCore/Tests/NettoCoreTests/StoreTests.swift`
  - `Packages/NettoCore/Tests/NettoCoreTests/ProvisioningTests.swift`

**Interfaces:**
- Produces:
  - `final class JSONFileStore` with `init(directory: URL)`:
    - `func load() -> AppData?` — `data.json`, then `data.1.json` … `data.3.json`; the first that decodes wins;
    - `func save(_: AppData) throws` — rotate 2→3, 1→2, main→1, then an atomic write of `data.json`;
    - `func export(to: URL) throws`.
  - `enum ProvisioningProfile { static func expirationDate(fromMobileProvision: Data) -> Date? }` — reads the XML plist between `<?xml` and `</plist>` and returns `ExpirationDate`.

Steps:

- [ ] **Step 1: Write the failing tests:**
  - `testRoundTrip`: save then load gives equal `AppData`.
  - `testCorruptMainFallsBackToBackup`: two saves, then `data.json` overwritten with `"{oops"`, then load returns the second-last saved data.
  - `testKeepsThreeBackups`: five saves leave exactly `data.json`, `data.1.json`, `data.2.json`, `data.3.json`.
  - `testExpiration`: binary junk + a plist with `<key>ExpirationDate</key><date>2026-12-09T10:00:00Z</date>` + junk → that date; no plist → nil.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push**; expect the 4 tests to pass.
- [ ] **Step 5: Commit** `feat(core): json store with backups, profile expiry parser`.

### Task 8: App model (shift lifecycle, persistence, validation)

**Files:**
- Create: `App/AppModel.swift`, `App/Clock.swift`
- Test: `AppTests/AppModelTests.swift`

**Interfaces:**
- Consumes: `AppData`, `JSONFileStore`, `MonthCalculator`, `IsraelCalendar`.
- Produces:
  - `protocol Clock { var now: Date { get } }` with `SystemClock` and a test `FixedClock`.
  - `@Observable @MainActor final class AppModel`:
    - `static var shared: AppModel!`;
    - `init(store: JSONFileStore, clock: Clock)`;
    - `private(set) var data: AppData`;
    - `var activeShift: Shift?`;
    - `func startShift()`, `func endShift()`, `func toggleBreak()`, `func setActiveStart(_ date: Date)`;
    - `func save(_ shift: Shift) throws(ShiftError)`, `func delete(_ id: UUID)`;
    - `func month(_ ym: YearMonth) -> MonthResult`;
    - `var longShiftReminderDate: Date?` — active start + `longShiftReminderHours`, nil when the setting is off or no shift runs;
    - `func update(job: JobRules)`, `func update(tax: TaxProfile)`, `func update(settings: AppSettings)`.
  - `enum ShiftError: Error` — `overlaps(UUID)`, `endBeforeStart`. There is no length limit.
  - Every mutation saves through the store with a 0.5 s debounce, plus `flush()`, which the app calls on `.background`.

Steps:

- [ ] **Step 1: Write the failing tests** (`FixedClock`, temp directory store):
  - `testActiveShiftSurvivesRelaunch`: start at 08:00, `flush()`, a new `AppModel` on the same directory → `activeShift?.start == 08:00`.
  - `testOverlappingShiftRejected`: existing 08:00–17:00; saving 16:00–20:00 the same day throws `.overlaps`.
  - `testNoLengthLimit`: saving a 30 h manual shift (2026-11-01 06:00 → 11-02 12:00) succeeds.
  - `testLongShiftReminderOptional`: start 08:00 → `longShiftReminderDate == nil`; after `update(settings:)` with `longShiftReminderHours 14` → 22:00.
  - `testBreakToggle`: start 08:00, toggle at 12:00 and 12:30, end at 17:00 → `PaidMinutes` count 510.
  - `testEditFreeAndUnlimited`: editing a shift from 3 months ago saves and `updatedAt` changes.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push**; expect the 6 tests to pass.
- [ ] **Step 5: Commit** `feat(app): app model with lifecycle, validation, persistence`.

### Task 9: Screens — Today, Shifts, Pay, Settings, Laws (per mockups)

**Files:**
- Create:
  - `App/Views/RootTabView.swift`
  - `App/Views/Theme.swift`
  - `App/Views/Today/TodayView.swift`
  - `App/Views/Today/ShiftRing.swift`
  - `App/Views/Shifts/ShiftsView.swift`
  - `App/Views/Shifts/ShiftEditSheet.swift`
  - `App/Views/Pay/PayView.swift`
  - `App/Views/Settings/SettingsView.swift`
  - `App/Views/Settings/LawsView.swift`
  - `App/DemoData.swift`
- Modify: `App/NettoApp.swift`, `AppUITests/ScreenshotTests.swift`

**Interfaces:**
- Consumes: `AppModel`, `MonthResult`, `LawParams.params(for:).facts`.
- Produces:
  - accessibility identifiers `startShiftButton`, `endShiftButton`, `breakButton`, `ringElapsed`, `earnedNow`, `nextEventText`, `monthNet`, `shiftRow-<uuid>`, `lawFact-<id>`;
  - launch arguments `-demoScenario active|idle` (seeds `DemoData` into an in-memory temp store) and `-forceTheme light|dark`.

Look: the canvas artboards Main, Shifts (list part), ShiftEdit, Pay, Settings (без «Оформления» — Plan 2).
- The ring is the daily goal: 100 % = `goalReachedAt − start` for a running shift, using `ShiftProjection`. The filled part is coloured by the categories of time worked so far.
- The caption is «до цели H:MM», or «Цель выполнена · +H:MM» once the goal is passed.
- The hint line names the next rate change («В 16:36 ставка станет 125%»).
- Settings gets «Цель на день» (часы / ₪) and «Напомнить, если смена длиннее…» (off by default).
- Accessibility id `goalCaption`.
- **Launch** (`App/Views/Launch/LaunchView.swift`), cold start only, ≤ 1.2 s, tap to skip, timeline as on the canvas artboard Launch:
  - the ring draws in category segments (`trim` animation), ₪ springs in, «Netto» fades up;
  - the logo shrinks into the header while the Today cards slide up staggered;
  - the Today ring animates from 0 to its value and the earned number counts up;
  - `.sensoryFeedback` when the ring closes;
  - `accessibilityReduceMotion` gives a plain fade;
  - launch argument `-skipLaunchAnimation` makes UI tests deterministic.
- **App icon:** `tools/ci/make_icon.swift` draws a 1024 px PNG (ring segments + ₪) with CoreGraphics into `App/Assets.xcassets/AppIcon.appiconset` before `xcodegen`. The CI runs it.
- Extra UI test `testLaunchAnimationLandsOnToday`: without the skip flag, `ringElapsed` or `startShiftButton` exists within 3 s. Pay lines open to their formula and a link «Правило →» to `LawsView` scrolled to `factID`. In `LawsView` each source is a `Link` labelled «Официальный документ» or «Простым языком», with a «не подтверждено» badge when `verified == false`. The 2027 fallback shows a banner «Ставки 2027 ещё не опубликованы — считаем по 2026».

Steps:

- [ ] **Step 1: Write the UI tests:**
  - `testTodayActiveLightDark`: `-demoScenario active` → `ringElapsed` exists; screenshots `01-today-light` and `02-today-dark`.
  - `testStartStopIdle`: `idle` → tap `startShiftButton` → `endShiftButton` exists → tap it → `startShiftButton` exists.
  - `testPayShowsNet`: Pay tab → `monthNet` exists; screenshot `03-pay`.
  - `testShiftEditLivePreview`: open the first `shiftRow-*`, then `+15` on end → the total label changes; screenshot `04-edit`.
  - `testLawsLinks`: Settings → «Законы и ставки» → `lawFact-tax_brackets` exists and has a link «Официальный документ»; screenshot `05-laws`.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement** the views.
- [ ] **Step 4: Push**; expect all UI tests to pass. Download `screenshots` and check each PNG against its artboard: layout, no clipped text, dark mode readable.
- [ ] **Step 5: Commit** `feat(app): today, shifts, pay, settings, laws screens`.

### Task 10: Live Activity, Dynamic Island, lock-screen buttons, 8 h refresh

**Files:**
- Create:
  - `Shared/ShiftActivityAttributes.swift` (fill in)
  - `Shared/ShiftActivityViews.swift`
  - `Shared/ShiftIntents.swift`
  - `Widgets/ShiftLiveActivity.swift`
  - `App/LiveActivity/LiveActivityController.swift`
  - `App/Notifications/NotificationScheduler.swift`
- Modify: `App/AppModel.swift` (hooks), `App/NettoApp.swift`, `AppUITests/ScreenshotTests.swift`
- Test: `AppTests/LiveActivityPlanTests.swift`

**Interfaces:**
- Consumes: `AppModel` (start, end, toggleBreak, activeShift), `JobRules`.
- Produces:
  - `struct ShiftActivityAttributes: ActivityAttributes` — `jobName: String`, `currencyCode: String`; `ContentState` — `displayStart: Date` (start + paused time), `pausedAt: Date?`, `goalAt: Date?`, `overtimeAt: Date`, `earnedAt: Date`, `earned: Decimal`, `rateLabel: String`.
  - `struct ExtendActivityIntent: LiveActivityIntent` — ends the current activity and requests a new one with the same state.
  - `struct ShiftLockScreenView: View` (shared; used by the widget and by the `-demoScenario liveActivity` preview).
  - `struct EndShiftIntent: LiveActivityIntent` and `struct ToggleBreakIntent: LiveActivityIntent`. `perform()` calls `AppModel.shared` under `#if !WIDGET_EXTENSION`.
  - `enum LiveActivityPlan`:
    - `static func contentState(for: Shift, rules: JobRules, now: Date) -> ShiftActivityAttributes.ContentState`;
    - `static func staleDate(activityStartedAt: Date) -> Date` (+7 h 30 min);
    - `static func refreshReminderDate(activityStartedAt: Date) -> Date` (+7 h 45 min).
  - `final class LiveActivityController` — `start`, `update`, `end`, and `restartIfOlderThan(hours: 7)` on app activation.
  - `final class NotificationScheduler` — `scheduleRefreshReminder(at:)`, `cancelRefreshReminder()`, `scheduleSigningReminder(expiry:)`.

Behaviour:
- Lock screen: «Смена · {job}», «с HH:mm», `Text(timerInterval: displayStart...Date.distantFuture, pauseTime: pausedAt)`, «к HH:mm заработано X ₪», `ProgressView(timerInterval: displayStart...goalAt)` with a «до цели» countdown, and «Перерыв» / «Закончить» buttons bound to the intents. When `context.isStale`, a «Продлить» button bound to `ExtendActivityIntent` is shown.
- Every request and update passes `staleDate`. The dismissal policy keeps an ended card for the iOS maximum. Opening the app restarts an activity older than 7 h.
- Dynamic Island: compact leading — an icon; compact trailing — the timer; expanded — timer, earned, the two buttons.

Steps:

- [ ] **Step 1: Write the failing tests:**
  - `testContentState`: start 08:00, break 12:00–12:30, now 13:00, goal `.hours(516)` → `displayStart` 08:30, `overtimeAt` 17:06, `goalAt` 17:06, `earned` 202.50 at rate 45.
  - `testStaleDate`: activity started 08:00 → 15:30.
  - `testRefreshReminderScheduled`: activity started 08:00 → reminder date 15:45.
  - UI test `testLiveActivityPreview`: `-demoScenario liveActivity` renders `ShiftLockScreenView`; screenshot `06-lockscreen`.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement.** Request notification permission on the first `startShift`.
- [ ] **Step 4: Push**; expect the tests to pass and screenshot `06-lockscreen` to match the LockScreen artboard.
- [ ] **Step 5: Commit** `feat: live activity, dynamic island, lock-screen buttons, 8h refresh`.

### Task 11: Signing monitor

**Files:**
- Create: `App/Signing/SigningMonitor.swift`
- Modify: `App/Views/Settings/SettingsView.swift`, `App/Views/Today/TodayView.swift`
- Test: `AppTests/SigningMonitorTests.swift`

**Interfaces:**
- Consumes: `ProvisioningProfile.expirationDate`, `NotificationScheduler.scheduleSigningReminder`.
- Produces: `@Observable final class SigningMonitor`:
  - `init(profileData: Data?, clock: Clock)`;
  - `var expiresAt: Date?`;
  - `var daysLeft: Int?`;
  - `var showBanner: Bool` (≤ 2 days);
  - `func scheduleReminder(using: NotificationScheduler)` (expiry − 24 h).

  The Today banner says «Подпись истекает через N дн. — открой AltStore» and has a button that opens `altstore://`. Settings has a row «Подпись до {date}».

Steps:

- [ ] **Step 1: Write the failing tests** (`now` 2026-12-07 10:00, expiry 2026-12-09 10:00):
  - `testBanner`: `daysLeft == 2`, `showBanner == true`.
  - `testNoProfile`: nil data → `expiresAt == nil`, `showBanner == false`.
- [ ] **Step 2: Push**; expect failures.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push**; expect the tests to pass.
- [ ] **Step 5: Commit** `feat(app): signing expiry monitor`.

### Task 12: Install guide, PC update script, end-of-session

**Files:**
- Create: `docs/install-iphone.md`, `tools/netto-update.ps1`
- Modify: `README.md`

**Interfaces:**
- Consumes: the CI artifact `Netto-ipa`.
- Produces: `tools/netto-update.ps1 [-Dest <folder>]`:
  - takes the newest successful `ci.yml` run on `main` of `yukomagod/netto` (`gh run list … --json databaseId`);
  - downloads `Netto-ipa` into a temp folder;
  - copies `Netto.ipa` to `$env:USERPROFILE\iCloudDrive\Netto` if that exists, else `$env:USERPROFILE\Downloads\Netto`;
  - prints the path and the build number.

Steps:

- [ ] **Step 1: Write the guide** (Russian), following spec §14 point by point:
  - official links for iTunes and iCloud from apple.com, and for AltServer from faq.altstore.io;
  - Developer Mode, trusting the profile, Background Refresh in AltStore, launching AltServer at startup;
  - first install from «Файлы»;
  - updating with `netto-update.ps1`;
  - what to do when the signing banner shows.
- [ ] **Step 2: Write `netto-update.ps1`.**
- [ ] **Step 3: Verify the script.** Run `powershell -ExecutionPolicy Bypass -File tools/netto-update.ps1 -Dest $env:TEMP\netto-check`. Expected: `Netto.ipa` exists there, larger than 1 MB, and the build number matches the latest run.
- [ ] **Step 4: Commit and push** `docs: iPhone install + update script`. Final CI is green.
- [ ] **Step 5: End of session.** `gh repo edit yukomagod/netto --visibility private --accept-visibility-change-consequences`; `gh repo view yukomagod/netto --json visibility` shows `PRIVATE`.

---

## Next plans (written when this one ships)

- **Plan 2 — Screens and settings per mockups:**
  - Shifts calendar with category dots and planned shifts;
  - Onboarding wizard (7 steps);
  - Оформление: theme, accent, 8 currencies plus any ISO;
  - shabbat by sunset;
  - absences (vacation, sick, holiday, miluim) with pay rules;
  - month extras;
  - seniority rights: havra'a after 12 months, holiday-pay eligibility, sick and vacation accrual;
  - daily auto-backup to a chosen folder (security-scoped bookmark);
  - CSV export and share.
- **Plan 3 — AI check:**
  - Claude Messages client over URLSession (`claude-opus-5-5`, structured outputs, server fallbacks, refusal handling), key in Keychain;
  - payslip and attendance schemas (spec §11);
  - reconciliation engine with root-cause grouping and the tolerances from spec §11;
  - Check screen and history;
  - «Подробнее» and the Hebrew letter;
  - fill-from-report;
  - privacy screen;
  - a live test on the user's real payslip only with their key or consent.
