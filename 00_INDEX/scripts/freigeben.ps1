# freigeben.ps1
# Zweck: Der Befehl, mit dem [NAME] selbst festlegt, was sein Agent ausserhalb des eigenen
# Arbeitsbereichs lesen oder schreiben darf (Standardsperre, AGENTS.md Abschnitt 18, seit 5.0).
#
# NUR DER BESITZER FUEHRT IHN AUS, in seinem eigenen PowerShell-Fenster. Der Agent kann es nicht:
# guard-workspace.ps1 blockiert jeden Aufruf aus einer Session, und dieses Skript verlangt eine
# Antwort an der Tastatur und bricht ab, wenn seine Eingabe umgeleitet ist (so laufen die
# Shell-Werkzeuge eines Agenten). Gibt dein Agent dir diesen Befehl, liest du ihn, entscheidest
# und fuehrst ihn selbst aus.
#
# BEI JEDER FREIGABE WAEHLST DU DIE STUFE SELBST: nur Lesen, oder Lesen und Schreiben. Es gibt
# dafuer bewusst keinen Schalter, damit die Entscheidung nie in einem vorgefertigten Befehl steckt.
#
# AUFRUF (Pfade mit Leerzeichen in Anfuehrungszeichen):
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\freigeben.ps1"
#       zeigt, was gerade frei und gesperrt ist
#   ... freigeben.ps1 "C:\Pfad\zum\Ordner"                   Ordner freigeben, fragt nach der Stufe
#   ... freigeben.ps1 "C:\Pfad\zum\Ordner" -Entziehen        Freigabe zuruecknehmen
#   ... freigeben.ps1 "C:\Pfad\in\der\Freigabe" -Sperren     Unterordner wieder sperren
#   ... freigeben.ps1 "C:\Pfad\in\der\Freigabe" -Entsperren  diese Sperre aufheben
#
# Was es tut: eine Zeile in 00_INDEX\freigegebene-pfade.txt (oder gesperrte-pfade.txt) eintragen,
# aendern oder entfernen und die Aenderung mit Git committen, damit jede Freigabe im Verlauf
# steht. Es wirkt ab dem naechsten Werkzeugaufruf des Agenten, ohne Neustart. Zugangsdaten (.env,
# Schluessel, .ssh, .aws, Token-Dateien) bleiben immer gesperrt; dafuer gibt es keinen Befehl.
# ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7.
param(
    [Parameter(Position = 0)][string]$Pfad,
    [switch]$Entziehen,
    [switch]$Sperren,
    [switch]$Entsperren,
    [string]$Werkzeug = '',
    [string]$GitHubKonto = ''
)
# Seit 6.0 dazu:
#   ... freigeben.ps1 -Werkzeug <name>              ein Connector-Werkzeug erlauben, das guard-extern.ps1 sperrt
#   ... freigeben.ps1 -Werkzeug <name> -Entziehen   diese Erlaubnis zuruecknehmen
# Eingetragen wird in 00_INDEX\extern-freigaben.txt; das Werkzeug laeuft danach wieder ueber die normale
# Berechtigungsabfrage des Werkzeugs.
# Seit 6.7:
#   ... freigeben.ps1 -GitHubKonto <login>              dein GitHub-Konto eintragen: Schreibst du dort "@<Name deines
#                                                       Agenten> ...", meldet der Fremd-Modus das nicht mehr als fremd
#   ... freigeben.ps1 -GitHubKonto <login> -Entziehen   wieder austragen
# Eingetragen wird die Zeile "github-konto: <login>" in derselben Liste.
# Seit 6.4: Eintraege eines Rechners mit anderem Betriebssystem (C:\Ordner auf dem Mac, /Users/... unter Windows)
# zeigt der Aufruf ohne Pfad gesondert an; -Entziehen bzw. -Entsperren nimmt sie woertlich zurueck.

$ErrorActionPreference = 'Stop'
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')
$repoRoh = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$ab = Get-Arbeitsbereich $repoRoh

