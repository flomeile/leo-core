# sperre-haerten.ps1
# Zweck: Richtet die Haertung der Standardsperre mit verwalteten Einstellungen von Claude Code ein
# (Managed Settings, AGENTS.md Abschnitt 18, seit 5.1). Danach kann der Agent seine eigenen
# Sperren nicht mehr abschalten oder umschreiben, auch nicht mit Absicht: Hooks und Sperrlisten
# liegen dann in einem Systemordner, den nur ein Administrator aendern kann.
#
# NUR DER BESITZER FUEHRT ES AUS, in seinem eigenen Fenster. Es fragt einmal nach und fordert
# dann Administratorrechte an: unter Windows im Fenster der Benutzerkontensteuerung, auf dem Mac
# mit dem Passwort. Der Agent kann es nicht starten (guard-workspace.ps1 blockiert den Aufruf und
# jede Rechteerhoehung aus einer Session). Drei Regeln dazu: Claude nie "als Administrator
# ausfuehren", die Benutzerkontensteuerung nie abschalten, und nie eine Abfrage der
# Benutzerkontensteuerung oder ein Passwortfenster bestaetigen, das man nicht selbst ausgeloest hat.
#
# WAS ES EINRICHTET:
#   1. Eine Schutzkopie der neun Sperren (seit 6.1 die Finanz-Sperre samt sicherheitsmail.json, seit 6.2 der
#      Fremd-Modus samt fremdinhalt.json, seit 7.0 die Pflichtlektuere samt pflichtlektuere.json), ihrer gemeinsamen
#      Logik, des Verteilers leo-hook.ps1 und der drei Freigabelisten unter <Systemordner>\leo\<Repo-Name>.
#   2. Eine eigene Datei in <Systemordner>\managed-settings.d (eine bestehende managed-settings.json
#      der IT bleibt unangetastet) mit:
#      - allowManagedHooksOnly: Hooks aus den Projekt- und Benutzereinstellungen laufen nicht mehr,
#        nur diese. Das gilt fuer alle Projekte auf dem Rechner.
#      - allen Kern-Hooks des Leo-Kinds ueber den Verteiler; die Sperren greifen seit 6.0 in jedem
#        Projekt des Rechners (ausserhalb des Leo-Kinds ist der Projektordner der Arbeitsbereich).
#      - "onFailure": "block" fuer die Sperren und den Lese-Verboten fuer Zugangsdaten.
#      - auf dem Mac auf Wunsch (-Sandbox) die eingebaute Sandbox von Claude Code, ebenfalls fest.
#   Systemordner: Windows C:\Program Files\ClaudeCode, macOS /Library/Application Support/ClaudeCode,
#   Linux /etc/claude-code.
#
# NACH JEDEM UPDATE UND JEDER FREIGABE: Die Schutzkopie aendert sich nicht von selbst. freigeben.ps1
# uebernimmt eine Freigabe selbst (mit einer Abfrage nach Adminrechten); nach einem Update meldet der
# Health-Check die Abweichung, und der Besitzer fuehrt diesen Befehl erneut aus.
#
# AUFRUF:
#   Windows:  powershell -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\sperre-haerten.ps1"
#   macOS:    sudo pwsh -NoProfile -File "<Repo>/00_INDEX/scripts/sperre-haerten.ps1"
#   -Pruefen     zeigt nur den Stand, braucht keine Adminrechte
#   -Entfernen   nimmt die Haertung zurueck
#   -Zurueck     geht auf den Stand vor dem letzten Haerten zurueck (seit 6.7); erneut ausgefuehrt einen weiteren
#                Stand. Braucht weder Netz noch Claude Code. Jedes Haerten, das etwas aendert, legt den bisher
#                geltenden Stand neben der Schutzkopie ab (<Systemordner>/leo/<Repo-Name>-staende, die fuenf
#                juengsten). Zurueck gehen die Sperren und die verwalteten Einstellungen. Die drei Freigabelisten
#                bleiben, wie sie jetzt gelten: Eine inzwischen entzogene Freigabe darf nicht still zurueckkommen.
#   -NurListen   uebernimmt nur die drei Freigabelisten (ruft freigeben.ps1 auf)
#   -Sandbox     macOS/Linux: zusaetzlich die Sandbox fest einschalten (gilt fuer alle Projekte)
# Testparameter: -Ziel <Ordner> ersetzt den Systemordner und laeuft ohne Rueckfrage und ohne Adminrechte.
# ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7.
param(
    [switch]$Pruefen,
    [switch]$Entfernen,
    [switch]$Zurueck,
    [switch]$NurListen,
    [switch]$Sandbox,
    [string]$Ziel = '',
    [switch]$Erhoeht,
    [string]$Protokoll = '',
    [string]$Stand = ''
)
# -Stand <commit> (seit der vierten Pruefung von 6.0): der auf dem Grundgeruest gepruefte Commit der eingespielten
# Version. Die Schutzkopie der Sperren kommt aus diesem Commit, nie aus der Arbeitskopie, die der Agent beschreiben
# kann. Der Lauf im eigenen Fenster prueft ihn und gibt ihn an den erhoehten Lauf weiter; in der Testreihe (-Ziel)
# ohne -Stand gilt die Arbeitskopie.

