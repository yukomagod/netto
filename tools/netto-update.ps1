# Скачивает свежую сборку Netto из GitHub Actions и кладёт Netto.ipa туда, где её видно на iPhone
# (iCloud Drive\Netto, иначе Загрузки\Netto). Дальше: AltStore → My Apps → «+» → Netto.ipa.
param(
    [string]$Dest = '',
    [string]$Repo = 'yukomagod/netto',
    # Ставим только проверенное: по умолчанию сборки из main. Тестовая ветка: -Branch feat/v0.1
    [string]$Branch = 'main'
)
$ErrorActionPreference = 'Stop'

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw 'Нужен GitHub CLI (gh): winget install GitHub.cli, затем gh auth login'
}

if (-not $Dest) {
    $icloud = Join-Path $env:USERPROFILE 'iCloudDrive'
    if (Test-Path -LiteralPath $icloud) {
        $Dest = Join-Path $icloud 'Netto'
    } else {
        $Dest = Join-Path $env:USERPROFILE 'Downloads\Netto'
    }
}

$listArgs = @('run', 'list', '--repo', $Repo, '--workflow', 'ci.yml', '--status', 'success',
              '--limit', '1', '--json', 'databaseId,number,headBranch,createdAt')
if ($Branch) { $listArgs += @('--branch', $Branch) }
$runs = @(gh @listArgs | ConvertFrom-Json)
if ($runs.Count -eq 0) { throw "Нет успешных сборок в $Repo на ветке '$Branch'. Другая ветка: -Branch <имя>" }
$run = $runs[0]

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('netto-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    gh run download $run.databaseId --repo $Repo --name Netto-ipa --dir $tmp
    $ipa = Join-Path $tmp 'Netto.ipa'
    if (-not (Test-Path -LiteralPath $ipa)) { throw 'В сборке нет Netto.ipa' }
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    $target = Join-Path $Dest 'Netto.ipa'
    Copy-Item -LiteralPath $ipa -Destination $target -Force
    $sizeMb = [math]::Round((Get-Item -LiteralPath $target).Length / 1MB, 1)
    Write-Host "Готово: $target ($sizeMb МБ), сборка №$($run.number) от $($run.createdAt), ветка $($run.headBranch)"
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
