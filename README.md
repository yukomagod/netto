# Netto

Учёт смен и проверка зарплаты в Израиле для iPhone. Каждую смену можно начать и закончить одним нажатием, а живой таймер виден на экране блокировки. Приложение считает брутто и нетто по закону 2026 года, а ИИ сверяет тлуш и отчёт часов с этим расчётом.

- Дизайн: `docs/superpowers/specs/2026-12-02-netto-design.md`
- План v0.1: `docs/superpowers/plans/2026-12-02-netto-foundation.md`
- Факты о законе и налогах с источниками: `docs/research/israel-payroll-2026.md`

## Сборка

Проект Xcode генерируется из `project.yml` (XcodeGen). Сборку, тесты, скриншоты экранов и неподписанный `Netto.ipa` делает GitHub Actions на macOS (`.github/workflows/ci.yml`).

Установку на iPhone через AltStore описывает `docs/install-iphone.md` (появится в задаче 12).