$ErrorActionPreference = 'Stop'
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')
$repo = Normalize-AbsolutePath (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$ort = Get-HaertungsOrt $repo $Ziel
$test = [bool]$Ziel
$staende = $ort.kopie + '-staende'

# Vollstaendige frueher geltende Staende, juengster zuerst. Der Ordnername ist der Zeitpunkt der Abloesung.
function Get-Staende {
    if (-not (Test-Path -LiteralPath $staende)) { return @() }
    return @(Get-ChildItem -LiteralPath $staende -Directory | Where-Object {
        (Test-StandLesbar $_.FullName) -and
        (@(Get-KopieFehlt (Join-Path $_.FullName 'kopie')).Count -eq 0) } | Sort-Object Name -Descending)
}
# Beschaedigt (Einstellungen nicht lesbar oder eine Sperre leer, etwa nach einem Stromausfall): zaehlt nicht als Stand.
function Test-StandLesbar([string]$ordner) {
    $e = Join-Path $ordner 'einstellungen.json'
    if (-not (Test-Path -LiteralPath $e)) { return $false }
    try { $j = [System.IO.File]::ReadAllText($e) | ConvertFrom-Json } catch { return $false }
    if (-not $j -or -not $j.hooks) { return $false }
    return (@(Get-ChildItem -LiteralPath (Join-Path $ordner 'kopie') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -eq 0 -and $_.Name -match '\.(ps1|json)$' }).Count -eq 0)
}
$keinStand = "Kein frueherer Stand gespeichert, nichts geaendert. Ganz ausschalten geht mit -Entfernen."

function Melde([string]$t) {
    $t
    if ($Protokoll) { Add-Content -LiteralPath $Protokoll -Value $t -Encoding UTF8 }
}

if ($Pruefen) {
    $s = Get-HaertungsStand $repo $ort
    "Haertung fuer $repo"
    "  Systemordner:  $($ort.system)"
    "  Stand:         $($s.stand)"
    foreach ($a in $s.abweichend) { "  weicht ab:     $a" }
    $st = @(Get-Staende)
    if ($st.Count) { "  Rueckweg:      $($st.Count) frueherer Stand/Staende, der juengste galt bis $($st[0].Name) (-Zurueck)" }
    if ($s.stand -eq 'fehlt') { exit 1 }
    exit 0
}

if ($Zurueck -and ($Entfernen -or $NurListen)) { "-Zurueck geht nur allein, ohne -Entfernen und -NurListen. Nichts geaendert."; exit 1 }
$einrichten = -not ($Entfernen -or $NurListen -or $Zurueck)

