# Проверка перед push: в истории git нет личных данных и файлов документов.
# Шаблоны лежат ВНЕ репозитория: C:\Vibecodes\Netto-private\forbidden.txt (по одному на строку).
# Код выхода: 0 — чисто, 1 — найдено, 2 — нет файла шаблонов.
param(
    [string]$Patterns = (Join-Path $PSScriptRoot '..\..\Netto-private\forbidden.txt')
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

if (-not (Test-Path -LiteralPath $Patterns)) {
    Write-Host "Нет файла шаблонов: $Patterns"
    exit 2
}
$pats = @(Get-Content -LiteralPath $Patterns -Encoding UTF8 | Where-Object { $_.Trim() -ne '' })

$text = ((git log -p --all) + (git diff --cached) + (git diff)) -join "`n"
$problems = @()

for ($i = 0; $i -lt $pats.Count; $i++) {
    if ($text.Contains($pats[$i])) {
        # Сам шаблон не печатаем, чтобы не светить его в логах.
        $problems += "найден шаблон №$($i + 1) из forbidden.txt"
    }
}

$emails = @(git log --all --format='%ae%n%ce' | Sort-Object -Unique)
foreach ($e in $emails) {
    if ($e -and $e -notmatch 'users\.noreply\.github\.com$' -and $e -ne 'noreply@anthropic.com') {
        $problems += "в коммитах личный email (не noreply)"
        break
    }
}

$docs = @(git log --all --name-only --format='' | Where-Object { $_ -match '\.(png|jpe?g|heic|pdf)$' -and $_ -notmatch '^docs/img/' } | Sort-Object -Unique)
if ($docs.Count -gt 0) {
    $problems += "в истории есть файлы изображений/PDF вне docs/img: $($docs.Count) шт."
}

if ($problems.Count -gt 0) {
    Write-Host "ПРОВЕРКА НЕ ПРОЙДЕНА:"
    $problems | ForEach-Object { Write-Host " - $_" }
    exit 1
}
Write-Host "Чисто: личных данных и документов в истории нет."
exit 0
