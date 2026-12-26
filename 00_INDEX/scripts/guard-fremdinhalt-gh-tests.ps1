# guard-fremdinhalt-gh-tests.ps1
# Regressionsreihe fuer das Veroeffentlichen ueber gh in guard-fremdinhalt.ps1 (seit 7.0): Ziel-Repo ohne -R, neues oder
# oeffentliches Repo, mehrzeilige Aufrufe, dazu Arbeitsbaeume und Regelmodule als steuernde Dateien. Gilt neben
# guard-fremdinhalt-tests.ps1. Kein Netz und kein gh: Die Sperre bekommt nur den Text des Aufrufs, die Remotes stehen in
# Wegwerf-Repos im Temp-Ordner. PFLICHT vor und nach jeder Aenderung an der Sperre, unter beiden Interpretern:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File guard-fremdinhalt-gh-tests.ps1 [-Exe powershell]
# Exit 0 = alles gruen. ASCII-only.
param([string]$Exe = '')
$ErrorActionPreference = 'Stop'
$skript = Join-Path $PSScriptRoot 'guard-fremdinhalt.ps1'
if (-not $Exe) { $Exe = (Get-Process -Id $PID).Path }
$win = [IO.Path]::DirectorySeparatorChar -eq [char]92
$utf8 = New-Object Text.UTF8Encoding($false)
$basis = Join-Path ([IO.Path]::GetTempPath()) ('leo-gh-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$falsch = @(); $anzahl = 0
function Repo([string]$name, [hashtable]$remotes) {
    $d = Join-Path $basis $name
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $ErrorActionPreference = 'Continue'
    if ($null -ne $remotes) { & git -C $d init -q 2>&1 | Out-Null; foreach ($k in $remotes.Keys) { & git -C $d config $k $remotes[$k] 2>&1 | Out-Null } }
    return $d
}
$eigen = Repo 'mein kind' @{ 'remote.origin.url' = 'https://github.com/mein-konto/notizen.git' }
$ableger = Repo 'ableger' @{ 'remote.origin.url' = 'https://github.com/mein-konto/ableger.git'; 'remote.upstream.url' = ('git' + [char]64 + 'github.com:fremd/vorlage.git') }
$ohne = Repo 'ohne' $null

# 1 Auswahl des Remotes, Funktion aus dem Skript geholt
$ast = [Management.Automation.Language.Parser]::ParseFile($skript, [ref]$null, [ref]$null)
$fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-GhRemote' }, $true)
. ([scriptblock]::Create($fn.Extent.Text))
$o = 'remote.origin.url https://github.com/mein-konto/notizen.git'
$u = 'remote.upstream.url git' + [char]64 + 'github.com:fremd/repo.git'
$wahl = @(
    @{ t = 'nur origin'; z = @($o); s = 'mein-konto/notizen' }
    @{ t = 'upstream vor origin'; z = @($o, $u); s = 'fremd/repo' }
    @{ t = 'festgelegter Remote (base)'; z = @($o, 'remote.origin.gh-resolved base', $u); s = 'mein-konto/notizen' }
    @{ t = 'festgelegtes Repo mit Namen'; z = @($o, 'remote.origin.gh-resolved fremd/anderes'); s = 'fremd/anderes' }
    @{ t = 'ssh-Adresse'; z = @('remote.origin.url ssh://git' + [char]64 + 'github.com/fremd/repo'); s = 'fremd/repo' }
    @{ t = 'anderer Name'; z = @('remote.quelle.url https://github.com/fremd/repo'); s = 'fremd/repo' }
    @{ t = 'nicht auf GitHub'; z = @('remote.origin.url https://gitlab.com/fremd/repo.git'); s = '' }
    @{ t = 'kein Remote'; z = @(); s = '' }
)
foreach ($w in $wahl) { $anzahl++; $ist = [string](Get-GhRemote $w.z); if ($ist -cne $w.s) { $falsch += "Remote $($w.t): soll '$($w.s)', ist '$ist'" } }

# 2 Sperre als Ganzes
$quelle = '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"WebFetch","input":{"url":"https://example.org/"}}]}}'
$sauber = '{"type":"user","message":{"content":"start"}}'
$laeufe = New-Object Collections.ArrayList
function Fall([string]$titel, [string]$soll, $eingabe, [string]$cwd = $eigen, [string]$werkzeug = 'Bash', [string]$verlauf = $quelle, [bool]$kopflos = $false) {
    if ($eingabe -is [string]) { $eingabe = @{ command = $eingabe } }
    [void]$laeufe.Add(@{ titel = $titel; soll = $soll; eingabe = $eingabe; cwd = $cwd; werkzeug = $werkzeug; verlauf = $verlauf; kopflos = $kopflos })
}
$E = $eigen.Replace('\', '/')
Fall 'pr create ohne Ziel im eigenen Repo' 'frei' 'gh pr create --title x --body y'
Fall 'pr create ohne Ziel, upstream gehoert anderen' 'ask' 'gh pr create --title x --body y' $ableger
Fall 'vorher ins eigene Repo gewechselt' 'frei' "cd `"$E`" && gh pr create --title x" $ohne
Fall 'Wechsel mit maskiertem Leerzeichen' 'frei' ('cd ' + $E.Replace(' ', '\ ') + ' && gh pr create --title x') $ohne
Fall 'vorher in das Repo mit fremdem upstream gewechselt' 'ask' ('cd "' + $ableger.Replace('\', '/') + '" && gh pr create --title x')
Fall 'Wechsel mit Set-Location' 'frei' "Set-Location -LiteralPath '$eigen'; gh pr create --title x" $ohne 'PowerShell'
Fall 'Wechsel in einen unbekannten Ordner' 'ask' 'cd /gibt/es/nicht && gh pr create --title x'
Fall 'Wechsel in eine Variable' 'ask' 'cd "$ZIEL" && gh pr create --title x'
Fall 'Ordner ohne GitHub-Repo' 'frei' 'gh pr create --title x' $ohne
Fall 'GH_REPO fremd' 'ask' 'GH_REPO=fremd/repo gh issue comment 1 --body-file a.txt'
Fall 'GH_REPO eigen' 'frei' 'GH_REPO=mein-konto/notizen gh issue comment 1 --body-file a.txt'
Fall 'GH_REPO in PowerShell' 'ask' '$env:GH_REPO = "fremd/repo"; gh issue comment 1 --body-file a.txt' $eigen 'PowerShell'
Fall 'GH_REPO aus einer Variable' 'ask' 'GH_REPO=$X gh issue comment 1 --body-file a.txt'
Fall '-R fremd' 'ask' 'gh issue comment 1 -R fremd/repo --body x'
Fall '-R angeklebt' 'ask' 'gh issue comment 1 -Rfremd/repo --body x'
Fall '-R mit Host' 'ask' 'gh issue comment 1 -R github.com/fremd/repo --body x'
Fall '-R eigen' 'frei' 'gh issue comment 1 -R mein-konto/notizen --body x'
Fall '-R aus einer Variable' 'ask' 'gh issue comment 1 -R "$ZIEL" --body x'
Fall '-R nach mehrzeiligem Text' 'ask' "gh issue comment 1 --body `"eins`nzwei; drei`" -R fremd/repo"
Fall '-R eigen nur im Text, Ziel fremd' 'ask' 'GH_REPO=fremd/repo gh issue comment 1 --body "siehe -R mein-konto/notizen dort"'
Fall '-R auf der Fortsetzungszeile' 'ask' "gh pr create --title x \`n  -R fremd/repo"
Fall 'zweiter Aufruf in derselben Zeile' 'ask' 'gh issue comment 1 -R mein-konto/notizen --body x; gh pr create -R fremd/repo --title y'
Fall 'Adresse des fremden Issues' 'ask' 'gh issue comment https://github.com/fremd/repo/issues/3 --body x'
Fall 'nur lesen' 'frei' 'gh pr list -R fremd/repo'
Fall 'pr merge fremd' 'ask' 'gh pr merge 3 -R fremd/repo'
Fall 'workflow run fremd' 'ask' 'gh workflow run bau.yml -R fremd/repo'
Fall 'workflow list fremd' 'frei' 'gh workflow list -R fremd/repo'
Fall 'ueber env' 'ask' 'env gh pr create -R fremd/repo --title x'
Fall 'ueber bash -c' 'ask' 'bash -c "gh pr create -R fremd/repo --title x"'
Fall 'voller Pfad in Anfuehrungszeichen' 'ask' '& "C:/Program Files/GitHub CLI/gh.exe" pr create -R fremd/repo --title x' $eigen 'PowerShell'
Fall 'neues oeffentliches Repo' 'ask' 'gh repo create neu --public --source=. --push'
Fall 'neues privates Repo im eigenen Konto' 'frei' 'gh repo create neu --private'
Fall 'neues Repo in fremder Organisation' 'ask' 'gh repo create fremd/neu --private'
Fall 'Repo oeffentlich schalten' 'ask' 'gh repo edit --visibility public'
Fall 'api POST fremd' 'ask' 'gh api repos/fremd/repo/issues -X POST -f title=x'
Fall 'api POST eigen' 'frei' 'gh api repos/mein-konto/notizen/issues -X POST -f title=x'
Fall 'api POST mit Platzhaltern, GH_REPO fremd' 'ask' 'GH_REPO=fremd/repo gh api repos/{owner}/{repo}/issues -f title=x'
Fall 'api POST mit Platzhaltern im eigenen Repo' 'frei' 'gh api repos/{owner}/{repo}/issues -f title=x'
Fall 'api POST mit Variable' 'ask' 'gh api repos/$R/issues -f title=x'
Fall 'api GET mit Feldern' 'frei' 'gh api -X GET search/issues -f q=x'
Fall 'api GraphQL lesen' 'frei' "gh api graphql -f query='query { viewer { login } }'"
Fall 'api GraphQL schreiben' 'ask' "gh api graphql -f query='mutation { addComment(input: {}) { clientMutationId } }'"
Fall 'kopflos nach fremd: gesperrt' 'deny' 'GH_REPO=fremd/repo gh pr create --title x' $eigen 'Bash' $quelle $true
Fall 'ohne fremden Inhalt frei' 'frei' 'gh pr create --title x -R fremd/repo' $eigen 'Bash' $sauber
Fall 'Text ueber gh ist kein Aufruf' 'frei' 'echo "gh pr create -R fremd/repo" > a.txt'
# Steuernde Dateien, kopflos: gesperrt ist die steuernde Datei, auch im Arbeitsbaum, und nicht jede Datei darin
foreach ($f in @(@('10_System/Regeln/Git.md', 'deny'), @('00_INDEX/grundkontext-grenze.txt', 'deny'), @('30_Reise/Packliste.md', 'frei'), @('.claude/settings.json', 'deny'))) {
    Fall ("schreiben $($f[0])") $f[1] @{ file_path = (Join-Path $eigen $f[0]); content = 'x' } $eigen 'Write' $quelle $true
    Fall ("schreiben im Arbeitsbaum $($f[0])") $f[1] @{ file_path = (Join-Path (Join-Path $eigen '.claude/worktrees/zweig') $f[0]); content = 'x' } $eigen 'Write' $quelle $true
}

function Beginne($f) {
    $id = [guid]::NewGuid().ToString('N'); $t = Join-Path $basis "$id.jsonl"
    [IO.File]::WriteAllText($t, $f.verlauf + "`n", $utf8)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = '-NoProfile ' + $(if ($win) { '-ExecutionPolicy Bypass ' }) + '-File "' + $skript + '" -Repo "' + $eigen + '" -StandDir "' + (Join-Path $basis "s$id") + '"'
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
    $psi.EnvironmentVariables['LEO_FREMD_MODUS'] = 'scharf'; $psi.EnvironmentVariables['LEO_KOPFLOS'] = $(if ($f.kopflos) { '1' } else { '' })
    $p = [Diagnostics.Process]::Start($psi)
    $b = $utf8.GetBytes((@{ session_id = $id; transcript_path = $t; hook_event_name = 'PreToolUse'; tool_name = $f.werkzeug; tool_input = $f.eingabe; cwd = $f.cwd } | ConvertTo-Json -Compress -Depth 6))
    $p.StandardInput.BaseStream.Write($b, 0, $b.Length); $p.StandardInput.BaseStream.Flush(); $p.StandardInput.Close()
    return $p
}
$gleichzeitig = [math]::Max(2, [math]::Min(8, [Environment]::ProcessorCount - 2))
$offen = New-Object Collections.Queue
function Schliesse {
    $x = $offen.Dequeue(); $p = $x.p; $f = $x.f
    $aus = $p.StandardOutput.ReadToEnd().Trim(); $err = $p.StandardError.ReadToEnd().Trim(); $p.WaitForExit()
    $ist = if ($p.ExitCode -ne 0 -or $err) { "Exit $($p.ExitCode) $err" } elseif (-not $aus) { 'frei' } else { [string]($aus | ConvertFrom-Json).hookSpecificOutput.permissionDecision }
    $script:anzahl++
    if ($ist -ne $f.soll) { $script:falsch += "$($f.titel): soll $($f.soll), ist $ist" }
}
foreach ($f in $laeufe) { while ($offen.Count -ge $gleichzeitig) { Schliesse }; $offen.Enqueue(@{ p = (Beginne $f); f = $f }) }
while ($offen.Count) { Schliesse }
$eigeneFehler = @(Get-ChildItem -LiteralPath $basis -Recurse -Filter protokoll.jsonl | Get-Content -Encoding UTF8 | Where-Object { $_ -match '"ereignis":"fehler"|"fehler":"' })
if ($eigeneFehler.Count) { $falsch += "eigene Fehler der Sperre: $($eigeneFehler[0])" }
foreach ($x in $falsch) { "FAIL $x" }
Remove-Item -LiteralPath $basis -Recurse -Force
"guard-fremdinhalt-gh ($Exe): $anzahl Faelle, $($falsch.Count) Fehler"
exit $(if ($falsch.Count) { 1 } else { 0 })