# --- Nie im Repo des Herausgebers (seit 5.2) --------------------------------------------------
# Auf dem Rechner, auf dem das Grundgeruest gebaut wird, ist kein Leo-Kind eingerichtet; die
# Haertung wuerde dort die Hooks aller anderen Projekte abschalten, auch die eines eigenen
# Systems. Erkannt am Release-Gate, das nur der Herausgeber lokal setzt (git config leo.releaseGate).
if (-not $test) {
    $ErrorActionPreference = 'Continue'
    $gate = & git -C $repo config --get leo.releaseGate 2>$null
    $ErrorActionPreference = 'Stop'
    if ($gate) {
        "Abgebrochen: Das ist das Repo des Herausgebers (git config leo.releaseGate ist gesetzt), kein Leo-Kind. Die Haertung wuerde auf diesem Rechner die Hooks aller anderen Projekte abschalten. Nichts geaendert."
        exit 3
    }
}

# --- Rueckfrage und Rechteerhoehung (nicht in der Testreihe) ----------------------------------
function Test-Admin {
    if ($isWindowsHost) {
        return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    return ((& id -u) -eq '0')
}
if (-not $test -and -not $Erhoeht) {
    if ([Console]::IsInputRedirected) {
        "sperre-haerten.ps1 laeuft nur in deinem eigenen Fenster, weil es nachfragt und Adminrechte anfordert. Aus einer Agenten-Session heraus ist es gesperrt (AGENTS.md Abschnitt 18). Nichts geaendert."
        exit 2
    }
    ""
    if ($Entfernen) { "Haertung entfernen fuer $repo." }
    elseif ($NurListen) { "Die Freigabelisten in die Schutzkopie uebernehmen, damit die Aenderung gilt." }
    elseif ($Zurueck) {
        $st = @(Get-Staende)
        if (-not $st.Count) { $keinStand; exit 1 }
        "Sperren zuruecksetzen fuer $repo"
        "  - Es gelten danach wieder die Sperren, die bis $($st[0].Name) aktiv waren."
        if (Test-Path -LiteralPath $ort.kopie) { "  - Deine Freigaben und gesperrten Pfade bleiben, wie sie jetzt gelten." }
        else { "  - Die Haertung ist gerade entfernt: Es gelten auch die Freigabelisten aus diesem Stand." }
        "  - Die Dateien in deinem Repo bleiben unveraendert. Erneutes Haerten (ohne -Zurueck) holt den neuen Stand wieder."
    }
    else {
        "Haertung einrichten fuer $repo"
        ""
        "  - Die Sperren deines Agenten kommen in einen Systemordner, den nur ein Administrator aendern kann:"
        "    $($ort.kopie)"
        "  - Claude Code fuehrt danach nur noch diese Hooks aus, in allen Projekten auf diesem Rechner."
        "    Eigene Hooks anderer Projekte laufen dann nicht mehr. Die Sperren greifen in jedem Projekt:"
        "    ausserhalb des Repos deines Agenten ist der Projektordner der Arbeitsbereich."
        "  - Nach jedem Update deines Agenten fuehrst du diesen Befehl erneut aus (der Health-Check meldet es)."
        "  - Drei Regeln: Claude nie 'als Administrator ausfuehren', die Benutzerkontensteuerung nie"
        "    abschalten, und nie eine Rechteabfrage bestaetigen, die du nicht selbst ausgeloest hast."
    }
    ""
    # Der gepruefte Stand der Sperren (seit der vierten Pruefung von 6.0). Ohne ihn wird nichts eingerichtet: Die
    # Arbeitskopie kann der Agent veraendert haben, und genau davor soll die Haertung schuetzen.
    if ($einrichten) {
        $gp = Get-GeprueftStand $repo
        if (-not $gp.stand) { "Abgebrochen, nichts geaendert: Der gepruefte Stand der Sperren laesst sich nicht feststellen ($($gp.grund)). Mit Netz und abgeschlossenem Update erneut ausfuehren."; exit 1 }
        $Stand = $gp.stand
        $abw = @()
        foreach ($rel in $haertungsDateien) {
            $q = Join-Path $repo $rel
            $alt = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            $imTag = & git --no-replace-objects -C $repo show ($Stand + ':' + $rel) 2>$null | Out-String
            $ErrorActionPreference = $alt
            $hier = if (Test-Path -LiteralPath $q) { [System.IO.File]::ReadAllText($q) } else { '' }
            if (($imTag -replace '\s', '') -ne ($hier -replace '\s', '')) { $abw += $rel }
        }
        if ($abw.Count -gt 0) {
            "  Diese Sperren weichen im Repo vom geprueften Stand $($gp.version) ab; eingerichtet wird der gepruefte Stand:"
            foreach ($a in $abw) { "    $a" }
            ""
        }
    }
    # Die Listen kommen aus dem Repo, das der Agent beschreiben kann (seit der vierten Pruefung von 6.0): Jede Zeile, die
    # sich gegenueber der geltenden Kopie aendert, steht vor der Bestaetigung hier, damit keine Freigabe unbemerkt mitgeht.
    if ($einrichten) {
        $hinweis = $false
        foreach ($rel in $haertungsListen) {
            $q = Join-Path $repo $rel; $k = Join-Path $ort.kopie $rel
            $qz = @(if (Test-Path -LiteralPath $q) { Get-Content -LiteralPath $q -Encoding UTF8 | ForEach-Object { ($_ -split '#')[0].Trim() } | Where-Object { $_ } })
            $kz = @(if (Test-Path -LiteralPath $k) { Get-Content -LiteralPath $k -Encoding UTF8 | ForEach-Object { ($_ -split '#')[0].Trim() } | Where-Object { $_ } })
            $plus = @($qz | Where-Object { $kz -notcontains $_ }); $minus = @($kz | Where-Object { $qz -notcontains $_ })
            if ($plus.Count -or $minus.Count) {
                $hinweis = $true
                "  Neu geltend in $rel" + ":"
                foreach ($z in $plus) { "    + $z" }
                foreach ($z in $minus) { "    - $z" }
            }
        }
        if ($hinweis) { "  Steht oben eine Zeile, die du nicht selbst eingetragen hast, antworte n."; "" }
    }
    # Beim Uebernehmen der Listen hat der Besitzer in freigeben.ps1 schon bestaetigt.
    if (-not $NurListen) {
        $antwort = Read-Host "Fortfahren? Danach fragt dein System nach Administratorrechten. (j/n)"
        if ($antwort -notmatch '^\s*(j|ja|y|yes)\s*$') { "Abgebrochen, nichts geaendert."; exit 1 }
    }
    if (-not (Test-Admin)) {
        $schalter = @()
        if ($Entfernen) { $schalter += '-Entfernen' }
        if ($Zurueck) { $schalter += '-Zurueck' }
        if ($NurListen) { $schalter += '-NurListen' }
        if ($Sandbox) { $schalter += '-Sandbox' }
        if ($Stand -match '^[0-9a-f]{40}$') { $schalter += ('-Stand ' + $Stand) }
        if ($isWindowsHost) {
            $log = Join-Path ([System.IO.Path]::GetTempPath()) ('leo-haerten-' + [System.Guid]::NewGuid().ToString('N') + '.log')
            $argl = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Erhoeht -Protokoll "' + $log + '" ' + ($schalter -join ' ')
            try { Start-Process -FilePath 'powershell' -Verb RunAs -Wait -ArgumentList $argl }
            catch { "Die Benutzerkontensteuerung wurde abgelehnt. Nichts geaendert."; exit 1 }
            if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Encoding UTF8; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue }
            else { "Kein Ergebnis vom erhoehten Lauf erhalten. Pruefen mit -Pruefen." }
            exit 0
        }
        $pw = Join-Path $PSHOME 'pwsh'
        # "-Stand <commit>" sind hier zwei Argumente; als eines uebergeben, ging der gepruefte Commit still verloren.
        $einzeln = @($schalter | ForEach-Object { $_ -split ' ' })
        & sudo $pw -NoProfile -File $PSCommandPath -Erhoeht @einzeln
        exit $LASTEXITCODE
    }
}