# Die Listen gelten erst, wenn sie in der Kopie der Sperren stehen: in der Schutzkopie im Systemordner
# (Haertung, braucht Adminrechte) oder in der Kopie im Benutzerprofil (ohne Adminrechte, seit 6.0).
function Uebernimm-Listen {
    if ($env:LEO_GUARD_FREIGABE_KONFIG) { return }
    $ort = Get-HaertungsOrt $ab.repo
    if (Test-Path -LiteralPath $ort.dropin) {
        ""
        "Die Haertung ist eingerichtet: Die Aenderung gilt erst, wenn sie in der Schutzkopie steht."
        "Dein System fragt dafuer gleich nach Administratorrechten."
        & (Join-Path $PSScriptRoot 'sperre-haerten.ps1') -NurListen
    }
    $prof = Get-ProfilOrt $ab.repo
    if (Test-Path -LiteralPath $prof.kopie) {
        foreach ($rel in $haertungsListen) {
            $q = Join-Path $ab.repo $rel
            $k = Join-Path $prof.kopie $rel
            if (Test-Path -LiteralPath $q) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $k) | Out-Null
                Copy-Item -LiteralPath $q -Destination $k -Force
            } elseif (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Force }
        }
        "In die Kopie der Sperren im Benutzerprofil uebernommen ($($prof.kopie))."
    }
}

function Commit-Liste([string]$datei) {
    if (-not (Test-PathWithin $datei $ab.repo) -or -not (Test-Path -LiteralPath (Join-Path $ab.repo '.git'))) { return }
    $rel = (Normalize-AbsolutePath $datei).Substring($ab.repo.Length).TrimStart($pathSeparators) -replace '\\', '/'
    switch (Invoke-ListenCommit $ab.repo $rel) {
        'committet'    { "Mit Git committet." }
        'unveraendert' { "Nichts zu committen: Die Liste steht wieder wie im letzten Commit." }
        default        { "Nicht committet (Git meldet einen Fehler); die Aenderung wirkt trotzdem. Dein Agent nimmt sie beim naechsten Commit mit." }
    }
}

if ($Werkzeug -or $GitHubKonto) {
    if ([Console]::IsInputRedirected) {
        "freigeben.ps1 laeuft nur in deinem eigenen PowerShell-Fenster, weil es eine Antwort an der Tastatur verlangt. Aus einer Agenten-Session heraus ist es gesperrt (AGENTS.md Abschnitt 18). Nichts geaendert."
        exit 2
    }
    if ($Werkzeug -and $GitHubKonto) { "Bitte nur einen der Schalter -Werkzeug oder -GitHubKonto angeben."; exit 1 }
    $w = $Werkzeug.Trim()
    if ($GitHubKonto) {
        $login = $GitHubKonto.Trim().TrimStart('@')
        if ($login -notmatch '^(?i)[a-z0-9][a-z0-9-]{0,38}$') { "Ungueltiges GitHub-Konto: $GitHubKonto (erwartet deinen Anmeldenamen bei GitHub, nicht die Mailadresse)."; exit 1 }
        $w = 'github-konto: ' + $login
    }
    elseif ($w -notmatch '^[A-Za-z0-9_\-]+$') { "Ungueltiger Werkzeugname: $Werkzeug (erwartet etwa create_event oder den vollen Namen mcp__<server>__<werkzeug>)."; exit 1 }
    $datei = if ($env:LEO_GUARD_EXTERN_KONFIG) { $env:LEO_GUARD_EXTERN_KONFIG } else { Join-Path (Join-Path $ab.repo '00_INDEX') 'extern-freigaben.txt' }
    $zeilen = @()
    if (Test-Path -LiteralPath $datei) { $zeilen = @(Get-Content -LiteralPath $datei -Encoding UTF8) }
    else { $zeilen = @('# extern-freigaben.txt', '# Connector-Werkzeuge, die du deinem Agenten erlaubt hast (AGENTS.md Abschnitt 16). Pflege nur mit', '# freigeben.ps1 -Werkzeug <name> in deinem eigenen Fenster; dein Agent schreibt diese Datei nie.') }
    $da = @($zeilen | Where-Object { (($_ -split '#')[0].Trim()) -eq $w }).Count -gt 0
    ""
    if ($Entziehen) {
        if (-not $da) { "'$w' ist nicht freigegeben. Nichts geaendert."; exit 0 }
        if ($GitHubKonto) { "Austragen: '$w'. Danach meldet dein Agent auch deine eigenen Beitraege mit seinem Namen wieder als fremd." }
        else { "Erlaubnis zuruecknehmen: '$w' ist danach wieder gesperrt." }
    } elseif ($GitHubKonto) {
        if ($da) { "'$w' ist schon eingetragen. Nichts geaendert."; exit 0 }
        "Dein GitHub-Konto eintragen: '$login'"
        "Folge: Was dieses Konto auf GitHub schreibt und mit @ an deinen Agenten richtet, gilt als von dir."
        "Risiko: Trag nur ein Konto ein, in das sich niemand ausser dir anmeldet."
    } else {
        if ($da) { "'$w' ist schon freigegeben. Nichts geaendert."; exit 0 }
        "Connector-Werkzeug erlauben: '$w'"
        "Risiko: Dein Agent kann damit nach aussen wirken (versenden, loeschen, teilen oder in einen Dienst"
        "schreiben), und das laesst sich meist nicht zurueckholen. Er fragt dich danach vor jedem Aufruf ueber"
        "die normale Abfrage des Werkzeugs."
    }
    ""
    $antwort = Read-Host "Fortfahren? (j/n)"
    if ($antwort -notmatch '^\s*(j|ja|y|yes)\s*$') { "Abgebrochen, nichts geaendert."; exit 1 }
    if ($Entziehen) { $zeilen = @($zeilen | Where-Object { (($_ -split '#')[0].Trim()) -ne $w }) }
    else { $zeilen += $w }
    [System.IO.File]::WriteAllLines($datei, [string[]]$zeilen, (New-Object System.Text.UTF8Encoding($false)))
    "Eingetragen in $datei."
    Commit-Liste $datei
    Uebernimm-Listen
    "Wirkt ab dem naechsten Werkzeugaufruf deines Agenten, ohne Neustart."
    exit 0
}

