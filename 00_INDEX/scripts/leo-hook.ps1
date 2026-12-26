# leo-hook.ps1
# Zweck: Verteiler fuer die Hooks aus den verwalteten Einstellungen (Haertung mit sperre-haerten.ps1,
# seit 5.1) und aus den persoenlichen Einstellungen (~/.claude/settings.json, eingerichtet von
# hooks-einrichten.ps1, seit 6.0). Laeuft aus einer Kopie der Sperren ausserhalb des Repos und startet
# von dort den eigentlichen Hook.
#
# DIE SPERREN GREIFEN IN JEDER SITZUNG DES RECHNERS (seit 6.0): Bis 5.3 liess dieser Verteiler alles
# durch, was nicht im Repo des Leo-Kinds lief; jede Sitzung in einem anderen Ordner lief damit ohne
# Sperre, auch fuer denselben Agenten mit denselben Zugangsdaten. Seither gilt:
#   - Im Repo des Leo-Kinds (und darunter, etwa in Arbeitsbaeumen) laufen alle Kern-Hooks wie bisher.
#   - In jedem anderen Projekt laufen nur die Sperren. Der Projektordner der Sitzung ist dort der
#     erlaubte Arbeitsbereich (samt "<Projekt> Archiv", "<Projekt> Artifacts" und Scratchpad); Zugangsdaten,
#     Mailversand, Fremdsysteme, Connectoren und Pushes bleiben gesperrt wie im Leo-Kind, und die
#     Freigabelisten des Leo-Kinds gelten auch dort. Ein zu weiter Projektordner (Laufwerk,
#     Benutzerordner, Ordner aller Benutzer) gibt keinen Arbeitsbereich her. Eigene Skripte eines fremden
#     Projekts laufen nie.
#
# WOHER DER HOOK KOMMT: Die Sperren (guard-*.ps1) aus der Kopie neben diesem Skript, damit der Agent sie
# nicht veraendern kann. Ihre Testschalter ueber Umgebungsvariablen werden vorher geleert, damit eine
# Einstellung im Repo sie nicht lockern kann. Fehlt eine Sperre in der Kopie, sperrt der Verteiler
# (Exit 2). Die uebrigen Kern-Hooks (eingehaengte-repos-aktuell, pruef-frontmatter, version-check) aus dem
# Repo selbst: Sie schuetzen nichts, und das Update soll sie ohne Adminrechte erneuern koennen.
#
# Eingabe: JSON auf stdin, wird an den Hook durchgereicht (derselbe Prozess liest sie).
# ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7.
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][ValidateSet('guard-read', 'guard-workspace', 'guard-git', 'guard-mail', 'guard-fremdsysteme', 'guard-extern', 'guard-finanzen', 'guard-fremdinhalt', 'guard-pflichtlektuere', 'eingehaengte-repos-aktuell', 'pruef-frontmatter', 'version-check')][string]$Skript,
    [string]$Hook = ''
)

$ErrorActionPreference = 'Stop'

# Fehlalarm eines Virenschutzes (seit 6.3, Meldung eines Nutzers): Manche Virenschutzprogramme halten ein Sperr-Skript
# fuer eine Bedrohung und verschieben es in die Quarantaene. Ein Hook, der ein fehlendes Skript direkt mit -File startet,
# sperrt dann jeden Werkzeugaufruf mit einer Meldung ueber einen fehlenden Parameter, die niemand versteht.
$virenschutz = 'Haeufigste Ursache: Ein Virenschutz hat die Datei als vermeintliche Bedrohung in die Quarantaene verschoben (Fehlalarm). Abhilfe in ANLEITUNG.md, Teil 5, Schritt 7c, Abschnitt "Wenn ein Virenschutz eine Sperre entfernt": im Virenschutz das Repo und den Ordner .leo-sperren im Benutzerprofil als Ausnahme fuer Skripte eintragen, dann die Datei zurueckholen.'