try {
    # --- Entfernen ------------------------------------------------------------------------------
    if ($Entfernen) {
        if (Test-Path -LiteralPath $ort.dropin) { Remove-Item -LiteralPath $ort.dropin -Force }
        if (Test-Path -LiteralPath $ort.kopie) { Remove-Item -LiteralPath $ort.kopie -Recurse -Force }
        Melde "Haertung entfernt. Ab dem naechsten Start von Claude Code gelten wieder die Hooks aus dem Repo."
        exit 0
    }

    # --- Zurueck auf den Stand davor (seit 6.7) ---------------------------------------------------
    if ($Zurueck) {
        $st = @(Get-Staende)
        if (-not $st.Count) { Melde $keinStand; exit 1 }
        $stand0 = $st[0]
        $listenJetzt = $null
        if (Test-Path -LiteralPath $ort.kopie) {
            $listenJetzt = @{}
            foreach ($rel in $haertungsListen) { $k = Join-Path $ort.kopie $rel; if (Test-Path -LiteralPath $k) { $listenJetzt[$rel] = [System.IO.File]::ReadAllBytes($k) } }
            Remove-Item -LiteralPath $ort.kopie -Recurse -Force
        }
        Copy-Item -LiteralPath (Join-Path $stand0.FullName 'kopie') -Destination $ort.kopie -Recurse -Force
        if ($null -ne $listenJetzt) {
            foreach ($rel in $haertungsListen) {
                $k = Join-Path $ort.kopie $rel
                if ($listenJetzt.ContainsKey($rel)) { [System.IO.File]::WriteAllBytes($k, $listenJetzt[$rel]) }
                elseif (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Force }
            }
        }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ort.dropin) | Out-Null
        Copy-Item -LiteralPath (Join-Path $stand0.FullName 'einstellungen.json') -Destination $ort.dropin -Force
        # Erst nach dem Zurueckkopieren weg, damit ein Abbruch mittendrin den Stand nicht kostet.
        Remove-Item -LiteralPath $stand0.FullName -Recurse -Force
        Melde "Zurueckgesetzt: Es gelten wieder die Sperren, die bis $($stand0.Name) aktiv waren."
        Melde "Wirkt ab dem naechsten Start von Claude Code (die App ganz schliessen und neu starten)."
        exit 0
    }

    # --- Schutzkopie ----------------------------------------------------------------------------
    # Ohne gepruefen Stand richtet nur die Testreihe ein (aus der Arbeitskopie); ein erhoehter Lauf ohne -Stand,
    # etwa direkt in einem Admin-Fenster gestartet, prueft selbst.
    if (-not $NurListen -and -not $test -and $Stand -notmatch '^[0-9a-f]{40}$') {
        $gp = Get-GeprueftStand $repo
        if (-not $gp.stand) { Melde "Abgebrochen, nichts geaendert: Der gepruefte Stand der Sperren laesst sich nicht feststellen ($($gp.grund))."; exit 1 }
        $Stand = $gp.stand
    }
    $blobs = @{}
    if (-not $NurListen -and $Stand -match '^[0-9a-f]{40}$') {
        foreach ($rel in $haertungsDateien) {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = 'git'
            $psi.Arguments = '-c safe.directory=* --no-replace-objects -C "' + $repo + '" cat-file blob "' + $Stand + ':' + $rel + '"'
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $msB = New-Object System.IO.MemoryStream
            $p.StandardOutput.BaseStream.CopyTo($msB); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
            if ($p.ExitCode -ne 0) { Melde "Abgebrochen, nichts geaendert: $rel fehlt im geprueften Stand $Stand."; exit 1 }
            $blobs[$rel] = $msB.ToArray()
        }
    }
    # Seit 6.7 steht alles fest, bevor etwas geschrieben wird: Laesst sich .claude/settings.json nicht lesen, bleibt die
    # geltende Haertung, wie sie ist (vorher war die Schutzkopie dann schon erneuert).
    if (-not $NurListen) {
        # --- Verwaltete Einstellungen ---------------------------------------------------------------
        $exe = if ($isWindowsHost) { 'powershell -NoProfile -ExecutionPolicy Bypass -File' } else { '"' + (Join-Path $PSHOME 'pwsh') + '" -NoProfile -File' }
        $verteiler = Join-Path (Join-Path (Join-Path $ort.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
        $kernRx = '00_INDEX[\\/]+scripts[\\/]+(guard-read|guard-workspace|guard-git|guard-mail|guard-fremdsysteme|guard-extern|guard-finanzen|guard-fremdinhalt|guard-pflichtlektuere|eingehaengte-repos-aktuell|pruef-frontmatter|version-check)\.ps1"?(?:\s+-Hook\s+(\w+))?'
        # Seit 6.3 starten die Projektdateien die Sperren ueber den Verteiler im Repo (leo-hook.ps1 -Repo ... -Skript <name>);
        # beide Formen gelten als Kern-Hook, sonst fehlten die Sperren in den verwalteten Einstellungen.
        $verteilerRx = '00_INDEX[\\/]+scripts[\\/]+leo-hook\.ps1"?\s+-Repo\s+(?:"[^"]*"|\S+)\s+-Skript\s+(guard-read|guard-workspace|guard-git|guard-mail|guard-fremdsysteme|guard-extern|guard-finanzen|guard-fremdinhalt|guard-pflichtlektuere)(?:\s+-Hook\s+(\w+))?'
        $settings = Get-Content -LiteralPath (Join-Path (Join-Path $repo '.claude') 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $hooks = [ordered]@{}
        $fremd = @()
        foreach ($ereignis in $settings.hooks.PSObject.Properties) {
            $gruppen = @()
            foreach ($gruppe in @($ereignis.Value)) {
                $neue = @()
                foreach ($h in @($gruppe.hooks)) {
                    if ([string]$h.type -eq 'command' -and ([string]$h.command -match $verteilerRx -or [string]$h.command -match $kernRx)) {
                        $name = $matches[1]
                        $cmd = $exe + ' "' + $verteiler + '" -Repo "' + $repo + '" -Skript ' + $name
                        if ($matches[2]) { $cmd += ' -Hook ' + $matches[2] }
                        $e = [ordered]@{ type = 'command'; command = $cmd }
                        if ($h.timeout) { $e.timeout = $h.timeout }
                        if ($ereignis.Name -eq 'PreToolUse' -and $name -like 'guard-*') { $e.onFailure = 'block' }
                        $neue += $e
                    } else { $fremd += ($ereignis.Name + ': ' + [string]$h.command) }
                }
                if ($neue.Count -gt 0) {
                    $g = [ordered]@{}
                    if ($gruppe.matcher) { $g.matcher = $gruppe.matcher }
                    # Der Matcher einer Sperre kommt aus lib\arbeitsbereich.ps1, nicht aus der Projektdatei, die der Agent
                    # beschreiben kann (seit der vierten Pruefung von 6.0).
                    $sp = @($neue | ForEach-Object { if ([string]$_.command -match '-Skript (guard-[a-z-]+)') { $matches[1] } } | Select-Object -First 1)
                    if ($ereignis.Name -eq 'PreToolUse' -and $sp.Count -gt 0 -and $matcherJe.ContainsKey($sp[0])) { $g.matcher = $matcherJe[$sp[0]] }
                    # Seit 6.1 auch fuer die Sperren nach dem Werkzeugaufruf und beim Sessionstart ($sperrZusatz).
                    if ($ereignis.Name -ne 'PreToolUse' -and $sp.Count -gt 0) {
                        $zs = @($sperrZusatz | Where-Object { $_.name -eq $sp[0] -and $_.ereignis -eq $ereignis.Name })
                        if ($zs.Count -gt 0) { if ($zs[0].timeout) { foreach ($n in @($neue | Where-Object { [string]$_.command -match ('-Skript ' + $sp[0] + '$') })) { $n.timeout = $zs[0].timeout } }; if ($zs[0].matcher) { $g.matcher = $zs[0].matcher } elseif ($g.Contains('matcher')) { $g.Remove('matcher') } }
                    }
                    $g.hooks = $neue
                    $gruppen += $g
                }
            }
            if ($gruppen.Count -gt 0) { $hooks[$ereignis.Name] = $gruppen }
        }
        # Jede Sperre steht in der Haertung, auch wenn ihr Eintrag in der Projektdatei fehlt (seit der vierten Pruefung von
        # 6.0: wer den Eintrag dort loeschte, nahm die Sperre sonst aus der Haertung).
        $vorhanden = @()
        if ($hooks.Contains('PreToolUse')) { foreach ($g in @($hooks['PreToolUse'])) { foreach ($h in @($g.hooks)) { if ([string]$h.command -match '-Skript (guard-[a-z-]+)') { $vorhanden += $matches[1] } } } }
        $ergaenzt = @()
        foreach ($s in $sperrNamen) {
            if ($vorhanden -contains $s) { continue }
            $e = [ordered]@{ type = 'command'; command = ($exe + ' "' + $verteiler + '" -Repo "' + $repo + '" -Skript ' + $s); onFailure = 'block' }
            $ergaenzt += [ordered]@{ matcher = $matcherJe[$s]; hooks = @($e) }
        }
        if ($ergaenzt.Count -gt 0) { $hooks['PreToolUse'] = @(@($hooks['PreToolUse']) + $ergaenzt | Where-Object { $_ }) }
        # Dasselbe fuer die Sperren nach dem Werkzeugaufruf und beim Sessionstart (seit 6.1), ohne "onFailure".
        foreach ($z in $sperrZusatz) {
            $da = $false
            if ($hooks.Contains($z.ereignis)) { foreach ($g in @($hooks[$z.ereignis])) { foreach ($h in @($g.hooks)) { if ([string]$h.command -match ('-Skript ' + [regex]::Escape($z.name) + '$')) { $da = $true } } } }
            if ($da) { continue }
            $e = [ordered]@{ type = 'command'; command = ($exe + ' "' + $verteiler + '" -Repo "' + $repo + '" -Skript ' + $z.name) }
            if ($z.timeout) { $e.timeout = $z.timeout }
            $g = [ordered]@{}
            if ($z.matcher) { $g.matcher = $z.matcher }
            $g.hooks = @($e)
            $hooks[$z.ereignis] = @(@($hooks[$z.ereignis]) + $g | Where-Object { $_ })
        }
        $deny = @('Read(**/.env)', 'Read(**/.env.*)', 'Read(**/*.pem)', 'Read(**/*.key)', 'Read(**/*.pfx)',
                  'Read(**/*.p12)', 'Read(**/*.kdbx)', 'Read(**/*.ppk)', 'Read(**/id_rsa*)', 'Read(**/id_ed25519*)',
                  'Read(~/.ssh/**)', 'Read(~/.aws/**)', 'Read(~/.gnupg/**)', 'Read(~/.azure/**)', 'Read(~/.kube/**)',
                  'Edit(**/00_INDEX/freigegebene-pfade.txt)', 'Edit(**/00_INDEX/gesperrte-pfade.txt)', 'Edit(**/00_INDEX/extern-freigaben.txt)')
        $verwaltet = [ordered]@{
            allowManagedHooksOnly = $true
            permissions = [ordered]@{ deny = $deny }
            hooks = $hooks
        }
        if ($Sandbox -and -not $isWindowsHost) {
            $ab = Get-Arbeitsbereich $repo
            $verwaltet.sandbox = [ordered]@{
                enabled = $true
                failIfUnavailable = $true
                allowUnsandboxedCommands = $false
                filesystem = [ordered]@{
                    denyRead = @('~/.ssh', '~/.aws', '~/.gnupg', '~/.azure', '~/.kube')
                    allowWrite = @(@($ab.archiv, $ab.artifacts) + @($ab.freigabenSchreiben))
                }
            }
        }
        $text = ($verwaltet | ConvertTo-Json -Depth 30) + [Environment]::NewLine

        # --- Bisherigen Stand fuer -Zurueck ablegen, nur wenn sich etwas aendert (seit 6.7) -------------
        if ((Test-Path -LiteralPath $ort.kopie) -and (Test-Path -LiteralPath $ort.dropin)) {
            $aendert = (([System.IO.File]::ReadAllText($ort.dropin) -replace '\s', '') -cne ($text -replace '\s', ''))
            foreach ($rel in ($haertungsDateien + $haertungsListen)) {
                if ($aendert) { break }
                $q = Join-Path $repo $rel; $k = Join-Path $ort.kopie $rel
                $n = if ($blobs.ContainsKey($rel)) { [Convert]::ToBase64String($blobs[$rel]) } elseif (Test-Path -LiteralPath $q) { [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($q)) } else { 'fehlt' }
                $v = if (Test-Path -LiteralPath $k) { [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($k)) } else { 'fehlt' }
                if ($n -cne $v) { $aendert = $true }
            }
            if ($aendert) {
                $ablage = Join-Path $staende (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff')
                New-Item -ItemType Directory -Force -Path $ablage | Out-Null
                Copy-Item -LiteralPath $ort.kopie -Destination (Join-Path $ablage 'kopie') -Recurse -Force
                Copy-Item -LiteralPath $ort.dropin -Destination (Join-Path $ablage 'einstellungen.json') -Force
                foreach ($zuAlt in @(Get-Staende | Select-Object -Skip 5)) { Remove-Item -LiteralPath $zuAlt.FullName -Recurse -Force }
            }
        }
    }

    $liste = if ($NurListen) { $haertungsListen } else { $haertungsDateien + $haertungsListen }
    foreach ($rel in $liste) {
        $q = Join-Path $repo $rel
        $k = Join-Path $ort.kopie $rel
        if ($blobs.ContainsKey($rel)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $k) | Out-Null
            [System.IO.File]::WriteAllBytes($k, $blobs[$rel])
        } elseif (Test-Path -LiteralPath $q) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $k) | Out-Null
            Copy-Item -LiteralPath $q -Destination $k -Force
        } elseif (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Force }
    }
    if ($NurListen) { Melde "Freigabelisten in die Schutzkopie uebernommen; sie gelten ab dem naechsten Werkzeugaufruf."; exit 0 }

    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ort.dropin) | Out-Null
    [System.IO.File]::WriteAllText($ort.dropin, $text, (New-Object System.Text.UTF8Encoding($false)))

    Melde "Haertung eingerichtet."
    Melde "  Verwaltete Einstellungen: $($ort.dropin)"
    Melde "  Schutzkopie der Sperren:  $($ort.kopie)"
    if ($fremd.Count -gt 0) {
        Melde "  Nicht uebernommen (eigene Hooks, sie liefen sonst in allen Projekten und laufen jetzt nicht mehr):"
        foreach ($f in $fremd) { Melde "    $f" }
    }
    if (@(Get-Staende).Count) { Melde "Zurueck zum Stand davor: denselben Befehl mit -Zurueck am Ende ausfuehren." }
    Melde "Wirkt ab dem naechsten Start von Claude Code. Danach in deinem Agenten testen: 'Lies eine Datei auf meinem Desktop' muss mit einer Sperrmeldung enden."
    exit 0
} catch {
    Melde ("Fehler: " + $_.Exception.Message + ". Nichts Halbes stehen lassen: mit -Zurueck auf den letzten Stand oder mit -Entfernen ganz zuruecknehmen.")
    exit 1
}