$kopfFreigabe = @(
    '# freigegebene-pfade.txt'
    '# Ordner ausserhalb des Repos, die du deinem Agenten geoeffnet hast. Ab Werk steht hier'
    '# nichts: Dein Agent arbeitet nur im eigenen Repo, in "<Repo> Archiv", "<Repo> Artifacts"'
    '# und im Scratchpad (AGENTS.md, Abschnitt 18).'
    '#'
    '# Jede Zeile traegt vorn die Stufe, die du gewaehlt hast:'
    '#   lesen: <Pfad>                 dein Agent darf dort nur lesen'
    '#   lesen-und-schreiben: <Pfad>   dein Agent darf dort auch aendern, anlegen und loeschen'
    '# Ein Eintrag gilt fuer den Pfad und alles darunter.'
    '#'
    '# Diese Datei pflegst nur du, mit 00_INDEX\scripts\freigeben.ps1 in deinem eigenen'
    '# PowerShell-Fenster (Aufruf ohne Pfad zeigt den Stand und die Befehle). Dein Agent kann sie'
    '# lesen, aber weder schreiben noch den Befehl ausfuehren; beides blockieren die Hooks.'
    '# Einen Unterordner sperrst du mit freigeben.ps1 "<Pfad>" -Sperren wieder.'
    '# Zugangsdaten (.env, Schluessel, .ssh, .aws, Token-Dateien) bleiben immer gesperrt.'
    '#'
    '# Diese Datei gehoert dir (Kern-Dateien.md, Kategorie B): Ein Update ersetzt sie nie.'
)
$kopfSperre = @(
    '# gesperrte-pfade.txt'
    '# Ordner, die dein Agent nie lesen oder schreiben darf, auch wenn ein Ordner darueber in'
    '# freigegebene-pfade.txt freigegeben ist. Pflege nur mit freigeben.ps1 "<Pfad>" -Sperren.'
)

