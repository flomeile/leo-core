# guard-pflichtlektuere-tests.ps1
# Regressionsreihe fuer guard-pflichtlektuere.ps1 und pflichtlektuere.json (Regelmodule vor der Handlung lesen, seit 7.0).
# Laeuft ohne Wirkung: Wegwerf-Repo, eigener Zustandsordner und nachgebaute Transkripte im Temp-Ordner.
# PFLICHT: Wer die Sperre, pflichtlektuere.json oder die Tabelle der Regelmodule in AGENTS.md aendert, faehrt diese Reihe
# vorher und nachher, unter beiden Interpretern:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File guard-pflichtlektuere-tests.ps1
#   pwsh -NoProfile -ExecutionPolicy Bypass -File guard-pflichtlektuere-tests.ps1 -Exe powershell
# -Exe powershell prueft die Sperre unter Windows PowerShell 5.1 (so laeuft sie unter Windows im Betrieb).
# -Teil 1 (Abschnitte 0 bis 5) und -Teil 2 (6 bis 10) haengen nicht voneinander ab und duerfen gleichzeitig laufen; ohne
# -Teil laeuft alles. Sollwerte von Hand gesetzt. Exit 0 = alle Faelle gruen. ASCII-only, Umlaute ueber [char].
param([string]$Exe = '', [string]$Skript = '', [ValidateSet(0, 1, 2)][int]$Teil = 0)
$ErrorActionPreference = 'Stop'
if (-not $Skript) { $Skript = Join-Path $PSScriptRoot 'guard-pflichtlektuere.ps1' }
if (-not $Exe) { $Exe = (Get-Process -Id $PID).Path }
$konfig = Join-Path $PSScriptRoot 'pflichtlektuere.json'
$win = [IO.Path]::DirectorySeparatorChar -eq [char]92
$utf8 = New-Object Text.UTF8Encoding($false)
$basis = Join-Path ([IO.Path]::GetTempPath()) ('pflichtlektuere-tests-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$repo = Join-Path $basis 'Mein Kind'      # mit Leerzeichen und Grossbuchstaben, wie es bei Nutzern vorkommt
$stand = Join-Path $basis 'stand'
$R = $repo.Replace('\', '/')
function P([string]$rel) { return (Join-Path $repo ($rel -replace '[\\/]', [string][IO.Path]::DirectorySeparatorChar)) }
$MODULE = @('Antworten', 'Arbeitsbereich und Sperren', 'Bauen und Testen', 'Belege und Datenstand', 'Dateien ablegen', 'Fremde Systeme', 'Git', 'Grundpflege und Updates', 'Skills und Harness', 'Suchen und Werkzeuge')
$VOICE = '01_Basiskontext/Voice and Style.md'
function M([string]$n) { return "10_System/Regeln/$n.md" }
function Lege([string]$rel, [string]$text = "x`n") { New-Item -ItemType Directory -Force -Path (Split-Path -Parent (P $rel)) | Out-Null; [IO.File]::WriteAllText((P $rel), $text, $utf8) }
foreach ($m in $MODULE) { Lege (M $m) }
foreach ($f in @('AGENTS.md', 'MEIN-SYSTEM.md', '10_System/Kern-Dateien.md', $VOICE, '20_Garten/AGENTS.md', '20_Garten/Alt.md', '20_Garten/Beete/AGENTS.md', '20_Garten/Obst/Alt.md', '30_Reise/Alt.md',
        '00_INDEX/scripts/alt.ps1', '02_Skills/leo-alt.md', '90_Inbox/a.md', '30_Reise/geteilt/.git/config', '30_Reise/geteilt/a.md')) { Lege $f }
Lege '40_Gross/AGENTS.md' (((1..3000 | ForEach-Object { 'Zeile ' + $_ + (' ' * 40) }) -join "`n") + "`n")
Lege 'CLAUDE.md' "@AGENTS.md`n"

$fehler = 0; $nr = 0
function Pruefe([string]$titel, [bool]$ok, [string]$detail = '') {
    $script:nr++
    if ($ok) { "  ok   $($script:nr) $titel" } else { "  FAIL $($script:nr) $titel $detail"; $script:fehler++ }
}
function Z([string]$name, $eingabe, [switch]$Seite) { return ([ordered]@{ type = 'assistant'; isSidechain = [bool]$Seite; message = @{ content = @(@{ type = 'tool_use'; name = $name; input = $eingabe }) } } | ConvertTo-Json -Compress -Depth 8) }
$START = '{"type":"user","message":{"content":"start"}}'
$KOMPAKT = '{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}'

# Start und Ende getrennt: Voneinander unabhaengige Faelle laufen zu mehreren gleichzeitig (Plane und Warte unten)
function Beginne([string[]]$argumente, [string]$stdin, [hashtable]$umgebung = @{}) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $alle = @('-NoProfile'); if ($win) { $alle += @('-ExecutionPolicy', 'Bypass') }
    $psi.Arguments = (@($alle + $argumente) | ForEach-Object { '"' + (([string]$_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
    $psi.StandardOutputEncoding = $utf8
    foreach ($v in @('LEO_PFLICHT_MODUS', 'LEO_KOPFLOS', 'LEO_HOOK_DEBUG')) { [void]$psi.EnvironmentVariables.Remove($v) }
    foreach ($kk in $umgebung.Keys) { $psi.EnvironmentVariables[$kk] = [string]$umgebung[$kk] }
    $pr = [Diagnostics.Process]::Start($psi)
    $b = $utf8.GetBytes($stdin); $pr.StandardInput.BaseStream.Write($b, 0, $b.Length); $pr.StandardInput.BaseStream.Flush(); $pr.StandardInput.Close()
    return $pr
}
function Beende($pr) { $aus = $pr.StandardOutput.ReadToEnd().Trim(); $pr.WaitForExit(); return @{ code = $pr.ExitCode; aus = $aus } }
function Starte([string[]]$argumente, [string]$stdin, [hashtable]$umgebung = @{}) { return (Beende (Beginne $argumente $stdin $umgebung)) }
function Transkript([string[]]$zeilen) {
    $t = Join-Path $basis ('t' + [guid]::NewGuid().ToString('N') + '.jsonl')
    [IO.File]::WriteAllText($t, (($zeilen -join "`n") + "`n"), $utf8)
    return $t
}
function Lies([string]$aus) {
    if (-not $aus) { return '' }
    $j = $aus | ConvertFrom-Json
    if ($j.decision -eq 'block') { return [string]$j.reason }
    if ($j.hookSpecificOutput.permissionDecision -eq 'deny') { return [string]$j.hookSpecificOutput.permissionDecisionReason }
    return 'UNERWARTET ' + $aus
}
# Ein Aufruf der Sperre. $gelesen: Dateien, die im Verlauf schon ganz gelesen sind.
function Hook([string]$name, $eingabe, [string[]]$gelesen = @(), $extra = @{}, [string[]]$danach = @(), [string]$tp = '', [string]$sid = '', [string]$kf = $konfig, [string]$rp = $repo, [hashtable]$umgebung = @{}, [switch]$NurBeginn) {
    if (-not $tp) { $tp = Transkript (@($START) + @($gelesen | Where-Object { $_ } | ForEach-Object { Z 'Read' @{ file_path = (Join-Path $rp $_) } }) + $danach) }
    if (-not $sid) { $sid = [guid]::NewGuid().ToString('N') }
    $o = @{ session_id = $sid; transcript_path = $tp; hook_event_name = 'PreToolUse' }
    if ($name) { $o.tool_name = $name; $o.tool_input = $eingabe }
    foreach ($kk in $extra.Keys) { $o[$kk] = $extra[$kk] }
    $pr = Beginne @('-File', $Skript, '-Repo', $rp, '-Konfig', $kf, '-StandDir', $stand) ($o | ConvertTo-Json -Compress -Depth 8) $umgebung
    if ($NurBeginn) { return $pr }
    $e = Beende $pr
    return @{ code = $e.code; grund = (Lies $e.aus) }
}
function Nennt([string]$grund, [string]$rel) { return $grund.Replace('\', '/').Contains($rel) }
# Unabhaengige Faelle: hoechstens $gleichzeitig Prozesse, geprueft wird in der Reihenfolge des Starts. Warte schliesst ab.
$gleichzeitig = [math]::Max(2, [math]::Min(8, [Environment]::ProcessorCount - 2))
$offen = New-Object 'System.Collections.Generic.Queue[object]'
function Schliesse { $f = $offen.Dequeue(); $e = Beende $f.pr; & $f.pruef $f @{ code = $e.code; grund = (Lies $e.aus) } }
function Warte { while ($offen.Count) { Schliesse } }
function Plane([string]$titel, [string]$werkzeug, $eingabe, [string[]]$gelesen, [string[]]$danach, [scriptblock]$pruef, [string]$modul = '') {
    while ($offen.Count -ge $gleichzeitig) { Schliesse }
    $offen.Enqueue(@{ titel = $titel; modul = $modul; pruef = $pruef; pr = (Hook $werkzeug $eingabe $gelesen @{} $danach -NurBeginn) })
}
$istFrei = { param($f, $h) Pruefe $f.titel ($h.code -eq 0 -and $h.grund -eq '') $h.grund }
$istGesperrt = { param($f, $h)
    $andere = @($MODULE | Where-Object { $_ -ne $f.modul -and (Nennt $h.grund (M $_)) })
    Pruefe $f.titel ($h.code -eq 0 -and (Nennt $h.grund (M $f.modul)) -and $h.grund -notmatch 'UNERWARTET' -and -not $andere.Count) $h.grund }
# Erwartet die Sperre mit genau diesem Modul und dass derselbe Aufruf nach dem Lesen durchgeht
function Soll([string]$titel, [string]$werkzeug, $eingabe, [string]$modul, [string[]]$auch = @()) {
    Plane "$titel -> $modul" $werkzeug $eingabe $auch @() $istGesperrt $modul
    Plane "$titel, nach dem Lesen frei" $werkzeug $eingabe (@((M $modul)) + $auch) @() $istFrei
}
function Frei([string]$titel, [string]$werkzeug, $eingabe) { Plane "frei: $titel" $werkzeug $eingabe @() @() $istFrei }
function B($c) { return @{ command = $c } }

$mail = 'python 00_INDEX/scripts/lib/gmail-senden.py --an a@example.org'
$echtesRepo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ($Teil -ne 2) {
"0 Jede Zeile der Regeln zeigt auf eine Datei, die es im Core gibt"
$cfg = Get-Content -LiteralPath $konfig -Raw -Encoding UTF8 | ConvertFrom-Json
$tot = @(@($cfg.befehle) + @($cfg.loeschen) + @($cfg.ziele) + @($cfg.werkzeuge) + @($cfg.antwort) | ForEach-Object { $_.pflicht } | Select-Object -Unique | Where-Object { $_ -notlike '01_Basiskontext/*' -and -not (Test-Path -LiteralPath (Join-Path $echtesRepo $_)) })
Pruefe 'alle Module aus pflichtlektuere.json liegen im Repo' ($tot.Count -eq 0) ($tot -join ', ')
Pruefe 'Auslieferung im Modus scharf' ($cfg.modus -eq 'scharf')

Warte
"1 Ordner: die lokale AGENTS.md vor dem ersten Schreiben"
$h = Hook 'Edit' @{ file_path = (P '20_Garten/Alt.md') }
Pruefe 'Schreiben ohne Lesen: gesperrt, Datei in echter Schreibweise genannt' ((Nennt $h.grund '20_Garten/AGENTS.md') -and $h.grund -match 'ganz lesen') $h.grund
$h = Hook 'Edit' @{ file_path = (P '20_Garten/Alt.md') } @('20_Garten/AGENTS.md')
Pruefe 'nach dem Lesen frei' ($h.grund -eq '') $h.grund
$h = Hook 'Write' @{ file_path = (P '20_Garten/Beete/a.txt') } @('20_Garten/AGENTS.md')
Pruefe 'nur die uebergeordnete AGENTS.md gelesen: gesperrt' (Nennt $h.grund '20_Garten/Beete/AGENTS.md') $h.grund
$h = Hook 'Edit' @{ file_path = (P '20_Garten/Obst/Alt.md') }
Pruefe 'Unterordner ohne eigene AGENTS.md: die naechsthoehere' (Nennt $h.grund '20_Garten/AGENTS.md') $h.grund
Frei 'Ordner ohne AGENTS.md' 'Edit' @{ file_path = (P '30_Reise/Alt.md') }
Frei 'Ausnahme _INDEX.md' 'Edit' @{ file_path = (P '20_Garten/_INDEX.md') }
$h = Hook 'Write' @{ file_path = (P '20_Garten/AGENTS.md') }
Pruefe 'Schreiben der AGENTS.md selbst: keine Ordnerregel' (-not (Nennt $h.grund '20_Garten/AGENTS.md')) $h.grund
$h = Hook 'NotebookEdit' @{ notebook_path = (P '20_Garten/n.ipynb') }
Pruefe 'NotebookEdit zaehlt als Schreiben' (Nennt $h.grund '20_Garten/AGENTS.md') $h.grund
$h = Hook 'Edit' @{ file_path = (P '.claude/worktrees/zweig/20_Garten/Alt.md') }
Pruefe 'Arbeitsbaum unter .claude/worktrees gilt als das Repo' (Nennt $h.grund '20_Garten/AGENTS.md') $h.grund
$h = Hook 'Edit' @{ file_path = (P '.claude/worktrees/zweig/20_Garten/Alt.md') } @('.claude/worktrees/zweig/20_Garten/AGENTS.md')
Pruefe 'dort gelesen, dort frei' ($h.grund -eq '') $h.grund
foreach ($f in @(
    @('Bash', "cd `"$R`" && echo x > 20_Garten/Alt.md"), @('Bash', "cat > `"$R/20_Garten/Alt.md`" <<'EOF'`nText`nEOF"), @('Bash', "printf x >> `"$R/20_Garten/Alt.md`""),
    @('Bash', "sed -i 's/a/b/' `"$R/20_Garten/Alt.md`""), @('Bash', "rm -f `"$R/20_Garten/Alt.md`""), @('Bash', "cp /tmp/x.md `"$R/20_Garten/Alt.md`""), @('Bash', 'echo x | tee 20_Garten/Alt.md'),
    @('PowerShell', "Set-Content -LiteralPath '$R/20_Garten/Alt.md' -Value 'x' -Encoding utf8"), @('PowerShell', "'x' | Out-File '$R/20_Garten/Alt.md'"),
    @('PowerShell', "Copy-Item a.md -Destination '$R/20_Garten/Alt.md' -Force"), @('PowerShell', "Remove-Item -LiteralPath '$R/20_Garten/Alt.md' -Force"))) {
    Plane ('Schreiben ueber die Shell: ' + ($f[1].Replace($R, '<repo>') -split "`n")[0]) $f[0] (B $f[1]) @() @() { param($f, $h) Pruefe $f.titel (Nennt $h.grund '20_Garten/AGENTS.md') $h.grund }
}
foreach ($f in @(
    @('Bash', "cat `"$R/20_Garten/Alt.md`" 2>/dev/null"), @('Bash', "grep -n x `"$R/20_Garten/Alt.md`" > /dev/null"), @('Bash', "cp `"$R/20_Garten/Alt.md`" /tmp/kopie.md"),
    @('Bash', 'ordner=/tmp/x; cd $ordner && echo x > 20_Garten/neu.md'), @('PowerShell', "Get-Content '$R/20_Garten/Alt.md' | Select-String x"), @('PowerShell', "Set-Location `$ziel; 'x' | Set-Content neu.md"))) { Frei ($f[0] + ': ' + $f[1].Replace($R, '<repo>')) $f[0] (B $f[1]) }

Warte
"2 Git"
foreach ($f in @(
    @('Bash', 'git commit -m "x" -- a.md'), @('Bash', "cd `"$R`" && git push origin main"), @('Bash', "git -C `"$R`" commit -m x -- a.md"), @('Bash', 'git -c user.name=x commit -q -m "y"'),
    @('Bash', 'if true; then git restore a.md; fi'), @('Bash', 'X=1 git checkout -- a.md'), @('Bash', "git commit -m `"`$(cat <<'EOF'`nText mit `"Zitat`"`nEOF`n)`" -- a.md"), @('Bash', "# don't`ngit commit -m x -- a.md"),
    @('Bash', 'bash -c "git push"'), @('Bash', 'git status -sb; git add a.md; git commit --dry-run; git commit -m x -- a.md'), @('Bash', '/usr/bin/git rm a.md'), @('Bash', 'git --no-pager stash'), @('Bash', 'gh pr create --title x'),
    @('PowerShell', "git -C `"$repo`" commit -m 'x' -- a.md"), @('PowerShell', '& "C:\Program Files\Git\cmd\git.exe" reset --hard'), @('PowerShell', 'foreach ($f in $l) { git restore $f }'),
    @('PowerShell', "git commit -m @'`nZeile`n'@ -- a.md"), @('PowerShell', 'pwsh -NoProfile -Command "git merge x"'), @('PowerShell', 'git branch -D alt'), @('Bash', 'env git push'), @('Bash', 'command git commit -m x -- a.md'), @('Bash', 'eval "git push"'), @('Bash', 'ls a | xargs git rm'),
    @('PowerShell', 'cmd /c git push'), @('PowerShell', '$x = git push 2>&1'), @('Bash', 'git tag -d v1'), @('Bash', 'git update-ref -d refs/heads/x'),
    @('PowerShell', 'git -C D:\Ordner\ commit -m x'), @('Bash', 'git --work-tree="/x/a b" commit -m x'), @('Bash', 'git -c "a=b c" -c x=''y z'' push'), @('Bash', 'git -C /x/a\ b push'), @('Bash', 'git -p merge x'),
    @('Bash', 'GIT_AUTHOR_NAME="Alex Muster" git commit -m x -- a.md'), @('PowerShell', 'if (Test-Path $p) { & "C:\Program Files\Git\cmd\git.exe" push }'), @('Bash', 'echo "$(git push 2>&1)"'), @('PowerShell', '[string]$r = git push'), @('PowerShell', '$env:X = git push'))) { Soll ($f[0] + ': ' + ($f[1].Replace($repo, '<repo>').Replace($R, '<repo>') -split "`n")[0]) $f[0] (B $f[1]) 'Git' }
foreach ($f in @(
    @('Bash', 'git status -sb && git log -1 && git diff HEAD'), @('Bash', 'git fetch origin; git branch -vv'), @('Bash', 'git add -- a.md'), @('Bash', 'grep -rn "git commit" .'), @('Bash', 'echo "vor git push lesen"'),
    @('Bash', 'git log --grep "revert" -5'), @('Bash', 'git show HEAD:commit.md'), @('Bash', 'git commit --help'), @('Bash', 'git log -- push'), @('Bash', 'git -C commit status'), @('Bash', 'gh pr view 3'), @('PowerShell', "Select-String -Path a.md -Pattern 'git reset'"), @('PowerShell', 'git stash list'))) { Frei ($f[0] + ': ' + $f[1]) $f[0] (B $f[1]) }

Warte
# Viele Optionen: Jede verdoppelte frueher die Zahl der Wege im Muster, zwanzig brauchten neun Sekunden
$rxGit = [string](@($cfg.befehle | Where-Object { $_.name -eq 'git-aendern' })[0].muster)
$lang = @(foreach ($o in '-c x ', '-c "a=b" ', '-C /a/b ', '--no-pager ', '--x="a" ') { $u = [Diagnostics.Stopwatch]::StartNew(); $null = ('git ' + ($o * 25) + 'zzz') -match $rxGit; if ($u.ElapsedMilliseconds -gt 500) { "$o$($u.ElapsedMilliseconds) ms" } })
Pruefe 'Muster fuer Git bleibt bei 25 Optionen schnell' ($rxGit -and -not $lang.Count) ($lang -join ', ')
Warte
"2b Loeschen im Repo, Text im Heredoc"
$TMPX = if ($win) { 'C:/Users/x/AppData/Local/Temp/probe' } else { '/tmp/probe' }
Soll 'Remove-Item im Repo' 'PowerShell' (B "Remove-Item -LiteralPath '$(P '90_Inbox/a.md')'") 'Git'
Soll 'rm im Repo' 'Bash' (B "cd `"$R`" && rm -f 90_Inbox/a.md") 'Git'
Soll 'rm mit Platzhalter' 'Bash' (B "cd `"$R`" && rm 90_Inbox/*.md") 'Git'
Soll 'rmdir im Repo' 'Bash' (B "cd `"$R`" && rmdir 90_Inbox/x") 'Git'
Soll 'Pipe auf Remove-Item' 'PowerShell' (B "Get-ChildItem '$R/90_Inbox' | Remove-Item") 'Git'
Soll 'find -delete' 'Bash' (B "cd `"$R`" && find 90_Inbox -name '*.md' -delete") 'Git'
Soll 'rm in der Repo-Wurzel' 'Bash' (B "cd `"$R`" && rm *.md") 'Git'
Soll 'find -delete in der Repo-Wurzel' 'Bash' (B "cd `"$R`" && find . -name '*.md' -delete") 'Git'
Soll 'Remove-Item in der Repo-Wurzel' 'PowerShell' (B "Remove-Item '$R/*.md'") 'Git'
Soll 'Pipe in der Repo-Wurzel' 'PowerShell' (B "Get-ChildItem '$R' -Filter *.tmp | Remove-Item") 'Git'
Soll 'Remove-Item im if-Block' 'PowerShell' (B 'if (Test-Path 90_Inbox\a.md) { Remove-Item 90_Inbox\a.md }') 'Git'
Soll 'ForEach-Object mit Remove-Item' 'PowerShell' (B 'Get-ChildItem 90_Inbox | ForEach-Object { Remove-Item $_.FullName }') 'Git'
Soll 'find mit xargs rm' 'Bash' (B 'find 90_Inbox -type f | xargs rm') 'Git'
Soll '/bin/rm' 'Bash' (B '/bin/rm 90_Inbox/a.md') 'Git'
Soll 'command rm' 'Bash' (B 'command rm 90_Inbox/a.md') 'Git'
Soll 'for mit rm' 'Bash' (B 'for f in 90_Inbox/*.md; do rm "$f"; done') 'Git'
Soll 'cmd /c del' 'PowerShell' (B 'cmd /c "del 90_Inbox\a.md"') 'Git'
Soll 'File Delete' 'PowerShell' (B "[IO.File]::Delete('$R/90_Inbox/a.md')") 'Git'
Frei 'rm ausserhalb des Repos' 'Bash' (B 'rm -f /tmp/leo-x.txt')
Frei 'rm im Temp-Ordner' 'Bash' (B "rm -rf $TMPX")
Frei 'Remove-Item bei den Artefakten' 'PowerShell' (B "Remove-Item -Recurse '$R Artifacts/_Cache/probe'")
Frei 'Pipe auf Remove-Item im Temp-Ordner' 'PowerShell' (B "Get-ChildItem $TMPX | Remove-Item")
Frei 'find -delete im Temp-Ordner' 'Bash' (B "find $TMPX -name '*.md' -delete")
Frei 'Pipe mit Variable' 'PowerShell' (B '$p = "$env:TEMP\claude\x"; Get-ChildItem $p -Filter *.png | Remove-Item')
Frei 'Pipe mit Umgebungsvariable' 'PowerShell' (B 'Get-ChildItem "$env:TEMP\claude\x" | Remove-Item -Recurse')
Frei 'cd in eine Variable, dann rm' 'Bash' (B 'cd "$SP" && rm -f *.png a.txt')
Frei 'Remove-Item im Block im Temp-Ordner' 'PowerShell' (B "if (Test-Path $TMPX/a) { Remove-Item $TMPX/a }")
Frei 'Schleife im Temp-Ordner' 'Bash' (B "cd $TMPX; for f in *.png; do rm `"`$f`"; done")
Frei 'xargs rm im Temp-Ordner' 'Bash' (B "find $TMPX -type f | xargs rm")
Frei 'rm nur im Text' 'Bash' (B 'echo "erst lesen; rm a.md" && grep -n "x|rm b" a.txt')
# Text in einem Heredoc ist kein Befehl, solange ihn niemand startet
$G = 'python 00_INDEX/scripts/lib/google-sheets-fetch.py --id x'
Frei 'Heredoc an cat mit Skriptnamen' 'Bash' (B "cat > /tmp/x.py <<'EOF'`nt = '$G'`nEOF")
Frei 'Heredoc an Python mit Vergleich' 'Bash' (B "cd `"$R/20_Garten`" && python - <<'E'`nx = 5`nprint(x > 1)`nE")
Frei 'Heredoc an Python mit dem Wort System' 'Bash' (B "python - <<'E'`nt = 'System pruefen, siehe google-sheets-fetch.py'`nE")
Frei 'zwei Heredocs, Apostroph im Kommentar' 'Bash' (B "# don't`ncat > /tmp/a.py <<'E1'`nx = '$G'`nE1`ncat > /tmp/b.py <<'E2'`ny = '$G'`nE2")
Frei 'Apostroph im Kommentar hinter dem Befehl' 'Bash' (B "ls 90_Inbox # it's`ncat > /tmp/a.py <<'E1'`nx = '$G'`nE1")
Soll 'Heredoc an cat, danach gestartet' 'Bash' (B "cat > /tmp/x.sh <<'EOF'`n$G`nEOF`nbash /tmp/x.sh") 'Fremde Systeme'
Soll 'Heredoc an cat, danach mit Umgebungswert gestartet' 'Bash' (B "cat > /tmp/x.sh <<'EOF'`n$G`nEOF`nLC_ALL=C bash /tmp/x.sh") 'Fremde Systeme'
Soll 'Heredoc an cat, danach in if gestartet' 'Bash' (B "cat > /tmp/x.sh <<'EOF'`n$G`nEOF`nif true; then bash /tmp/x.sh; fi") 'Fremde Systeme'
Soll 'Heredoc an cat, danach mit timeout gestartet' 'Bash' (B "cat > /tmp/x.sh <<'EOF'`n$G`nEOF`ntimeout 5 /tmp/x.sh") 'Fremde Systeme'
Soll 'Heredoc an cat, danach mit Python gestartet' 'Bash' (B "cat > /tmp/x.py <<'EOF'`nimport subprocess`nsubprocess.run(['google-sheets-fetch.py'])`nEOF`npython /tmp/x.py") 'Fremde Systeme'
Soll 'Heredoc an bash' 'Bash' (B "bash <<'EOF'`n$G`nEOF") 'Fremde Systeme'
Soll 'Heredoc an Python mit subprocess' 'Bash' (B "python - <<'E'`nimport subprocess`nsubprocess.run(['google-sheets-fetch.py'])`nE") 'Fremde Systeme'
Soll 'Python mit from os import system' 'Bash' (B "python - <<'E'`nfrom os import system`nsystem('google-sheets-fetch.py --id x')`nE") 'Fremde Systeme'
Soll 'Python mit import os as o' 'Bash' (B "python - <<'E'`nimport os as o`no.system('google-sheets-fetch.py --id x')`nE") 'Fremde Systeme'
Soll 'Python mit pty.spawn' 'Bash' (B "python - <<'E'`nimport pty`npty.spawn(['google-sheets-fetch.py'])`nE") 'Fremde Systeme'
Soll 'Heredoc nur im Kommentar' 'Bash' (B "cat a.txt # <<EOF`n$G`nEOF") 'Fremde Systeme'
Soll 'Heredoc nur in Anfuehrungszeichen' 'Bash' (B "cat `"x <<EOF`"`n$G`nEOF") 'Fremde Systeme'
Soll 'Heredoc im PowerShell-Werkzeug' 'PowerShell' (B "cat `"x <<EOF`"`n$G`nEOF") 'Fremde Systeme'
Soll 'Heredoc mit zusammengesetzter Endmarke' 'Bash' (B "cat > /tmp/x <<E'O'F`nText`nEOF`n$G`nE") 'Fremde Systeme'
Soll 'Heredoc ohne Zitat mit Einsetzung' 'Bash' (B "cat > /tmp/x <<EOF`n`$(git push origin main)`nEOF") 'Git'
Soll 'Befehl nach dem Heredoc' 'Bash' (B "cat > /tmp/m.txt <<'EOF'`nText`nEOF`ngit commit -F /tmp/m.txt -- a.md") 'Git'
Warte
$uhr = [Diagnostics.Stopwatch]::StartNew()
$h = Hook 'Bash' (B ("grep x a.txt`n" + ("cout << wert << endl;`n" * 4500) + 'fertig'))
Pruefe '100 KB mit << ohne Endmarke bleiben unter 15 Sekunden' ($h.grund -eq '' -and $uhr.Elapsed.TotalSeconds -lt 15) "$($uhr.Elapsed.TotalSeconds) s $($h.grund)"
"3 Fremde Systeme"
Soll 'Tabelle abrufen' 'Bash' (B 'python 00_INDEX/scripts/lib/google-sheets-fetch.py --id x') 'Fremde Systeme'
Soll 'nach einem Trennzeichen' 'Bash' (B "cd `"$R`"; X=1 python 00_INDEX/scripts/lib/google-sheets-fetch.py --id x") 'Fremde Systeme'
# Pfad in Anfuehrungszeichen, Umgebungswert mit Leerzeichen, Bloecke
$Z = 'python "C:/Mein Leo/00_INDEX/scripts/lib/google-sheets-fetch.py" --id x'
Soll 'Pfad in Anfuehrungszeichen' 'Bash' (B $Z) 'Fremde Systeme'
Soll 'Umgebungswert mit Leerzeichen davor' 'Bash' (B ('TITEL="Liste: Garten 1" ' + $Z)) 'Fremde Systeme'
Soll 'if-Block mit Pfad in Anfuehrungszeichen' 'PowerShell' (B ('if (Test-Path $p) { ' + $Z + ' }')) 'Fremde Systeme'
Soll 'ForEach-Object mit Pfad in Anfuehrungszeichen' 'PowerShell' (B ('$l | ForEach-Object { ' + $Z + ' }')) 'Fremde Systeme'
Soll 'foreach mit Pfad in Anfuehrungszeichen' 'PowerShell' (B ('foreach ($x in 1,2) { ' + $Z + ' }')) 'Fremde Systeme'
Soll 'Befehlsersetzung in Anfuehrungszeichen' 'Bash' (B ('cd /x; echo "$(' + $Z + ')"')) 'Fremde Systeme'
Soll 'Zuweisung mit Typ' 'PowerShell' (B ('[string]$r = ' + $Z)) 'Fremde Systeme'
Frei 'Zuweisung mit Lesebefehl' 'PowerShell' (B '$t = Get-Content C:\x\00_INDEX\scripts\lib\google-sheets-fetch.py -Raw')
Frei 'Datei pruefen' 'Bash' (B '[ -f 00_INDEX/scripts/lib/google-sheets-fetch.py ] && echo da')
Frei 'Kommentarzeile' 'Bash' (B '# 00_INDEX/scripts/lib/google-sheets-fetch.py ansehen')
Frei 'Name nur im Text' 'Bash' (B 'echo "siehe google-sheets-fetch.py; dort steht es"')
Soll 'Connector lesen' 'mcp__1234abcd-0000-4000-8000-000000000000__search_threads' @{ query = 'x' } 'Fremde Systeme'
$h = Hook 'Bash' (B $mail)
Pruefe 'Mailversand verlangt Voice-Datei und Modul in einer Meldung' ((Nennt $h.grund $VOICE) -and (Nennt $h.grund (M 'Fremde Systeme'))) $h.grund
$h = Hook 'Bash' (B $mail) @($VOICE)
Pruefe 'Mailversand mit Voice-Datei, ohne Modul: gesperrt' (Nennt $h.grund (M 'Fremde Systeme')) $h.grund
$h = Hook 'Bash' (B $mail) @($VOICE, (M 'Fremde Systeme'))
Pruefe 'Mailversand mit beiden: frei' ($h.grund -eq '') $h.grund
$h = Hook 'Bash' (B ('python "C:/Users/vorname.nachname/OneDrive - Musterfirma AG/Dokumente/Projekte/Mein Leo/00_INDEX/scripts/lib/gmail-senden.py" --an a@example.org'))
Pruefe 'Mailversand mit langem Pfad: gesperrt' (Nennt $h.grund (M 'Fremde Systeme')) $h.grund
Frei 'Skript nur ansehen' 'Bash' (B 'grep -n suche 00_INDEX/scripts/lib/google-sheets-fetch.py')
Frei 'Skript nur ansehen nach Trennzeichen' 'Bash' (B 'cd x; grep -n suche 00_INDEX/scripts/lib/google-sheets-fetch.py | head -5')
Frei 'Skript nur ansehen mit Einzug' 'Bash' (B '  cat 00_INDEX/scripts/lib/google-sheets-fetch.py')
Frei 'Sendeskript nur ansehen und Hilfe' 'Bash' (B 'sed -n 1,40p 00_INDEX/scripts/lib/gmail-senden.py; python 00_INDEX/scripts/lib/gmail-senden.py --help')
foreach ($m in @('mcp__claude-artifacts__get_artifact', 'mcp__ccd_session__start_session', 'mcp__visualize__show_widget', 'mcp__Claude_Browser__navigate', 'mcp__ide__getDiagnostics')) { Frei $m $m @{} }

Warte
"4 Neue Dateien, Artefakte, Belegarchiv"
Soll 'Write neue Notiz' 'Write' @{ file_path = (P '30_Reise/Neu.md'); content = 'x' } 'Dateien ablegen'
Soll 'Bash neue Notiz' 'Bash' (B "echo x > `"$R/30_Reise/Neu 2.md`"") 'Dateien ablegen'
Soll 'PowerShell neue Notiz' 'PowerShell' (B "Set-Content -LiteralPath '$R/30_Reise/Neu3.md' -Value 'x'") 'Dateien ablegen'
Soll 'Write Artefakt' 'Write' @{ file_path = "$repo Artifacts/30_Reise/2026.01.02 Karte/seite.html" } 'Dateien ablegen'
Soll 'Belegarchiv ablegen' 'PowerShell' (B "Move-Item -LiteralPath '$R/90_Inbox/a.pdf' -Destination '$R Archiv/30_Reise/2026-01-02_a.pdf'") 'Dateien ablegen' @((M 'Suchen und Werkzeuge'))
Frei 'bestehende Notiz bearbeiten' 'Edit' @{ file_path = (P '30_Reise/Alt.md') }
Frei 'neue Datei in der Inbox' 'Write' @{ file_path = (P '90_Inbox/b.md') }
Frei 'neue Datei im eingehaengten Repo' 'Write' @{ file_path = (P '30_Reise/geteilt/neu.md') }
Frei 'neues Sessionlog' 'Write' @{ file_path = (P '03_Sessionlogs/2026-01-02_x.md') }
Frei 'Zwischenkopie im Cache der Artefakte' 'Write' @{ file_path = "$repo Artifacts/_Cache/x/y.md" }
Soll 'Read im Belegarchiv' 'Read' @{ file_path = "$repo Archiv/30_Reise/2026-01-01_x.md" } 'Suchen und Werkzeuge'
Soll 'Grep im Belegarchiv' 'Grep' @{ pattern = 'x'; path = "$R Archiv/30_Reise" } 'Suchen und Werkzeuge'
Soll 'Bash im Belegarchiv' 'Bash' (B "ls `"$R Archiv/30_Reise`"") 'Suchen und Werkzeuge'
Soll 'Bash im Belegarchiv, Leerzeichen maskiert' 'Bash' (B ('ls ' + $R.Replace(' ', '\ ') + '\ Archiv/30_Reise')) 'Suchen und Werkzeuge'
Soll 'git clone' 'Bash' (B 'cd /tmp && git clone https://example.invalid/x.git') 'Suchen und Werkzeuge'
Frei 'Read Notiz im Repo' 'Read' @{ file_path = (P '30_Reise/Alt.md') }
Frei 'Grep im Repo ohne Pfad' 'Grep' @{ pattern = 'Mein Kind Archiv' }
Frei 'Suche nach dem Wort Archiv' 'Bash' (B 'grep -rn "Mein Kind Archiv" 10_System')
$uhr = [Diagnostics.Stopwatch]::StartNew()
$h = Hook 'Bash' (B ('echo "' + ('ein rm Wort * und ? mehr ' * 4000) + '"'))
Pruefe '100 KB in einer Zeile bleiben unter 15 Sekunden' ($h.grund -eq '' -and $uhr.Elapsed.TotalSeconds -lt 15) "$($uhr.Elapsed.TotalSeconds) s $($h.grund)"
# Variablen und Schalterwerte beim Loeschen
Frei 'rm einer Variable nach einer Auflistung im Repo' 'Bash' (B 'ls 90_Inbox > "$T"; rm "$T"')
Frei 'Remove-Item einer Variable nach einer Auflistung' 'PowerShell' (B 'Get-ChildItem 10_System | Out-File $tmp; Remove-Item $tmp')
Frei 'Remove-Item mit -ErrorAction im Temp-Ordner' 'PowerShell' (B "if (Test-Path '$TMPX/a.txt') { Remove-Item '$TMPX/a.txt' -ErrorAction SilentlyContinue }")
Frei 'Remove-Item Env: mit -ErrorAction' 'PowerShell' (B 'Remove-Item Env:FOO -ErrorAction SilentlyContinue')
Frei 'Remove-Item in der Registry' 'PowerShell' (B 'Remove-Item HKCU:\Software\Probe -Recurse')
Frei 'xargs rm im Temp-Ordner nach einer Auflistung im Repo' 'Bash' (B "ls 90_Inbox | head; find $TMPX -type f | xargs rm")
Soll 'for mit rm im Repo nach einer Auflistung im Temp-Ordner' 'Bash' (B "ls $TMPX; for f in 90_Inbox/*.md; do rm `"`$f`"; done") 'Git'
Soll 'while read mit rm' 'Bash' (B 'find 90_Inbox -type f | while read -r f; do rm "$f"; done') 'Git'
Soll 'foreach mit Remove-Item' 'PowerShell' (B 'foreach ($f in Get-ChildItem 90_Inbox) { Remove-Item $f -ErrorAction Stop }') 'Git'
# Datei nach dem Schreiben nur angesehen oder gestartet
$hd = "cat > /tmp/a.txt <<'EOF'`n$G`nEOF`n"
foreach ($x in @('wc -l /tmp/a.txt', 'cat /tmp/a.txt', 'python /tmp/a.txt', "cat > /tmp/ba.txt <<'E2'`nx`nE2")) { Frei "Heredoc an cat, danach $($x.Split("`n")[0])" 'Bash' (B ($hd + $x)) }
Frei 'Heredoc mit /dev/null davor' 'Bash' (B "ls /tmp 2>/dev/null`ncat > /tmp/a.txt <<'EOF' 2>/dev/null`n$G`nEOF")
foreach ($x in @('cat /tmp/a.txt | dash', 'cat /tmp/a.txt > /tmp/b; dash /tmp/b', 'dash < /tmp/a.txt', 'wc -l /tmp/a.txt; dash /tmp/a.txt', 'python lauf.py /tmp/a.txt')) { Soll "Heredoc an cat, danach $x" 'Bash' (B ($hd + $x)) 'Fremde Systeme' }
Frei 'Archivpfad nur als Text' 'Bash' (B "echo `"siehe $R Archiv/30_Reise/x.pdf`"")
Soll 'Archivpfad per echo in eine Pipe' 'Bash' (B "echo `"$R Archiv/30_Reise`" | xargs -d '\n' ls") 'Suchen und Werkzeuge'
Soll 'Archivdatei in einer Einsetzung' 'Bash' (B "echo ``cat `"$R Archiv/30_Reise/x.md`"``") 'Suchen und Werkzeuge'
Soll 'Archivdatei in einer Einsetzung mit Dollar' 'Bash' (B "echo `"`$(cat `"$R Archiv/30_Reise/x.md`")`"") 'Suchen und Werkzeuge'
Soll 'Archivpfad ueber eine Variable' 'Bash' (B "D=`"$R Archiv/30_Reise`"; ls `"`$D`"") 'Suchen und Werkzeuge'

Warte
"5 Skripte, Sperren, steuernde Dateien, ausserhalb"
Soll 'neues Skript' 'Write' @{ file_path = (P '00_INDEX/scripts/neu.py') } 'Bauen und Testen'
Soll 'bestehendes Skript' 'Edit' @{ file_path = (P '00_INDEX/scripts/alt.ps1') } 'Bauen und Testen'
$h = Hook 'Edit' @{ file_path = (P '00_INDEX/scripts/guard-read.ps1') }
Pruefe 'Sperre aendern verlangt beide Module in einer Meldung' ((Nennt $h.grund (M 'Bauen und Testen')) -and (Nennt $h.grund (M 'Arbeitsbereich und Sperren'))) $h.grund
Soll 'Einstellungen aendern' 'Edit' @{ file_path = (P '.claude/settings.json') } 'Arbeitsbereich und Sperren'
$fremd = if ($win) { 'D:\Verein\liste.txt' } else { '/srv/verein/liste.txt' }
Soll 'Schreiben ausserhalb' 'Write' @{ file_path = $fremd } 'Arbeitsbereich und Sperren'
Soll 'Kopieren nach ausserhalb' 'PowerShell' (B "Copy-Item a.txt -Destination '$fremd'") 'Arbeitsbereich und Sperren'
Soll 'Schreiben in den Benutzerordner' 'Bash' (B 'echo x > ~/notiz.txt') 'Arbeitsbereich und Sperren'
Soll 'Skill bearbeiten' 'Edit' @{ file_path = (P '02_Skills/leo-alt.md') } 'Skills und Harness'
Soll 'neuer Skill verlangt nur Skills und Harness' 'Write' @{ file_path = (P '02_Skills/leo-neu.md') } 'Skills und Harness'
Soll 'eigene Regel in MEIN-SYSTEM.md' 'Edit' @{ file_path = (P 'MEIN-SYSTEM.md') } 'Skills und Harness'
$h = Hook 'Edit' @{ file_path = (P 'AGENTS.md') }
Pruefe 'Kern-Datei aendern verlangt auch Grundpflege und Updates' ((Nennt $h.grund (M 'Grundpflege und Updates')) -and (Nennt $h.grund (M 'Skills und Harness'))) $h.grund
Frei 'Scratchpad' 'Write' @{ file_path = $(if ($win) { 'C:\Users\x\AppData\Local\Temp\claude\1\scratchpad\a.py' } else { '/tmp/claude/1/scratchpad/a.py' }) }
Frei 'Ausgabe nach /dev/null' 'Bash' (B 'python x.py > /dev/null 2>&1')

Warte
}
if ($Teil -ne 1) {
"6 Entwurf an Dritte in der Schlussantwort (Stop)"
$ue = [string][char]0xFC
$entwurf = "Hier der Entwurf:`n`nHallo Petra`n`nKannst du mir die Packliste schicken?`n`nFreundliche Gr${ue}sse`nAlex"
function StopHook([string]$text, [string[]]$gelesen = @(), [bool]$aktiv = $false) { return (Hook '' $null $gelesen @{ hook_event_name = 'Stop'; last_assistant_message = $text; stop_hook_active = $aktiv }) }
$h = StopHook $entwurf
Pruefe 'Voice-Datei weder importiert noch gelesen: angehalten' ((Nennt $h.grund $VOICE) -and $h.grund -match 'neu schreiben') $h.grund
$h = StopHook $entwurf @() $true
Pruefe 'nie zweimal hintereinander' ($h.grund -eq '') $h.grund
$h = StopHook $entwurf @($VOICE)
Pruefe 'nach dem Lesen frei' ($h.grund -eq '') $h.grund
$h = StopHook "> **Hi Kim,**`n>`n> Could you send me the list?`n>`n> Best regards`n> Alex"
Pruefe 'englischer Entwurf als Zitatblock: angehalten' (Nennt $h.grund $VOICE) $h.grund
foreach ($t in @("Die Packliste liegt vor. Petra schrieb: Hallo zusammen, bitte bis Freitag.", "Hallo Alex, der Termin ist am Dienstag.")) { $h = StopHook $t; Pruefe ('gewoehnliche Antwort frei: ' + $t.Substring(0, 24)) ($h.grund -eq '') $h.grund }
Lege 'CLAUDE.md' "@AGENTS.md`n@01_Basiskontext/Voice\ and\ Style.md`n"
$h = StopHook $entwurf
Pruefe 'Voice-Datei von CLAUDE.md importiert: gilt als gelesen' ($h.grund -eq '') $h.grund
$h = Hook 'Bash' (B $mail)
Pruefe 'Mailversand mit importierter Voice-Datei: nur noch das Modul' ((Nennt $h.grund (M 'Fremde Systeme')) -and -not (Nennt $h.grund $VOICE)) $h.grund
$h = Hook 'Bash' (B $mail) @((M 'Fremde Systeme')) @{} @($KOMPAKT, (Z 'Read' @{ file_path = (P (M 'Fremde Systeme')) }))
Pruefe 'Importiertes gilt auch nach einer Verdichtung' ($h.grund -eq '') $h.grund
Lege 'CLAUDE.md' "@AGENTS.md`n"

Warte
"7 Was als gelesen zaehlt"
$git = M 'Git'; $c = B 'git commit -m x -- a.md'
foreach ($f in @(
    @('Bash', "cat `"$R/$git`"", $true), @('Bash', "cd `"$R`" && cat '$git'", $true), @('Bash', "cat `"$R/$git`" 2>/dev/null; echo fertig", $true), @('PowerShell', "Get-Content -LiteralPath '$R/$git' -Raw", $true),
    @('PowerShell', "type '$git'", $true), @('Bash', "head -20 `"$R/$git`"", $false), @('Bash', "sed -n 1,40p `"$R/$git`"", $false), @('Bash', "cat `"$R/$git`" | head -5", $false), @('Bash', "grep -n Regel `"$R/$git`"", $false),
    @('Bash', "wc -l `"$R/$git`"; git add `"$R/$git`"", $false), @('Bash', "cat `"$R/$git`" > /tmp/kopie.md", $false), @('PowerShell', "`$t = Get-Content '$git' -Raw", $false), @('PowerShell', "Get-Content '$git' -TotalCount 20", $false),
    @('PowerShell', "Get-Content '$git' | Select-String Regel", $false), @('Bash', "cd `$unbekannt && cat '$git'", $false))) {
    Plane ('gelesen' + $(if ($f[2]) { '' } else { ' nein' }) + ': ' + $f[1].Replace($R, '<repo>')) 'Bash' $c @() @((Z $f[0] (B $f[1]))) $(if ($f[2]) { $istFrei } else { $istGesperrt }) 'Git'
}
# Mehr als rund 30000 Zeichen zeigt das Werkzeug nur als Vorschau: Dann ist keine der Dateien ganz gelesen
Lege (M 'Git') ('x' * 20000 + "`n"); Lege (M 'Dateien ablegen') ('x' * 20000 + "`n")
foreach ($f in @(
    @('cat einer Datei unter der Grenze', "cat `"$R/$(M 'Dateien ablegen')`"", $true), @('cat zweier Dateien ueber der Grenze', "cat `"$R/$(M 'Git')`" `"$R/$(M 'Dateien ablegen')`"", $false),
    @('zwei cat in einem Befehl ueber der Grenze', "cat `"$R/$(M 'Dateien ablegen')`"; cat `"$R/$(M 'Git')`"", $false))) {
    Plane $f[0] 'Write' @{ file_path = (P '30_Reise/Lang.md') } @() @((Z 'Bash' (B $f[1]))) $(if ($f[2]) { $istFrei } else { $istGesperrt }) 'Dateien ablegen'
}
Warte
Lege (M 'Git'); Lege (M 'Dateien ablegen')
foreach ($paar in @(@('Bash', "cat `"$R/$(M 'Git')`" `"$R/$(M 'Dateien ablegen')`""), @('Bash', "cat `"$R/$(M 'Git')`" && cat `"$R/$(M 'Dateien ablegen')`""),
        @('PowerShell', "Get-Content `"$R/$(M 'Git')`"; Get-Content `"$R/$(M 'Dateien ablegen')`""))) {
    Plane "zwei kleine Dateien in einem Befehl: $($paar[1].Substring(0, 4)), das zweite Modul zaehlt" 'Write' @{ file_path = (P '30_Reise/Lang.md') } @() @((Z $paar[0] (B $paar[1]))) $istFrei 'Dateien ablegen'
    Plane "zwei kleine Dateien in einem Befehl: $($paar[1].Substring(0, 4)), das erste Modul zaehlt" 'Bash' (B 'git commit -m x -- a.md') @() @((Z $paar[0] (B $paar[1]))) $istFrei 'Git'
}
Warte
# Ein gescheiterter Aufruf hat nichts gelesen, auch wenn sein Ergebnis erst nach einem Hook-Lauf im Verlauf steht
function ZId([string]$name, $eingabe, [string]$id) { return ([ordered]@{ type = 'assistant'; isSidechain = $false; message = @{ content = @(@{ type = 'tool_use'; id = $id; name = $name; input = $eingabe }) } } | ConvertTo-Json -Compress -Depth 8) }
function Erg([string]$id, [string]$text) { return ([ordered]@{ type = 'user'; isSidechain = $false; message = @{ content = @(@{ type = 'tool_result'; tool_use_id = $id; is_error = $true; content = $text }) } } | ConvertTo-Json -Compress -Depth 8) }
$rd = ZId 'Read' @{ file_path = (P $git) } 'r1'; $ct = ZId 'Bash' (B "cat '$R/$git'; grep x b.md") 'r2'
foreach ($f in @(
    @('Read abgelehnt', @($rd, (Erg 'r1' 'Permission to use Read has been denied.')), $false), @('Read gescheitert, dann gelungen', @($rd, (Erg 'r1' 'File does not exist.'), (ZId 'Read' @{ file_path = (P $git) } 'r3')), $true),
    @('erst gelungen, zweiter Read gescheitert', @((ZId 'Read' @{ file_path = (P $git) } 'r3'), $rd, (Erg 'r1' 'Cancelled')), $true), @('cat abgelehnt', @($ct, (Erg 'r2' 'PreToolUse:Bash hook error: gesperrt')), $false),
    @('cat findet die Datei nicht', @($ct, (Erg 'r2' "Exit code 1`ncat: ${git}: No such file or directory")), $false), @('cat gelesen, grep ohne Treffer', @($ct, (Erg 'r2' "Exit code 1`nInhalt")), $true))) {
    Plane $f[0] 'Bash' $c @() $f[1] $(if ($f[2]) { $istFrei } else { $istGesperrt }) 'Git'
}
Warte
$sid = [guid]::NewGuid().ToString('N'); $tp = Transkript @($START, $rd)
$h = Hook 'Read' @{ file_path = (P $git) } -tp $tp -sid $sid
[IO.File]::AppendAllText($tp, ((Erg 'r1' 'File does not exist.') + "`n"), $utf8)
$h = Hook 'Bash' $c -tp $tp -sid $sid
Pruefe 'Fehlschlag erst nach dem eigenen Hook-Lauf im Verlauf' (Nennt $h.grund $git) $h.grund
# Acht gleichzeitige Aufrufe eines Zugs: jeder urteilt richtig, und keiner ueberschreibt den Stand eines anderen
$sid = [guid]::NewGuid().ToString('N'); $tp = Transkript @($START, '{"type":"assistant","isSidechain":false,"message":{"id":"msg_p","content":[{"type":"text","text":"weiter"}]}}')
$pr = @(1..8 | ForEach-Object { Hook 'Bash' $c -tp $tp -sid $sid -NurBeginn })
$zu = @($pr | ForEach-Object { Lies (Beende $_).aus } | Where-Object { Nennt $_ $git }).Count
$sd = @(Get-ChildItem -LiteralPath $stand -Filter "$sid*"); $zahl = if ($sd.Count -eq 1) { [int]@(([IO.File]::ReadAllText($sd[0].FullName) | ConvertFrom-Json).sperren)[0].n } else { -1 }
Pruefe 'acht gleichzeitige Aufrufe: alle gesperrt, alle gezaehlt, eine Zustandsdatei' ($zu -eq 8 -and $zahl -eq 8) "gesperrt $zu, gezaehlt $zahl, Dateien $($sd.Count)"
$h = Hook 'Bash' $c @($git) @{} @($KOMPAKT)
Pruefe 'nach einer Verdichtung wieder gesperrt' (Nennt $h.grund $git) $h.grund
$h = Hook 'Bash' $c @() @{} @((Z 'Read' @{ file_path = (P $git) } -Seite))
Pruefe 'Lesen in einem Subagenten zaehlt nicht' (Nennt $h.grund $git) $h.grund
$h = Hook 'Bash' $c @() @{ agent_id = 'a1' }
Pruefe 'Handlung eines Subagenten: protokolliert, nicht gesperrt' ($h.grund -eq '') $h.grund
$gr = P '40_Gross/AGENTS.md'; $zg = @{ file_path = (P '40_Gross/a.txt') }
$h = Hook 'Write' $zg @() @{} @((Z 'Read' @{ file_path = $gr }))
Pruefe 'Read ohne offset auf eine Datei ueber 100 KB zaehlt nicht' ((Nennt $h.grund '40_Gross/AGENTS.md') -and $h.grund -match 'offset und limit') $h.grund
$h = Hook 'Write' $zg @() @{} @((Z 'Read' @{ file_path = $gr; offset = 1; limit = 2000 }))
Pruefe 'zwei Drittel gelesen: gesperrt, Stand genannt' ($h.grund -match 'bis Zeile 2000') $h.grund
$h = Hook 'Write' $zg @() @{} @((Z 'Read' @{ file_path = $gr; offset = 2001; limit = 1000 }), (Z 'Read' @{ file_path = $gr; limit = 2000 }))
Pruefe 'zwei Teile decken alles ab: frei' ($h.grund -eq '') $h.grund
$h = Hook 'Write' $zg @() @{} @((Z 'Read' @{ file_path = $gr; offset = 1; limit = 1000 }), (Z 'Read' @{ file_path = $gr; offset = 1500; limit = 2000 }))
Pruefe 'Luecke dazwischen: gesperrt' (Nennt $h.grund '40_Gross/AGENTS.md') $h.grund

Warte
"7b Verdichtung: Was Claude Code im Wortlaut behaelt, gilt weiter (compactMetadata.preservedMessages.uuids)"
# Kennungen wie im echten Verlauf: Aufruf t1 steht in Nachricht a-t1, sein Ergebnis in Nachricht e-t1
function A([string]$id, [string]$name, $eingabe) { return ([ordered]@{ type = 'assistant'; isSidechain = $false; message = @{ content = @(@{ type = 'tool_use'; id = $id; name = $name; input = $eingabe }) }; uuid = "a-$id" } | ConvertTo-Json -Compress -Depth 8) }
function E([string]$id, [string]$scheitert = '', [string]$art = 'text', $datei = @{}) { return ([ordered]@{ type = 'user'; isSidechain = $false; message = @{ content = @([ordered]@{ tool_use_id = $id; type = 'tool_result'; content = $(if ($scheitert) { $scheitert } else { 'x' }); is_error = [bool]$scheitert }) }; uuid = "e-$id"; toolUseResult = @{ type = $art; file = $datei } } | ConvertTo-Json -Compress -Depth 8) }
function K([string[]]$uuids) { return ([ordered]@{ type = 'system'; subtype = 'compact_boundary'; content = 'Conversation compacted'; compactMetadata = [ordered]@{ trigger = 'auto'; preservedMessages = [ordered]@{ uuids = @($uuids) } } } | ConvertTo-Json -Compress -Depth 8) }
$lg = @{ file_path = (P $git) }; $r1 = A 't1' 'Read' $lg; $beide = K @('a-t1', 'e-t1')
$cat1 = A 't1' 'Bash' (B "cat '$R/$git'"); $head = "head -5 '$R/$git'"
foreach ($f in @(
    @('Aufruf und Ergebnis behalten: gilt weiter', @($r1, (E 't1'), $beide), $true),
    @('nur der Aufruf behalten: gilt nicht', @($r1, (E 't1'), (K @('a-t1'))), $false),
    @('nur das Ergebnis behalten: gilt nicht', @($r1, (E 't1'), (K @('e-t1'))), $false),
    @('andere Nachrichten behalten: gilt nicht', @($r1, (E 't1'), (K @('a-t9', 'e-t9'))), $false),
    @('Ergebnis fehlt im Verlauf: gilt nicht', @($r1, $beide), $false),
    @('leere Liste: gilt nicht', @($r1, (E 't1'), (K @())), $false),
    @('Verdichtung ohne Liste: gilt nicht', @($r1, (E 't1'), $KOMPAKT), $false),
    @('Liste ist nur ein Text: gilt nicht', @($r1, (E 't1'), '{"type":"system","subtype":"compact_boundary","compactMetadata":{"preservedMessages":"a-t1 e-t1"}}'), $false),
    @('Zeile der Verdichtung ist kein gueltiges JSON: gilt nicht', @($r1, (E 't1'), $beide.TrimEnd('}')), $false),
    @('gescheiterter Read behalten: gilt nicht', @($r1, (E 't1' 'File does not exist.'), $beide), $false),
    @('Ergebnis ohne Inhalt (unveraendert) behalten: gilt nicht', @($r1, (E 't1' '' 'file_unchanged'), $beide), $false),
    @('cat behalten: gilt weiter', @($cat1, (E 't1'), $beide), $true),
    @('cat gelesen, grep ohne Treffer, behalten: gilt weiter', @((A 't1' 'Bash' (B "cat '$R/$git'; grep x b.md")), (E 't1' "Exit code 1`nInhalt"), $beide), $true),
    @('cat findet die Datei nicht, behalten: gilt nicht', @($cat1, (E 't1' "Exit code 1`ncat: ${git}: No such file or directory"), $beide), $false),
    @('head behalten: gilt nicht', @((A 't1' 'Bash' (B $head)), (E 't1'), $beide), $false),
    @('Read verdichtet, nur head behalten: gilt nicht', @($r1, (E 't1'), (A 't2' 'Bash' (B $head)), (E 't2'), (K @('a-t2', 'e-t2'))), $false),
    @('cat verdichtet, danach head behalten: gilt nicht', @($cat1, (E 't1'), (A 't2' 'Bash' (B $head)), (E 't2'), (K @('a-t2', 'e-t2'))), $false),
    @('zwei Verdichtungen, beide behalten sie: gilt weiter', @($r1, (E 't1'), $beide, $beide), $true),
    @('zwei Verdichtungen, nur die erste behaelt sie: gilt nicht', @($r1, (E 't1'), $beide, (K @('a-t2'))), $false),
    @('zwei Verdichtungen, erst die zweite nennt sie: gilt nicht', @($r1, (E 't1'), (K @('a-t2')), $beide), $false),
    @('60 weitere Lesungen danach, alles behalten: gilt weiter', @(@($r1, (E 't1')) + @(foreach ($i in 100..159) { (A "t$i" 'Read' @{ file_path = (P '20_Garten/AGENTS.md') }); (E "t$i") }) + @((K (@('a-t1', 'e-t1') + @(100..159 | ForEach-Object { "a-t$_"; "e-t$_" }))))), $true))) {
    Plane $f[0] 'Bash' $c @() $f[1] $(if ($f[2]) { $istFrei } else { $istGesperrt }) 'Git'
}
$g1 = A 't1' 'Read' @{ file_path = $gr; offset = 1; limit = 2000 }; $g2 = A 't2' 'Read' @{ file_path = $gr; offset = 2001; limit = 1000 }
$nurBis = { param($f, $h) Pruefe $f.titel ((Nennt $h.grund '40_Gross/AGENTS.md') -and $h.grund -match 'ab Zeile 2001 mit offset') $h.grund }
Plane 'beide Teile einer grossen Datei behalten: gilt weiter' 'Write' $zg @() @($g1, (E 't1'), $g2, (E 't2'), (K @('a-t1', 'e-t1', 'a-t2', 'e-t2'))) $istFrei
Plane 'nur der erste Teil behalten: gesperrt, Zeile zum Weiterlesen genannt' 'Write' $zg @() @($g1, (E 't1'), $g2, (E 't2'), $beide) $nurBis
Plane 'zweiter Teil erst nach der Verdichtung gelesen: frei' 'Write' $zg @() @($g1, (E 't1'), $beide, $g2, (E 't2')) $istFrei
$zwei = @($r1, (E 't1'), (A 't2' 'Read' @{ file_path = (P '20_Garten/AGENTS.md') }), (E 't2'), (K @('a-t2', 'e-t2')))
Plane 'zwei Dateien, eine behalten: diese gilt' 'Write' @{ file_path = (P '20_Garten/Alt.md') } @() $zwei $istFrei
Plane 'zwei Dateien, eine behalten: die andere nicht' 'Bash' $c @() $zwei $istGesperrt 'Git'
Warte
# Dasselbe ueber mehrere Aufrufe der Sperre: Der Zustand muss die Kennungen mitnehmen
function Neu([string[]]$zeilen) { $script:sid = [guid]::NewGuid().ToString('N'); $script:tp = Transkript (@($START) + $zeilen) }
function Dazu([string[]]$zeilen) { [IO.File]::AppendAllText($tp, (($zeilen -join "`n") + "`n"), $utf8) }
function Lauf($eingabe = $c, [string]$werkzeug = 'Bash') { return (Hook $werkzeug $eingabe -tp $tp -sid $sid).grund }
$leerlauf = B 'ls'
Neu @($r1, (E 't1')); $null = Lauf $leerlauf; Dazu @($beide); $g = Lauf
Pruefe 'Lesung und Verdichtung in getrennten Aufrufen: gilt weiter' ($g -eq '') $g
Dazu @($beide); $g = Lauf
Pruefe 'zweite Verdichtung im naechsten Aufruf: gilt weiter' ($g -eq '') $g
Dazu @((K @('a-t9'))); $g = Lauf
Pruefe 'dritte Verdichtung behaelt sie nicht: gesperrt' (Nennt $g $git) $g
Neu @($r1); $null = Lauf $leerlauf; Dazu @((E 't1')); $null = Lauf $leerlauf; Dazu @($beide); $g = Lauf
Pruefe 'Aufruf, Ergebnis und Verdichtung in drei Aufrufen: gilt weiter' ($g -eq '') $g
Neu @($r1); $null = Lauf $leerlauf; Dazu @((E 't1' 'File does not exist.'), $beide); $g = Lauf
Pruefe 'Read scheitert erst im naechsten Aufruf, behalten: gesperrt' (Nennt $g $git) $g
Neu @($cat1); $null = Lauf $leerlauf; Dazu @((E 't1')); $null = Lauf $leerlauf; Dazu @($beide); $g = Lauf
Pruefe 'cat ueber drei Aufrufe: gilt weiter' ($g -eq '') $g
# Zustand aus 7.0: Eintraege ohne die neuen Kennungen
function AltesFormat {
    $d = @(Get-ChildItem -LiteralPath $stand -Filter "$sid*")[0].FullName; $j = [IO.File]::ReadAllText($d) | ConvertFrom-Json
    $j.offen = @($j.offen | Select-Object id, rel, bereich, voll, teil); [IO.File]::WriteAllText($d, ($j | ConvertTo-Json -Compress -Depth 6), $utf8)
}
$protVorher = @(Get-Content -LiteralPath (Join-Path $stand 'protokoll.jsonl') -Encoding UTF8 | Where-Object { $_ -match '"fehler"' }).Count
Neu @($r1, (E 't1')); $null = Lauf $leerlauf; AltesFormat; $g = Lauf
Pruefe 'Zustand aus 7.0, ohne Verdichtung: Lesung gilt' ($g -eq '') $g
Neu @($r1, (E 't1')); $null = Lauf $leerlauf; AltesFormat; Dazu @($beide); $g = Lauf
Pruefe 'Zustand aus 7.0, danach Verdichtung: alles vergessen wie bisher' (Nennt $g $git) $g
Neu @($r1); $null = Lauf $leerlauf; AltesFormat; Dazu @((E 't1' 'File does not exist.')); $g = Lauf
Pruefe 'Zustand aus 7.0, danach Fehlschlag: gesperrt' (Nennt $g $git) $g
$protNachher = @(Get-Content -LiteralPath (Join-Path $stand 'protokoll.jsonl') -Encoding UTF8 | Where-Object { $_ -match '"fehler"' }).Count
Pruefe 'Zustand aus 7.0: kein eigener Fehler der Sperre' ($protNachher -eq $protVorher) "$protVorher, $protNachher"

"7c Vom Lesewerkzeug gekuerzte Lesung (truncatedByTokenCap): nur die gezeigten Zeilen zaehlen"
Lege '50_Lang/AGENTS.md' ((1..178 | ForEach-Object { "Zeile $_" }) -join "`n"); Lege $git ((1..178 | ForEach-Object { "Zeile $_" }) -join "`n")
$la = @{ file_path = (P '50_Lang/AGENTS.md') }; $zl = @{ file_path = (P '50_Lang/a.txt') }
function L([string]$id, [int]$offset) { return (A $id 'Read' @{ file_path = $la.file_path; offset = $offset }) }
function Kurz([string]$id, [int]$von, [int]$anz) { return (E $id -datei @{ startLine = $von; numLines = $anz; totalLines = 178; truncatedByTokenCap = $true }) }
$l1 = A 't1' 'Read' $la; $k1 = Kurz 't1' 1 137
$weiter = { param($f, $h) Pruefe "$($f.titel) (weiter ab $($f.modul))" ((Nennt $h.grund '50_Lang/AGENTS.md') -and $h.grund -match "ab Zeile $($f.modul) mit offset" -and $h.grund -notmatch 'einmal ganz lesen') $h.grund }
foreach ($f in @(
    @('ungekuerzt: frei', @($l1, (E 't1' -datei @{ startLine = 1; numLines = 178; totalLines = 178 })), ''),
    @('gekuerzt: gesperrt', @($l1, $k1), '138'),
    @('gekuerzt, Rest nachgelesen: frei', @($l1, $k1, (L 't2' 138), (E 't2')), ''),
    @('gekuerzt, Rest mit Luecke: gesperrt', @($l1, $k1, (L 't2' 140), (E 't2')), '138'),
    @('zweimal gekuerzt gelesen: gesperrt', @($l1, $k1, (A 't2' 'Read' $la), (Kurz 't2' 1 137)), '138'),
    @('auch der Rest gekuerzt: gesperrt', @($l1, $k1, (L 't2' 138), (Kurz 't2' 138 20)), '158'),
    @('Rest in zwei Zuegen: frei', @($l1, $k1, (L 't2' 138), (Kurz 't2' 138 20), (L 't3' 158), (E 't3')), ''),
    @('zwei Lesungen im selben Zug, die erste gekuerzt: frei', @($l1, (L 't2' 138), $k1, (E 't2')), ''),
    @('gekuerzt trotz offset und limit: gesperrt', @((A 't1' 'Read' @{ file_path = $la.file_path; offset = 1; limit = 178 }), $k1), '138'),
    @('gekuerzt, danach cat: frei', @($l1, $k1, (A 't2' 'Bash' (B "cat '$R/50_Lang/AGENTS.md'")), (E 't2')), ''),
    @('ganz gelesen, spaeter gekuerzt: frei', @($l1, (E 't1'), (A 't2' 'Read' $la), (Kurz 't2' 1 137)), ''),
    @('gekuerzt und behalten: gesperrt', @($l1, $k1, $beide), '138'),
    @('gekuerzt, Rest nachgelesen, beide behalten: frei', @($l1, $k1, (L 't2' 138), (E 't2'), (K @('a-t1', 'e-t1', 'a-t2', 'e-t2'))), ''))) {
    Plane $f[0] 'Write' $zl @() $f[1] $(if ($f[2]) { $weiter } else { $istFrei }) $f[2]
}
Plane 'gekuerzt, verdichtet, nur der Rest danach gelesen: gesperrt' 'Write' $zl @() @($l1, $k1, (K @('a-t9')), (L 't2' 138), (E 't2')) { param($f, $h) Pruefe $f.titel (Nennt $h.grund '50_Lang/AGENTS.md') $h.grund }
Plane 'ohne Lesung: ganz lesen, mit Hinweis auf den Rest' 'Write' $zl @() @() { param($f, $h) Pruefe $f.titel ($h.grund -match 'einmal ganz lesen' -and $h.grund -match 'nur einen Teil') $h.grund }
Warte
Neu @($l1); $g = Lauf $zl 'Write'
Pruefe 'Ordner: Lesung noch ohne Ergebnis geht durch wie bisher' ($g -eq '') $g
Dazu @($k1); $g = Lauf $zl 'Write'
Pruefe 'Ordner: danach als gekuerzt erkannt, das bestandene Urteil faellt neu' ($g -match 'ab Zeile 138 mit offset') $g
Dazu @((L 't2' 138), (E 't2')); $g = Lauf $zl 'Write'
Pruefe 'Ordner: Rest nachgelesen, frei' ($g -eq '') $g
Neu @($r1); $g = Lauf
Pruefe 'Regelmodul: Lesung noch ohne Ergebnis geht durch wie bisher' ($g -eq '') $g
Dazu @($k1); $g = Lauf
Pruefe 'Regelmodul: danach als gekuerzt erkannt, das bestandene Urteil faellt neu' ((Nennt $g $git) -and $g -match 'ab Zeile 138 mit offset') $g
Lege $git

Warte
"8 Die Sperre haelt die Arbeit nie ganz an"
$tp = Transkript @($START); $sid = 'not-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$folge = @(1..5 | ForEach-Object { [string]((Hook 'Bash' $c @() @{} @() $tp $sid).grund -ne '') })
Pruefe 'viermal gesperrt, der fuenfte Versuch geht durch (Notausgang)' (($folge -join ',') -eq 'True,True,True,True,False') ($folge -join ',')
# Mehrere Aufrufe derselben Nachricht zaehlen als ein Versuch, sonst oeffnet ein Buendel den Notausgang ohne jedes Lesen
function Zug([string]$id) { return '{"type":"assistant","isSidechain":false,"message":{"id":"' + $id + '","content":[{"type":"text","text":"weiter"}]}}' }
$tp = Transkript @($START, (Zug 'msg_a')); $sid = 'zug-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$folge = @(1..6 | ForEach-Object { [string]((Hook 'Bash' $c @() @{} @() $tp $sid).grund -ne '') })
Pruefe 'sechs Aufrufe in einem Zug: alle gesperrt' (($folge -join ',') -eq 'True,True,True,True,True,True') ($folge -join ',')
$folge = @(foreach ($z in 'msg_b', 'msg_c', 'msg_d', 'msg_e') { [IO.File]::AppendAllText($tp, (Zug $z) + "`n", $utf8); [string]((Hook 'Bash' $c @() @{} @() $tp $sid).grund -ne '') })
Pruefe 'drei weitere Zuege gesperrt, im fuenften geht es durch' (($folge -join ',') -eq 'True,True,True,False') ($folge -join ',')
# Wer nach jeder Verdichtung neu liest, braucht den Notausgang nicht: Ein erkanntes Lesen setzt den Zaehler zurueck
$tp = Transkript @($START); $sid = 'runde-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$folge = @(foreach ($i in 1..6) {
    [IO.File]::AppendAllText($tp, (Zug "msg_r$i") + "`n", $utf8); $zu = (Hook 'Bash' $c @() @{} @() $tp $sid).grund -ne ''
    [IO.File]::AppendAllText($tp, (Z 'Read' @{ file_path = (P $git) }) + "`n", $utf8); $auf = (Hook 'Bash' $c @() @{} @() $tp $sid).grund -eq ''
    [IO.File]::AppendAllText($tp, $KOMPAKT + "`n", $utf8); [string]($zu -and $auf) })
Pruefe 'sechs Runden mit Lesen und Verdichtung: jedes Mal gesperrt, dann frei' (($folge -join ',') -eq 'True,True,True,True,True,True') ($folge -join ',')
$h = Hook 'Bash' $c @() @{} @() (Join-Path $basis 'gibt-es-nicht.jsonl')
Pruefe 'Session ohne Transkript: frei' ($h.code -eq 0 -and $h.grund -eq '') $h.grund
$h = Hook 'Bash' $c @() @{} @() (Transkript @('{"record":"message","role":"assistant","text":"anderes Format"}'))
Pruefe 'Verlauf in einem anderen Format: frei' ($h.grund -eq '') $h.grund
$leer = Join-Path $basis 'OhneModule'; New-Item -ItemType Directory -Force -Path (Join-Path $leer '30_Reise') | Out-Null
$h = Hook 'Bash' $c @() @{} @() '' '' $konfig $leer
Pruefe 'Repo ohne Regelmodule (Update nicht fertig): frei' ($h.grund -eq '') $h.grund
$kaputt = Join-Path $basis 'kaputt.json'; [IO.File]::WriteAllText($kaputt, '{ kaputt', $utf8)
$h = Hook 'Bash' $c @() @{} @() '' '' $kaputt
Pruefe 'kaputte Regeldatei: frei, Exit 0' ($h.code -eq 0 -and $h.grund -eq '') $h.grund
$h = Hook 'Bash' $c @() @{} @() $basis
Pruefe 'eigener Fehler (Transkript ist ein Ordner): Arbeit laeuft weiter' ($h.code -eq 0 -and $h.grund -eq '') $h.grund
function Modus([string]$m) { $p = Join-Path $basis "$m.json"; [IO.File]::WriteAllText($p, ([IO.File]::ReadAllText($konfig) -replace '"modus":\s*"\w+"', ('"modus": "' + $m + '"')), $utf8); return $p }
$h = Hook 'Bash' $c @() @{} @() '' '' (Modus 'aus')
Pruefe 'modus aus: frei' ($h.grund -eq '') $h.grund
$h = Hook 'Bash' $c @() @{} @() '' '' (Modus 'test')
Pruefe 'modus test: frei, nur protokolliert' ($h.grund -eq '') $h.grund
$h = Hook 'Bash' $c @() @{} @() '' '' (Modus 'test') $repo @{ LEO_PFLICHT_MODUS = 'scharf' }
Pruefe 'Umgebungsvariable hebt test auf scharf an' (Nennt $h.grund $git) $h.grund
$h = Hook 'Bash' $c @() @{} @() '' '' $konfig $repo @{ LEO_PFLICHT_MODUS = 'aus' }
Pruefe 'Umgebungsvariable kann scharf nicht lockern' (Nennt $h.grund $git) $h.grund
$e = Starte @('-File', $Skript, '-Repo', $repo, '-Konfig', $konfig, '-StandDir', $stand) 'kein json'
Pruefe 'kaputte Eingabe: Exit 0 ohne Ausgabe' ($e.code -eq 0 -and $e.aus -eq '') $e.aus
$tpG = Join-Path $basis 'gross.jsonl'; $w = New-Object IO.StreamWriter($tpG, $false, $utf8)
$fuell = '{"type":"user","message":{"content":"' + ('x' * 1000) + '"}}'; for ($i = 0; $i -lt 68000; $i++) { $w.WriteLine($fuell) }; $w.Dispose()
$uhr = [Diagnostics.Stopwatch]::StartNew(); $h = Hook 'Bash' $c @() @{} @() $tpG
Pruefe "Transkript ueber 64 MB: nicht gelesen, frei ($($uhr.ElapsedMilliseconds) ms)" ($h.grund -eq '' -and $uhr.ElapsedMilliseconds -lt 8000) $h.grund

Warte
"9 Ueber den Verteiler leo-hook.ps1"
$verteiler = Join-Path $PSScriptRoot 'leo-hook.ps1'
$kopie = Join-Path $basis 'kopie'
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')
foreach ($rel in $haertungsDateien) { $z = Join-Path $kopie $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null; Copy-Item -LiteralPath (Join-Path $echtesRepo $rel) -Destination $z }
$vk = Join-Path (Join-Path (Join-Path $kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
function Ueber([string]$projekt) {
    $o = @{ session_id = [guid]::NewGuid().ToString('N'); transcript_path = (Transkript @($START)); hook_event_name = 'PreToolUse'; tool_name = 'Bash'; tool_input = $c } | ConvertTo-Json -Compress -Depth 6
    return (Starte @('-File', $vk, '-Repo', $repo, '-Skript', 'guard-pflichtlektuere') $o @{ CLAUDE_PROJECT_DIR = $projekt })
}
$e = Ueber $repo
Pruefe 'Kopie der Sperren, Sitzung im Repo: gesperrt' ($e.code -eq 0 -and (Nennt (Lies $e.aus) $git)) $e.aus
$e = Ueber (Join-Path $basis 'AnderesProjekt')
Pruefe 'Kopie der Sperren, anderes Projekt: greift nicht' ($e.code -eq 0 -and $e.aus -eq '') $e.aus
Pruefe 'Sperre und Regeln gehoeren zur Kopie' (@($haertungsDateien | Where-Object { $_ -like '*pflichtlektuere*' }).Count -eq 2 -and $sperrNamen -contains 'guard-pflichtlektuere' -and @($sperrZusatz | Where-Object { $_.name -eq 'guard-pflichtlektuere' -and $_.ereignis -eq 'Stop' }).Count -eq 1)

Warte
"10 Protokoll"
$zeilen = @(Get-Content -LiteralPath (Join-Path $stand 'protokoll.jsonl') -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json })
$eigen = @($zeilen | Where-Object { $_.fehler })
Pruefe 'eigene Fehler nur in den drei gestellten Faellen' ($eigen.Count -eq 3) (($eigen | Select-Object -First 5 | ConvertTo-Json -Compress))
Pruefe 'Notausgang steht im Protokoll' (@($zeilen | Where-Object { $_.notausgang }).Count -eq 2)
$e = Starte @('-File', $Skript, '-Protokoll', '-StandDir', $stand, '-Repo', $repo, '-Konfig', $konfig) ''
Pruefe 'Auswertung des Protokolls nennt Fehler und Notausgang' ($e.aus -match 'eigene Fehler der Sperre: 3' -and $e.aus -match 'Notausgang: 2') $e.aus
}

Remove-Item -LiteralPath $basis -Recurse -Force
""
"$nr Pruefungen, $fehler Fehler ($Exe$(if ($Teil) { ", Teil $Teil" }))"
if ($fehler) { exit 1 } else { "Alle $nr Faelle gruen."; exit 0 }
