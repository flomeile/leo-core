# eigene-regeln-pruefen-tests.ps1
# Regressionsreihe fuer eigene-regeln-pruefen.ps1 (seit 7.0) mit einem Wegwerf-Repo im Temp-Ordner.
#   pwsh -NoProfile -File 00_INDEX\scripts\eigene-regeln-pruefen-tests.ps1
#   pwsh -NoProfile -File 00_INDEX\scripts\eigene-regeln-pruefen-tests.ps1 -Exe powershell
# Bewusst ASCII-only; Umlaute entstehen ueber [char].
param([string]$Exe = 'pwsh')

$utf8 = New-Object System.Text.UTF8Encoding($false)
try { [Console]::OutputEncoding = $utf8 } catch { }
$skript = Join-Path $PSScriptRoot 'eigene-regeln-pruefen.ps1'
$exePfad = (Get-Command $Exe -ErrorAction Stop).Source
$k = Join-Path ([System.IO.Path]::GetTempPath()) ('eigene regeln ' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$ue = [string][char]0xFC
$fehler = 0; $anzahl = 0
function Pruefe([string]$name, [bool]$gut, [string]$zeige = '') { $script:anzahl++; if ($gut) { "ok          $name" } else { $script:fehler++; "ABWEICHUNG  $name  $zeige" } }
function Schreibe([string]$rel, [string]$t) { $p = Join-Path $k $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null; [System.IO.File]::WriteAllText($p, $t, $utf8) }
function G { & git -C $k -c user.name=Test -c user.email=test@example.org -c core.autocrlf=false -c commit.gpgsign=false -c core.hooksPath=/dev/null @args 2>&1 | Out-Null }
function Lauf([string[]]$mehr = @()) {
    $aus = & $exePfad -NoProfile -ExecutionPolicy Bypass -File $skript -Repo $k @mehr 2>&1 | Out-String
    return @{ code = $LASTEXITCODE; out = $aus }
}
try {
    New-Item -ItemType Directory -Force -Path $k | Out-Null
    $kopf = "---`ntitel: Regeln`nversion: 1.0`n---`n`n"
    $auto = "<!-- AUTO:ROLLEN:BEGIN -->`n{0}`n<!-- AUTO:ROLLEN:END -->`n"
    $kern = "# Regeln`n`nErste Regel des Kerns. Zweite Regel f${ue}r alle.`n`n- Dritte Regel mit Punkt.`n`n"
    G init -q
    Schreibe 'AGENTS.md' ($kopf + $kern + ($auto -f 'leer'))
    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 1.0 |`n"
    G add -- AGENTS.md MEIN-SYSTEM.md; G commit -q -m eins; G tag v1.0

    $neu = $kopf.Replace('version: 1.0', 'version: 2.0')
    $r = Lauf
    Pruefe '1 noch nichts eingespielt: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'dieselbe Version 1\.0') $r.out
    Schreibe 'AGENTS.md' ($neu + $kern)
    $r = Lauf
    Pruefe '1a Update ohne eigene Saetze' ($r.code -eq 0 -and $r.out -match 'Keine eigenen Saetze') $r.out
    Schreibe 'AGENTS.md' $kern
    $r = Lauf
    Pruefe '1b Zeile version: fehlt: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'fehlt die Zeile version') $r.out

    # Der Besitzer ergaenzt zwei Saetze, formuliert einen um und hat eigene Rollen im automatischen Block.
    $eigen = $kern.Replace('Zweite Regel', 'Meine zweite Regel') + "Briefe gr${ue}ssen immer mit Namen. Sonntags wird nicht committet.`n`nEigene Listen liegen in 10_System\Regeln\Listen.md.`n`n- Kalender`n`n"
    Schreibe 'AGENTS.md' ($kopf + $eigen + ($auto -f '| 20_Garten | Gartenberater |'))
    G add -- AGENTS.md; G commit -q -m zwei
    $stand = (& git -C $k rev-parse HEAD).Trim()

    # Update: neue AGENTS.md, ein Modul; ein Satz im Kern, einer in MEIN-SYSTEM.md, einer im Modul mit Umbruch.
    Schreibe 'AGENTS.md' ($neu + "# Regeln`r`n`r`nErste Regel des Kerns.`r`nBriefe gr${ue}ssen immer mit Namen.`r`nEigene Listen liegen in 10_System\Regeln\Listen.md.`r`nDer Kalender ist ein fremdes System.`r`n")
    Schreibe '10_System/Regeln/Git.md' "Dritte Regel mit Punkt.`n`nMeine zweite`nRegel f${ue}r alle.`n"
    $r = Lauf
    Pruefe '2 ein Satz fehlt: gemeldet mit Exitcode 1' ($r.code -eq 1 -and $r.out -match 'FEHLT: Sonntags wird nicht committet\.' -and $r.out -match '1 von 5') $r.out
    Pruefe '2a kurzer Eintrag: selbst nachsehen' ($r.out -match 'KURZ[^\n]*: Kalender' -and $r.out -match '1 kurze Eintraege') $r.out
    Pruefe '3 Fundort im Kern, Umlaut heil' ($r.out.Contains("steht in AGENTS.md: Briefe gr${ue}ssen immer mit Namen.")) $r.out
    Pruefe '4 Fundort im Modul, Umbruch egal' ($r.out -match 'steht in 10_System/Regeln/Git\.md: Meine zweite Regel') $r.out
    Pruefe '5 automatischer Block zaehlt nicht' ($r.out -notmatch 'Gartenberater') $r.out

    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 2.0 |`n`nSonntags wird nicht committet.`n"
    $r = Lauf
    Pruefe '6 alles da: Exitcode 0' ($r.code -eq 0 -and $r.out -match 'Alle 5 eigenen Saetze sind noch da') $r.out

    Schreibe '10_System/Regeln/Git.md' "Dritte Regel mit Punkt.`n`nMeine zweite Regel f${ue}r alle.`nZweite Regel f${ue}r alle.`n"
    $r = Lauf
    Pruefe '7 umformulierter Satz steht wieder da' ($r.code -eq 0 -and $r.out -match 'steht wieder in 10_System/Regeln/Git\.md: Zweite Regel' -and $r.out -match '1 Saetze, die der Besitzer') $r.out

    # Ein Satz, der nur im Verzeichnis der Abweichungen (Abschnitt 3) steht, wirkt nicht und gilt als verloren.
    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 2.0 |`n`n## 2. Regeln`n`nleer`n`n## 3. Gebaut`n`n- AGENTS.md: Sonntags wird nicht committet.`n`n## 4. Stand`n"
    $r = Lauf
    Pruefe '7a nur in Abschnitt 3 genannt: fehlt' ($r.code -eq 1 -and $r.out -match 'FEHLT: Sonntags') $r.out
    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 2.0 |`n`n## 2. Regeln`n`nSonntags wird nicht committet.`n`n## 3. Gebaut`n"
    $r = Lauf
    Pruefe '7b in Abschnitt 2: da' ($r.code -eq 0) $r.out

    # Umgezogen in die lokale AGENTS.md eines Themenordners: zaehlt als Fundort
    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 2.0 |`n`n## 2. Regeln`n`nleer`n"
    Schreibe '20_Test/AGENTS.md' "# Rolle: Tester`n`nSonntags wird nicht committet.`n"
    $r = Lauf
    Pruefe '7c in der lokalen AGENTS.md: da' ($r.code -eq 0 -and $r.out -match 'steht in 20_Test/AGENTS.md: Sonntags') $r.out
    # Stand der Satz dort schon vor dem Update, belegt das nichts ueber den Kern.
    G branch vorher; G checkout -q vorher; G add -- 20_Test/AGENTS.md; G commit -q -m lokal; $standLokal = (& git -C $k rev-parse HEAD).Trim()
    $r = Lauf @('-Stand', $standLokal)
    Pruefe '7d stand schon vorher auch lokal: fehlt im Kern' ($r.code -eq 1 -and $r.out -match 'FEHLT: Sonntags') $r.out
    G rm -q --cached 20_Test/AGENTS.md; G commit -q -m weg
    Remove-Item -LiteralPath (Join-Path $k '20_Test/AGENTS.md') -Force
    Schreibe 'MEIN-SYSTEM.md' "| Eingespielte Version | 2.0 |`n`n## 2. Regeln`n`nSonntags wird nicht committet.`n`n## 3. Gebaut`n"

    G add -- AGENTS.md MEIN-SYSTEM.md 10_System/Regeln/Git.md; G commit -q -m drei
    $r = Lauf @('-Stand', $stand)
    Pruefe '8 nach dem Commit mit -Stand' ($r.code -eq 0 -and $r.out -match 'Alle 5 eigenen') $r.out
    $r = Lauf
    Pruefe '9 Version ohne Tag: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'v2\.0 ist nicht erreichbar') $r.out
    $r = Lauf @('-Stand', $stand, '-Von', 'v1.0')
    Pruefe '10 Version von Hand' ($r.code -eq 0) $r.out
    # Der Stand traegt schon die geteilte AGENTS.md: Es gibt nichts zu vergleichen, auch wenn Saetze fehlen.
    Schreibe 'AGENTS.md' ($neu + "# Regeln`n`nErste Regel des Kerns.`n`n| Git | ``10_System\Regeln\Git.md`` |`n")
    G add -- AGENTS.md; G commit -q -m geteilt
    $r = Lauf @('-Von', 'v1.0')
    Pruefe '10a Backup mitten im Update: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'dieselbe Version 2\.0') $r.out
    $r = Lauf @('-Stand', 'HEAD', '-Von', 'v1.0')
    Pruefe '10b neuer Stand ausdruecklich genannt: nicht pruefbar' ($r.code -eq 2) $r.out
    G tag v2.0
    $r = Lauf
    Pruefe '10c nach dem Commit ohne -Stand: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'dieselbe Version 2\.0') $r.out
    $r = Lauf @('-Stand', 'HEAD')
    Pruefe '10e nach dem Commit mit -Stand HEAD: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'dieselbe Version 2\.0') $r.out
    $r = Lauf @('-Stand', $stand)
    Pruefe '10d derselbe Zustand mit -Stand: Verlust gemeldet' ($r.code -eq 1 -and $r.out -match 'FEHLT: Briefe') $r.out
    Schreibe 'MEIN-SYSTEM.md' "keine Tabelle`n"; G add -- MEIN-SYSTEM.md; G commit -q -m vier
    $r = Lauf
    Pruefe '11 Version unlesbar: nicht pruefbar' ($r.code -eq 2 -and $r.out -match 'keine lesbare Version') $r.out
} finally { if (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue } }
""
if ($fehler) { "$fehler von $anzahl Faellen ABWEICHEND"; exit 1 }
"Alle $anzahl Faelle wie erwartet"