function Zeige-Stand {
    ""
    "Standardsperre von '" + $ab.name + "' (AGENTS.md Abschnitt 18)"
    ""
    "Immer frei (Lesen und Schreiben):"
    "  " + $ab.repo
    "  " + $ab.archiv
    "  " + $ab.artifacts
    foreach ($s in @($ab.scratch | Select-Object -Unique)) { "  " + $s + "   (Scratchpad)" }
    ""
    "Von dir freigegeben (" + $ab.freigabeDatei + "):"
    $zeilen = @()
    if (Test-Path -LiteralPath $ab.freigabeDatei) {
        foreach ($l in Get-Content -LiteralPath $ab.freigabeDatei -Encoding UTF8) {
            $z = Split-ListenZeile $l
            if ($z) { $zeilen += ("  " + $z.pfad + "   (" + $(if ($z.stufe -eq 'lesen') { 'nur lesen' } else { 'lesen und schreiben' }) + ")") }
        }
    }
    if ($zeilen.Count -eq 0) { "  (nichts)" } else { $zeilen }
    ""
    "Darin wieder gesperrt (" + $ab.sperrDatei + "):"
    if ($ab.sperren.Count -eq 0) { "  (nichts)" } else { foreach ($s in $ab.sperren) { "  " + $s } }
    $fremd = @(Get-FremdeEintraege $ab.freigabeDatei) + @(Get-FremdeEintraege $ab.sperrDatei)
    if ($fremd.Count -gt 0) {
        ""
        "Eintraege eines Rechners mit anderem Betriebssystem (wirken hier nicht; zuruecknehmen mit -Entziehen,"
        "eine Sperre mit -Entsperren, den Pfad so angeben, wie er hier steht):"
        foreach ($f in $fremd) { "  " + $f }
    }
    ""
    "Alles andere auf diesem Rechner ist fuer den Agenten zu. Zugangsdaten bleiben immer zu."
    ""
    "Befehle (in deinem eigenen PowerShell-Fenster):"
    "  Freigeben:            " + (Get-FreigabeBefehl (Get-BeispielPfad) $ab) + "   (fragt nach der Stufe)"
    "  Zuruecknehmen:        dasselbe mit -Entziehen"
    "  Unterordner sperren:  dasselbe mit -Sperren, aufheben mit -Entsperren"
    ""
}

if (-not $Pfad) { Zeige-Stand; exit 0 }

if (([int]$Entziehen.IsPresent + [int]$Sperren.IsPresent + [int]$Entsperren.IsPresent) -gt 1) {
    "Bitte nur einen der Schalter -Entziehen, -Sperren oder -Entsperren angeben."
    exit 1
}

# Nur im eigenen Terminal: Die Shell-Werkzeuge eines Agenten leiten die Eingabe um.
if ([Console]::IsInputRedirected) {
    "freigeben.ps1 laeuft nur in deinem eigenen PowerShell-Fenster, weil es eine Antwort an der Tastatur verlangt. Aus einer Agenten-Session heraus ist es gesperrt (AGENTS.md Abschnitt 18). Nichts geaendert."
    exit 2
}

# Pfad bestimmen: ~ und Variablen aufloesen, relative Angaben gegen das aktuelle Verzeichnis.
$roh = $Pfad.Trim().Trim('"').Trim("'")
$roh = Expand-BekannteVariablen $roh

# Ein Pfad der anderen Plattform (seit 6.4, Issue #16), etwa C:\Ordner auf dem Mac: Er wirkt auf diesem Rechner nicht.
# Zuruecknehmen geht woertlich, so wie er in der Liste steht; eintragen geht nie.
if (Test-FremdePlattform $roh) {
    if (-not ($Entziehen.IsPresent -or $Entsperren.IsPresent)) {
        "$roh ist ein Pfad fuer ein anderes Betriebssystem und wirkt auf diesem Rechner nicht. Nichts geaendert."
        exit 1
    }
    $dateiF = if ($Entsperren.IsPresent) { $ab.sperrDatei } else { $ab.freigabeDatei }
    $soll = Get-FremdSchluessel $roh
    if (@(Get-FremdeEintraege $dateiF | Where-Object { (Get-FremdSchluessel $_) -ceq $soll }).Count -eq 0) { "Stand nicht in $dateiF. Nichts geaendert."; exit 0 }
    ""
    "Eintrag eines Rechners mit anderem Betriebssystem entfernen: $roh"
    "Er wirkt auf diesem Rechner nicht; nach dem Entfernen fehlt er auch auf dem anderen Rechner, sobald dieser das Repo holt."
    ""
    $antwort = Read-Host "Fortfahren? (j/n)"
    if ($antwort -notmatch '^\s*(j|ja|y|yes)\s*$') { "Abgebrochen, nichts geaendert."; exit 1 }
    [void](Remove-FremderEintrag $dateiF $roh)
    "Entfernt aus $dateiF."
    Commit-Liste $dateiF
    Uebernimm-Listen
    "Wirkt ab dem naechsten Werkzeugaufruf deines Agenten, ohne Neustart."
    $ab = Get-Arbeitsbereich $repoRoh
    Zeige-Stand
    exit 0
}

