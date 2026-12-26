# health-check-tests.ps1
# Regressionsreihe fuer drei Stellen in health-check.ps1 (seit 6.7): der Memory-Ordner des Werkzeugs bei
# Leerzeichen, Punkt oder Umlaut im Repo-Pfad und ohne USERPROFILE (Mac), und das Anlagedatum einer Datei mit
# Umlaut im Namen, dazu die Kernliste mit den Regelmodulen. Ausgefuehrt werden die Zeilen aus health-check.ps1 selbst, keine Abschrift. Schreibt nur in
# ein Wegwerf-Repo im Temp-Ordner. ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7.
# Aufruf: pwsh -NoProfile -File health-check-tests.ps1 [-Exe powershell]   Exit 0 = alle gruen.
param([string]$Exe = '')
if ($Exe) { & $Exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath; exit $LASTEXITCODE }

$text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'health-check.ps1'))
$ok = 0; $fail = 0
function Pruefe([string]$name, [bool]$gut, [string]$ist) {
    if ($gut) { $script:ok++ } else { $script:fail++; "FAIL [$name] ist: $ist" }
}
$temp = [IO.Path]::GetTempPath().TrimEnd('\', '/')
$umlaut = [string][char]0x00C4

# --- Memory-Ordner ---------------------------------------------------------------------------
$block = [regex]::Match($text, '(?ms)^\$memBasis =.*?^\$memPath =[^\r\n]*').Value
Pruefe 'Zeilen zum Memory-Ordner gefunden' ([bool]$block) 'nicht gefunden'
function Get-MemPfad([string]$repo, [string]$profil, [string]$heim) {
    $altP = $env:USERPROFILE; $altH = $env:HOME
    try {
        $env:USERPROFILE = $profil; $env:HOME = $heim
        . ([scriptblock]::Create($block))
        return $memPath
    } finally { $env:USERPROFILE = $altP; $env:HOME = $altH }
}
function Get-Soll([string]$basis, [string]$ordner) {
    return (Join-Path (Join-Path (Join-Path (Join-Path $basis '.claude') 'projects') $ordner) 'memory')
}
$p = Join-Path $temp 'profil'; $h = Join-Path $temp 'heim'
$i = Get-MemPfad 'C:\Leo' $p $h
Pruefe 'einfacher Pfad' ($i -ceq (Get-Soll $p 'C--Leo')) $i
$i = Get-MemPfad ('C:\Mein Ordner\' + $umlaut + 'pfel 2.0') $p $h
Pruefe 'Leerzeichen, Umlaut und Punkt' ($i -ceq (Get-Soll $p 'C--Mein-Ordner--pfel-2-0')) $i
$i = Get-MemPfad '/Users/beispiel/leo' '' $h
Pruefe 'ohne USERPROFILE gilt HOME' ($i -ceq (Get-Soll $h '-Users-beispiel-leo')) $i

# --- Anlagedatum bei Umlaut im Dateinamen ----------------------------------------------------
$block2 = [regex]::Match($text, '(?ms)^\$prevEnc = \[Console\]::OutputEncoding\r?\ntry \{\r?\n    \[Console\]::OutputEncoding = New-Object[^\r\n]*\r?\n    \$logOut.*?^if \(\$logCode -eq 0\) \{.*?^\}').Value
Pruefe 'Zeilen zum Anlagedatum gefunden' ([bool]$block2) 'nicht gefunden'
$repo = Join-Path $temp ('health-check-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $repo | Out-Null
try {
    & git -C $repo init -q 2>&1 | Out-Null
    foreach ($e in @(@('user.name', 'Test'), @('user.email', 'test@example.com'), @('core.hooksPath', 'keine'), @('commit.gpgsign', 'false'))) { & git -C $repo config $e[0] $e[1] }
    $datei = $umlaut + 'pfel.md'
    [IO.File]::WriteAllText((Join-Path $repo $datei), 'x')
    & git -C $repo add -- $datei 2>&1 | Out-Null
    & git -C $repo commit -q -m Test 2>&1 | Out-Null
    $addDates = @{}
    if ($block2) { . ([scriptblock]::Create($block2)) }
    # macOS kann den Umlaut zerlegt liefern; verglichen wird die zusammengesetzte Form.
    $namen = @($addDates.Keys | ForEach-Object { $_.Normalize() })
    Pruefe 'Datei mit Umlaut im Namen gefunden' ($namen -ccontains $datei) ($namen -join ', ')
} finally { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }

# --- Jedes Regelmodul gilt als Kern-Datei (seit 7.0): Sonst bliebe eine Aenderung daran unbemerkt -----
$block3 = [regex]::Match($text, '(?ms)^            \$kernA = @\(\).*?^            \}').Value
Pruefe 'Zeilen zur Kernliste gefunden' ([bool]$block3) 'nicht gefunden'
$wurzel = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$kernDateienPfad = Join-Path (Join-Path $wurzel '10_System') 'Kern-Dateien.md'
$kernA = @(); if ($block3) { . ([scriptblock]::Create($block3)) }
$module = @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $wurzel '10_System') 'Regeln') -Filter '*.md' -File | ForEach-Object { '10_System\Regeln\' + $_.Name })
$ohne = @($module | Where-Object { $kernA -cnotcontains $_ })
Pruefe 'jedes Regelmodul steht in der Kernliste' ($module.Count -ge 10 -and -not $ohne.Count) ($ohne -join ', ')

"health-check: $ok bestanden, $fail durchgefallen (PowerShell $($PSVersionTable.PSVersion))"
if ($fail -gt 0) { exit 1 }