# Lauf aus dem Repo selbst (seit 6.3): Die Hooks in .claude\settings.json starten die Sperren ueber diesen Verteiler,
# damit ein fehlendes Skript eine verstaendliche Meldung bekommt. Dort startet er die Sperre genau wie vorher der
# direkte Aufruf (sie bestimmt das Repo aus ihrem eigenen Ort) und prueft nur, was dieser eine Aufruf braucht; die
# Pruefung der ganzen Kopie unten gilt fuer die Kopien ausserhalb des Repos.
$skriptRepo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$imRepo = $false
try { $imRepo = [System.IO.Path]::GetFullPath($skriptRepo).TrimEnd('\', '/') -ieq [System.IO.Path]::GetFullPath($Repo).TrimEnd('\', '/') } catch { }
if ($imRepo -and $Skript -like 'guard-*') {
    $sep = [string][System.IO.Path]::DirectorySeparatorChar
    $noetig = @('lib\arbeitsbereich.ps1', 'lib\schutzliste.ps1', 'lib\eingehaengt-ausschluss.ps1', ($Skript + '.ps1'))
    $fehltHier = @($noetig | Where-Object { -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot ($_ -replace '\\', $sep))) })
    if ($fehltHier.Count -gt 0) {
        [Console]::Error.WriteLine("Eine Sperre deines Agenten fehlt: " + (($fehltHier | ForEach-Object { '00_INDEX/scripts/' + ($_ -replace '\\', '/') }) -join ', ') + " ist im Repo $skriptRepo nicht mehr da. Bis sie zurueck ist, bleibt jeder Werkzeugaufruf gesperrt, absichtlich. $virenschutz Zurueckholen im eigenen PowerShell-Fenster: git -C `"$skriptRepo`" checkout -- " + (($fehltHier | ForEach-Object { '00_INDEX/scripts/' + ($_ -replace '\\', '/') }) -join ' ') + " . Sag das der Person in zwei Saetzen; du kannst es nicht selbst beheben.")
        exit 2
    }
    & (Join-Path $PSScriptRoot ($Skript + '.ps1'))
    exit $LASTEXITCODE
}

# Unvollstaendige Kopie (seit 6.0, Zweitpruefung): Statt mit einem Ladefehler zu enden, sperrt der Verteiler mit
# einer Meldung, die sagt, wie die Kopie heilt. Exit 2 zeigt Claude Code die Meldung als Sperrgrund an.
# Seit 6.1 gehoert guard-finanzen.ps1 dazu; sicherheitsmail.json nicht: Fehlt sie, blendet die Finanz-Sperre keine
# Mails aus und meldet das im Audit, sperrt aber nichts zu viel. Seit 6.2 ebenso guard-fremdinhalt.ps1; fehlt
# fremdinhalt.json, laesst der Fremd-Modus alles durch und protokolliert den Fehler. Seit 7.0 gehoert
# guard-pflichtlektuere.ps1 dazu; fehlt pflichtlektuere.json, laesst die Pflichtlektuere alles durch und protokolliert es.
$teile = @('lib\arbeitsbereich.ps1', 'lib\schutzliste.ps1', 'lib\eingehaengt-ausschluss.ps1', 'guard-read.ps1', 'guard-workspace.ps1', 'guard-git.ps1', 'guard-mail.ps1', 'guard-fremdsysteme.ps1', 'guard-extern.ps1', 'guard-finanzen.ps1', 'guard-fremdinhalt.ps1', 'guard-pflichtlektuere.ps1')
$fehlt = @($teile | Where-Object { -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot ($_ -replace '\\', [string][System.IO.Path]::DirectorySeparatorChar))) })
if ($fehlt.Count -gt 0) {
    $imSystem = $PSScriptRoot -notmatch '[\\/]\.leo-sperren[\\/]'
    # Seit dem Schlusstest von 6.0: eigene Meldung, wenn das Repo verschoben oder geloescht ist; der Befehl im alten Pfad
    # liefe dort ins Leere.
    $repoDa = Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $Repo '00_INDEX') 'scripts') 'hooks-einrichten.ps1')
    $weg = if ($imSystem) { 'Der Besitzer fuehrt sperre-haerten.ps1 in seinem eigenen Fenster erneut aus (Adminrechte).' }
           elseif (-not $repoDa) { "Das Repo $Repo gibt es dort nicht mehr. Wurde es verschoben oder umbenannt, fuehrt der Besitzer in seinem eigenen Fenster am neuen Ort aus: powershell -NoProfile -ExecutionPolicy Bypass -File `"<neuer Ort>\00_INDEX\scripts\hooks-einrichten.ps1`" -NurProfil (das raeumt die alten Eintraege ab); ein Start von Claude Code im verschobenen Repo erledigt dasselbe mit Netz. Gibt es das Repo nicht mehr, steht der Notausgang in ANLEITUNG.md, Teil 5, Schritt 7c." }
           else { "Claude Code neu starten: Der Sessionstart stellt die Kopie ohne Netz wieder her, auch im Repo des Kinds. Sonst fuehrt der Besitzer in seinem eigenen Fenster aus: powershell -NoProfile -ExecutionPolicy Bypass -File `"$Repo\00_INDEX\scripts\hooks-einrichten.ps1`" -NurProfil -Reparatur" }
    [Console]::Error.WriteLine("Die Kopie der Sperren ist unvollstaendig (" + ($fehlt -join ', ') + " fehlt in $PSScriptRoot). Bis sie repariert ist, bleibt jeder Werkzeugaufruf gesperrt, absichtlich. $weg Fehlt dieselbe Datei nach der Reparatur bald wieder: $virenschutz Sag das der Person in zwei Saetzen; du kannst es nicht selbst beheben.")
    exit 2
}
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')

$kind = (Normalize-AbsolutePath $Repo)
$zone = $kind
$nurSperren = $false
if ($env:CLAUDE_PROJECT_DIR -and -not (Test-PathWithin $env:CLAUDE_PROJECT_DIR $kind)) {
    $nurSperren = $true
    $proj = Normalize-AbsolutePath $env:CLAUDE_PROJECT_DIR
    $zone = if ((-not $proj) -or (Test-ZuWeit $proj)) { Join-Path (Join-Path $tempPath 'claude') 'leo-kein-projekt' } else { $proj }
}

foreach ($v in @('LEO_GUARD_FREIGABE_KONFIG', 'LEO_GUARD_READ_KONFIG', 'LEO_FINANZEN_DIR')) {
    Remove-Item -Path ('Env:' + $v) -ErrorAction SilentlyContinue
}
$env:LEO_KIND_REPO = $kind
# Die Finanz-Sperre (seit 6.1) liest fuer ihren Audit das Repo des Leo-Kinds (Zugaenge.md, gesperrte Pfade); aus der
# Kopie heraus kennt sie es nur ueber diese Variable.
$env:LEO_REPO_PFAD = $kind

if ($Skript -like 'guard-*') {
    # Die Pflichtlektuere (seit 7.0) gilt den Regeln dieses Repos; in einem anderen Projekt gibt es sie nicht.
    if ($nurSperren -and $Skript -eq 'guard-pflichtlektuere') { exit 0 }
    $ziel = Join-Path $PSScriptRoot ($Skript + '.ps1')
    if (-not (Test-Path -LiteralPath $ziel)) {
        [Console]::Error.WriteLine("Sperre $Skript fehlt in der Kopie ($PSScriptRoot). Der Besitzer fuehrt sperre-haerten.ps1 oder hooks-einrichten.ps1 erneut aus. $virenschutz")
        exit 2
    }
    if ($Skript -in @('guard-read', 'guard-workspace')) { & $ziel -Repo $zone }
    # Der Fremd-Modus (seit 6.2) misst eigene Orte und steuernde Dateien am Repo des Kinds, auch in fremden Projekten.
    elseif ($Skript -in @('guard-git', 'guard-fremdsysteme', 'guard-fremdinhalt', 'guard-pflichtlektuere')) { & $ziel -Repo $kind }
    else { & $ziel }
    exit $LASTEXITCODE
}

if ($nurSperren) { exit 0 }
$ziel = Join-Path (Join-Path (Join-Path $kind '00_INDEX') 'scripts') ($Skript + '.ps1')
if (-not (Test-Path -LiteralPath $ziel)) { exit 0 }
if ($Hook) { & $ziel -Hook $Hook } else { & $ziel }
exit $LASTEXITCODE