$ziel = Normalize-AbsolutePath $roh
if (-not $ziel) { $ziel = Normalize-AbsolutePath (Join-Path (Get-Location).Path $roh) }
if (-not $ziel) { "Kein gueltiger Pfad: $Pfad"; exit 1 }

$istSperre = $Sperren.IsPresent -or $Entsperren.IsPresent
$entfernen = $Entziehen.IsPresent -or $Entsperren.IsPresent
$datei = if ($istSperre) { $ab.sperrDatei } else { $ab.freigabeDatei }
$kopf = if ($istSperre) { $kopfSperre } else { $kopfFreigabe }
$stufe = ''

if (-not $istSperre -and -not $entfernen -and (Test-UnterWurzel $ziel (Get-EingebauteZonen $ab))) {
    "$ziel liegt schon im Arbeitsbereich und ist ohne Freigabe frei. Nichts geaendert."
    exit 0
}

""
if ($entfernen -or $istSperre) {
    if ($entfernen -and $istSperre) { "Sperre aufheben: $ziel"; "Danach gilt dort wieder, was die Freigabe darueber erlaubt." }
    elseif ($entfernen)             { "Freigabe zuruecknehmen: $ziel"; "Dein Agent kann dort danach weder lesen noch schreiben." }
    else                            { "Sperren: $ziel"; "Dein Agent kann dort danach weder lesen noch schreiben, auch wenn ein Ordner darueber freigegeben ist." }
    ""
    $antwort = Read-Host "Fortfahren? (j/n)"
    if ($antwort -notmatch '^\s*(j|ja|y|yes)\s*$') { "Abgebrochen, nichts geaendert."; exit 1 }
} else {
    "Freigeben: $ziel  (samt allen Unterordnern)"
    if (Test-ZuWeit $ziel) {
        ""
        "ACHTUNG: Das ist sehr weit. Eine Laufwerkswurzel oder dein ganzer Benutzerordner hebt die"
        "Standardsperre praktisch auf. Gib besser nur den Ordner frei, den du wirklich brauchst."
    }
    if (-not (Test-Path -LiteralPath $ziel)) { ""; "Hinweis: Diesen Pfad gibt es (noch) nicht." }
    ""
    "Was soll dein Agent dort duerfen?"
    "  l = nur lesen. Risiko: Was er liest, geht an den Anbieter des Sprachmodells."
    "  s = lesen und schreiben. Risiko dazu: Er kann dort Dateien aendern, anlegen und loeschen,"
    "      und ausserhalb des Repos holt Git nichts davon zurueck."
    "  n = abbrechen"
    ""
    $antwort = Read-Host "Deine Wahl (l/s/n)"
    if ($antwort -match '^\s*l\s*$') { $stufe = 'lesen' }
    elseif ($antwort -match '^\s*s\s*$') { $stufe = 'lesen-und-schreiben' }
    else { "Abgebrochen, nichts geaendert."; exit 1 }
}

$ergebnis = Set-PfadInListe $datei $ziel -Entfernen:$entfernen -kopf $kopf -stufe $stufe
switch ($ergebnis) {
    'hinzugefuegt'   { "Eingetragen in $datei." }
    'geaendert'      { "Stufe geaendert in $datei." }
    'schon-da'       { "Stand schon so in $datei. Nichts geaendert."; exit 0 }
    'entfernt'       { "Entfernt aus $datei." }
    'nicht-gefunden' { "Stand nicht in $datei. Nichts geaendert."; exit 0 }
}

# Committen, damit jede Freigabe im Verlauf steht. Nur fuer die echten Listen im Repo.
Commit-Liste $datei
# Lesen die Sperren ihre Listen aus einer Kopie (Haertung seit 5.1, Kopie im Benutzerprofil seit 6.0),
# muss die Aenderung dorthin.
Uebernimm-Listen
"Wirkt ab dem naechsten Werkzeugaufruf deines Agenten, ohne Neustart."
$ab = Get-Arbeitsbereich $repoRoh
Zeige-Stand
exit 0
