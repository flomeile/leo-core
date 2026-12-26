# arbeitsbereich.ps1
# Zweck: Gemeinsame Pfadlogik der Standardsperre (seit 5.0). Wird per Dot-Sourcing geladen von
# guard-read.ps1 (Lesen), guard-workspace.ps1 (Schreiben), freigeben.ps1 (der Befehl des
# Besitzers) und health-check.ps1. Eine Regel, ein Ort: Lese- und Schreibsperre urteilen ueber
# dieselben Zonen, dieselbe Freigabeliste und dieselbe Pfaderkennung, sonst laufen sie auseinander.
#
# DIE STANDARDSPERRE (AGENTS.md Abschnitt 18): Ab Werk liest und schreibt der Agent nur in
#   - dem eigenen Repo,
#   - den Geschwisterordnern "<Repo> Archiv" und "<Repo> Artifacts",
#   - dem Scratchpad des Werkzeugs (<Temp>\claude, auf macOS und Linux auch /tmp/claude-<uid>, Get-ScratchRoh).
# Dazu kommt, nur zum Lesen, die Werkzeug-Infrastruktur, ohne die der Agent nicht arbeitet: der
# eigene Projektordner des Werkzeugs (~/.claude/projects/<Repo-Name>, dort legt Claude Code grosse
# Werkzeugausgaben und das Memory ab) und die Skill- und Plugin-Ordner des Werkzeugs
# (~/.claude/skills, ~/.claude/plugins) sowie die Programmordner des Rechners. Alles andere ist zu,
# bis der Besitzer es mit
# 00_INDEX\scripts\freigeben.ps1 in 00_INDEX\freigegebene-pfade.txt eintraegt. Innerhalb einer
# Freigabe sperrt 00_INDEX\gesperrte-pfade.txt einzelne Unterordner wieder.
#
# Bewusst ASCII-only: laeuft unter Windows PowerShell 5.1 genauso wie unter PowerShell 7.
# Die Testlisten der Regressionsreihen kommen ueber LEO_GUARD_FREIGABE_KONFIG und
# LEO_GUARD_READ_KONFIG; im Betrieb sind beide Variablen nicht gesetzt.

$isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$pathComparison = if ($isWindowsHost) {
    [System.StringComparison]::OrdinalIgnoreCase
} else {
    [System.StringComparison]::Ordinal
}
$pathSeparators = [char[]]@('\', '/')
$homePath = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }
# Ohne Trenner am Ende: GetTempPath liefert ihn mit, und ein Ersatz von $env:TEMP in
# einem Kommandotext ergibt sonst "...\Temp\\claude\...", was die UNC-Suche als
# Netzwerkpfad \\claude\... liest (Regression, gefunden 13.09.2026).
$tempPath = [System.IO.Path]::GetTempPath().TrimEnd($pathSeparators)
$quotedPattern = '"([^"\r\n]+)"|''([^''\r\n]+)'''
$parentPattern = if ($isWindowsHost) { '(?:^|[\\/])\.\.(?:[\\/]|$)' } else { '(?:^|/)\.\.(?:/|$)' }

# 8.3-Kurznamen (seit der vierten Pruefung von 6.0): C:\Users\ANNA~1\.claude\SETTIN~1.JSO ist dieselbe Datei wie
# ...\settings.json, sah fuer die Pruefung aber anders aus. Jeder Teil mit ~Ziffer wird ueber das Dateisystem in den
# langen Namen aufgeloest, soweit er existiert (FindFirstFile unter Windows PowerShell 5.1 vergleicht auch die
# Kurzform). Kostet nur etwas, wenn ein Pfad eine Tilde mit Ziffer traegt.
function Expand-Kurznamen([string]$p) {
    if (-not $isWindowsHost -or $p -notmatch '~\d' -or $p -notmatch '^[a-zA-Z]:\\') { return $p }
    try {
        $teile = $p.TrimEnd('\').Split('\')
        $akt = $teile[0]
        for ($i = 1; $i -lt $teile.Count; $i++) {
            $t = $teile[$i]
            if ($t -match '~\d' -and [System.IO.Directory]::Exists($akt + '\')) {
                $treffer = @([System.IO.Directory]::GetFileSystemEntries($akt + '\', $t))
                if ($treffer.Count -eq 1) { $t = [System.IO.Path]::GetFileName($treffer[0]) }
            }
            $akt = $akt + '\' + $t
        }
        if ($akt -match '^[a-zA-Z]:$') { $akt += '\' }
        return $akt
    } catch { return $p }
}

function Normalize-AbsolutePath([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return $null }
    $p = $path.Trim().Trim('"').Trim("'")

    if ($homePath) {
        if ($p -eq '~') { $p = $homePath }
        elseif ($p -match '^~[\\/]') { $p = Join-Path $homePath $p.Substring(2) }
    }

    # Git-Bash kennt /tmp als den Temp-Ordner des Benutzers (seit 5.0). Ohne diese Umformung
    # galt "/tmp/x" unter Windows als relativer Pfad und wurde gar nicht geprueft.
    if ($isWindowsHost -and $p -match '^/tmp(?:/(.*))?$') {
        $p = $tempPath + '\' + ($matches[1] -replace '/', '\')
    }
    # Git-Bash-Schreibweise /c/Repo/... nur unter Windows umformen. Auf POSIX ist
    # derselbe Text bereits ein regulaerer absoluter Pfad.
    if ($isWindowsHost -and $p -match '^/([a-zA-Z])/(.*)$') {
        $p = $matches[1].ToUpper() + ":\" + ($matches[2] -replace '/', '\')
    }
    if ($isWindowsHost) { $p = $p -replace '/', '\' }

    # Absolut heisst hier: unter Windows ein Laufwerk oder ein UNC-Pfad, auf POSIX ein
    # fuehrender Schraegstrich. IsPathRooted allein reicht nicht: Unter Windows gilt
    # ihm auch "\n" oder "\dev\null" als verwurzelt (aktuelles Laufwerk), und damit
    # wurde jeder Kommandotext mit einer Escape-Sequenz in Anfuehrungszeichen
    # blockiert (printf "\n" >> x.md). Gefunden 13.09.2026, gemessen in der Reihe.
    if ($isWindowsHost) {
        if ($p -notmatch '^[a-zA-Z]:\\' -and $p -notmatch '^\\\\') { return $null }
    } elseif ($p -notmatch '^/') { return $null }
    if (-not [System.IO.Path]::IsPathRooted($p)) { return $null }
    # Datenstroeme (seit der vierten Pruefung von 6.0): "datei::$DATA" oder "datei:strom" ist dieselbe Datei.
    # Windows PowerShell 5.1 wirft bei GetFullPath darauf einen Fehler, der Pfad galt dann als relativ und
    # wurde gar nicht geprueft (Write auf ~/.claude/settings.json::$DATA ging durch). Geprueft wird die Datei.
    if ($isWindowsHost -and $p.Length -gt 2) {
        $i = $p.IndexOf(':', 2)
        if ($i -ge 0) { $p = $p.Substring(0, $i) }
    }
    try { $p = [System.IO.Path]::GetFullPath($p) } catch { return $null }
    $p = Expand-Kurznamen $p
    # Eine Laufwerkswurzel behaelt ihren Trenner: "C:" ohne Trenner heisst unter Windows
    # "aktuelles Verzeichnis auf C:", nicht die Wurzel.
    if ($isWindowsHost -and $p -match '^[a-zA-Z]:\\$') { return $p }
    if (-not $isWindowsHost -and $p -eq '/') { return $p }
    return $p.TrimEnd($pathSeparators)
}

function Test-PathWithin([string]$path, [string]$root) {
    $p = Normalize-AbsolutePath $path
    $r = Normalize-AbsolutePath $root
    if (-not $p -or -not $r) { return $false }
    if ($p.Equals($r, $pathComparison)) { return $true }
    $rt = $r.TrimEnd($pathSeparators)
    return $p.StartsWith($rt + [System.IO.Path]::DirectorySeparatorChar, $pathComparison)
}

# Relative Werkzeugziele gegen das gemeldete Arbeitsverzeichnis aufloesen.
# Ein erlaubtes cwd allein erlaubt noch keinen Ausbruch ueber "../".
function Resolve-TargetPath([string]$path, [string]$cwd) {
    $absolute = Normalize-AbsolutePath $path
    if ($absolute -or [string]::IsNullOrWhiteSpace($path)) { return $absolute }
    $base = Normalize-AbsolutePath $cwd
    if (-not $base) { return $null }
    $relative = $path.Trim().Trim('"').Trim("'")
    return Normalize-AbsolutePath ([System.IO.Path]::Combine($base, $relative))
}

# Liegt $p in einer der Wurzeln? Dazu der Abschneidefall aus einem Kommandotext: Die
# Pfadsuche endet bei unquotierten Pfaden am Leerzeichen. Liegt eine Wurzel selbst in einem
# Pfad MIT Leerzeichen ("C:\Users\Anna Muster\Mein Leo"), findet sie nur den Anfang; erlaubt
# wird dieser Fund nur, wenn er Anfang der Wurzel ist UND dort genau ein Leerzeichen folgt.
function Test-UnterWurzel([string]$p, $wurzeln) {
    $n = Normalize-AbsolutePath $p
    if (-not $n) { return $false }
    foreach ($w in @($wurzeln)) {
        if (-not $w) { continue }
        if (Test-PathWithin $n $w) { return $true }
        $klar = ([string]$w).TrimEnd($pathSeparators)
        if ($klar.Length -gt $n.Length -and $klar.StartsWith($n, $pathComparison) -and $klar[$n.Length] -eq ' ') { return $true }
    }
    return $false
}

# Bekannte Variablen in einem Kommandotext durch ihren echten Wert ersetzen (seit 3.2).
# Die Pfadsuche liest Pfade als TEXT; ein Kommando, das sein Ziel erst beim Ausfuehren
# berechnet ($env:USERPROFILE, $HOME, die Tilde, [Environment]::GetFolderPath('Desktop')),
# enthaelt sonst gar keinen Pfad und ging durch. Ersetzt wird ueber eine Lambda und nicht ueber
# einen Ersatzstring: Dort ist "$" ein Sonderzeichen, und ein Pfad mit "$" wuerde verstuemmelt.
# GRENZE: Wer sein Ziel aus Teilstuecken zusammensetzt, kommt weiter durch. Die Sperre ist
# gegen das Versehen gebaut, nicht gegen die Absicht (AGENTS.md Abschnitt 18).
# BEKANNTES FALSCH-POSITIV, bewusst behalten: Ein Kommandotext, der eine solche Variable nur
# ERWAEHNT (etwa in einer Commit-Nachricht), wird ebenfalls aufgeloest und kann blockiert
# werden. Abhilfe ist Umformulieren; eine Blockade zu viel kostet einen Satz, eine Luecke eine Datei.
function Expand-BekannteVariablen([string]$cmd) {
    $cmdN = $cmd
    $ersatz = [ordered]@{
        '\$\{?env:USERPROFILE\}?'      = $homePath
        # Wortgrenze hinter HOME: sonst frisst das Muster den Anfang von $env:HOMEDRIVE
        # und $HOMEPATH (Bypass, gefunden 13.09.2026).
        '\$\{?env:HOME\}?(?![A-Za-z0-9_])' = $homePath
        '\$\{?env:LOCALAPPDATA\}?'     = $env:LOCALAPPDATA
        '\$\{?env:APPDATA\}?'          = $env:APPDATA
        '\$\{?env:PUBLIC\}?'           = $env:PUBLIC
        '\$\{?env:ONEDRIVE\}?'         = $env:OneDrive
        '\$\{?env:PROGRAMDATA\}?'      = $env:ProgramData
        '\$\{?env:SYSTEMROOT\}?'       = $env:SystemRoot
        '\$\{?env:WINDIR\}?'           = $env:windir
        # Genau den Variablennamen treffen: TMP darf nicht TMPDIR zerlegen.
        '\$\{?env:TEMP(?![A-Za-z0-9_])\}?'   = $tempPath
        '\$\{?env:TMP(?![A-Za-z0-9_])\}?'    = $tempPath
        '\$\{?env:TMPDIR(?![A-Za-z0-9_])\}?' = $tempPath
        '\$\{?env:HOMEDRIVE\}?\$\{?env:HOMEPATH\}?' = $homePath
        '%USERPROFILE%'                  = $homePath
        '\$\{?HOME\}?(?![A-Za-z0-9_])'   = $homePath
        '\$\{?TMPDIR\}?(?![A-Za-z0-9_])' = $tempPath
    }
    foreach ($k in $ersatz.Keys) {
        $wert = $ersatz[$k]
        if ($wert) { $cmdN = [regex]::Replace($cmdN, $k, { param($m) $wert }.GetNewClosure(), 'IgnoreCase') }
    }
    # [Environment]::GetFolderPath('Desktop') und Verwandte, ueber die .NET-Aufzaehlung selbst
    # aufgeloest, damit auch umgeleitete Ordner (Desktop in einem Cloud-Speicher) stimmen.
    $cmdN = [regex]::Replace($cmdN, '\[(?:System\.)?Environment\]::GetFolderPath\(\s*[''"]?(?:System\.Environment\+SpecialFolder\.|SpecialFolder\.)?([A-Za-z]+)[''"]?\s*\)', {
        param($m)
        try {
            $wert = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::($m.Groups[1].Value))
            if ($wert) { return $wert }
        } catch { }
        return $m.Value
    }, 'IgnoreCase')
    # Tilde am Anfang eines Pfades, mit Trenner dahinter oder allein ("ls ~").
    $up = $homePath
    $cmdN = [regex]::Replace($cmdN, '(?<![\w.~-])~(?=[\\/]|$|[\s"'';|&)])', { param($m) $up }.GetNewClosure())
    return $cmdN
}

# Absolute Pfade aus einem (bereits aufgeloesten) Kommandotext einsammeln, dazu relative mit
# Elternsegmenten (..), aufgeloest gegen das Arbeitsverzeichnis.
function Get-AbsolutePfade([string]$cmdN, [string]$cwd) {
    $found = @()
    $ganzZitiert = @()   # Bereiche (Anfang, Ende) der zitierten Pfade, die als Ganzes geprueft sind (seit 6.5)
    # Erster Durchgang: Pfade in Anfuehrungszeichen, als GANZES geprueft, sonst zerfaellt ein
    # Pfad mit Leerzeichen am ersten Leerzeichen.
    foreach ($m in [regex]::Matches($cmdN, $quotedPattern)) {
        $inhalt = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        if (Normalize-AbsolutePath $inhalt) { $found += $inhalt; $ganzZitiert += , @($m.Index, ($m.Index + $m.Length)) }
        elseif ($inhalt -match $parentPattern -and $inhalt -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://') {
            $aufgeloest = Resolve-TargetPath $inhalt $cwd
            if ($aufgeloest) { $found += $aufgeloest }
        }
    }
    # Zweiter Durchgang: unquotierte Pfade. Endet am Leerzeichen; den Abschneidefall faengt
    # Test-UnterWurzel ab. Der linke Anker vor dem Laufwerksmuster verhindert Funde mitten in
    # einem Wort (file:///C:/... enthielte sonst "e:///"). Das UNC-Muster verlangt einen
    # Hostnamen und danach einen EINFACHEN Trenner, sonst traefe es JSON mit escapten Backslashes.
    $pathRegexes = if ($isWindowsHost) {
        @('(?<![A-Za-z0-9])[a-zA-Z]:[\\/][^"''`;,|)\s]*',
          '(?<!\\)\\\\[a-zA-Z0-9._-]+\\(?!\\)[^"''`;,|)\s]+',
          '(?<![\w.])/[a-zA-Z]/[^"''`;,|)\s]*',
          '(?<![\w.:/-])/tmp(?=[/\s"'';|&)]|$)[^"''`;,|)\s]*')
    } else {
        # Der linke Anker verhindert Treffer in URLs wie https://example.org/x und in "Accept: */*".
        @('(?<![A-Za-z0-9:/.*])/(?!/)[^"''`;,|)\s]+')
    }
    foreach ($rx in $pathRegexes) {
        foreach ($m in [regex]::Matches($cmdN, $rx)) {
            # Seit 6.5 (Mac-Test von 6.4, Fall 55): Beginnt ein Treffer direkt hinter einem Buchstaben ausserhalb von A-Z
            # (Umlaut) und liegt er in einem zitierten Pfad, den der erste Durchgang schon als Ganzes geprueft hat, ist er
            # nur ein Stueck davon: In "/Users/x/Projekte <Umlaut>/Verein/a b.md" galt sonst "/Verein/a" als eigener Pfad,
            # und Schreiben in eine Freigabe mit Umlaut wurde gesperrt. Nur diese Stuecke fallen weg; ein Treffer
            # unquotiert oder in einem zitierten Text, der selbst kein Pfad ist (sh -c "cd ..."), zaehlt weiter wie bisher.
            # Ein Stueck mit ".." bleibt: "Ae/../../x" kann aus dem Arbeitsverzeichnis herausfuehren.
            if (-not $isWindowsHost -and $m.Index -gt 0 -and [string]$cmdN[$m.Index - 1] -match '[\p{L}\p{M}\p{N}]' -and $m.Value -notmatch $parentPattern) {
                $innen = $false
                foreach ($z in $ganzZitiert) { if ($m.Index -ge $z[0] -and ($m.Index + $m.Length) -le $z[1]) { $innen = $true; break } }
                if ($innen) { continue }
            }
            $found += $m.Value
        }
    }
    # Unquotierte relative Pfade mit Elternsegmenten. Zitierte Argumente wurden oben als Ganzes
    # geprueft und duerfen hier nicht nochmals am Leerzeichen zerfallen. URLs bleiben frei.
    $unquotedPaths = [regex]::Replace($cmdN, $quotedPattern, ' ')
    foreach ($m in [regex]::Matches($unquotedPaths, '[^"''`;,|()<>\s]+')) {
        $pfad = $m.Value
        if ($pfad -match $parentPattern -and $pfad -notmatch '^[A-Za-z][A-Za-z0-9+.-]*://' -and
            -not (Normalize-AbsolutePath $pfad)) {
            $aufgeloest = Resolve-TargetPath $pfad $cwd
            if ($aufgeloest) { $found += $aufgeloest }
        }
    }
    return @($found | Select-Object -Unique)
}

# Eine Pfadliste lesen (freigegebene-pfade.txt, gesperrte-pfade.txt): eine Angabe je Zeile,
# absolut, ~ und $HOME erlaubt, # ist Kommentar. "keine"/"none" ist der alte Marker des
# Besitzers fuer "nichts gesperrt" (bis 4.11) und kein Pfad.
#
# Eine Freigabe traegt vorn ihre Stufe (seit 5.0, Vorgabe des Herausgebers: der Besitzer
# entscheidet bei jeder Freigabe selbst, ob nur gelesen oder auch geschrieben werden darf):
#   lesen: C:\Pfad                  nur Lesen
#   lesen-und-schreiben: C:\Pfad    Lesen und Schreiben
# Eine Zeile ohne Stufe gilt als "lesen", die vorsichtigere Lesart.
$stufenRx = '^(?i)(lesen-und-schreiben|lesen)\s*:\s+(.+)$'

function Split-ListenZeile([string]$zeile) {
    $l = $zeile.Trim()
    if ($l -eq '' -or $l.StartsWith('#') -or $l -ieq 'keine' -or $l -ieq 'none') { return $null }
    $stufe = 'lesen'
    if ($l -match $stufenRx) { $stufe = $matches[1].ToLower(); $l = $matches[2].Trim() }
    $n = Normalize-AbsolutePath (Expand-BekannteVariablen $l)
    if (-not $n) { return $null }
    return @{ pfad = $n; stufe = $stufe }
}

# Eintraege der anderen Plattform (seit 6.4, Issue #16): Wer ein Repo zwischen Windows und macOS oder Linux umzieht,
# findet in den Listen Pfade, die dort nichts bedeuten (C:\Ordner auf dem Mac, /Users/... unter Windows). Sie wirken
# nicht, liessen sich mit freigeben.ps1 aber auch nicht zuruecknehmen, weil der Pfad als relativ galt und an den
# aktuellen Ordner gehaengt wurde. $win steht fuer die Reihe offen, damit sie beide Plattformen prueft.
function Test-FremdePlattform([string]$p, [bool]$win = $isWindowsHost) {
    $p = ([string]$p).Trim().Trim('"').Trim("'")
    # Unter Windows kennt Git-Bash /c/... und /tmp; beides formt Normalize-AbsolutePath um, es ist kein fremder Pfad.
    if ($win) { return ($p -match '^/(?!/)' -and $p -notmatch '^/[a-zA-Z](/|$)' -and $p -notmatch '^/tmp(/|$)') }
    return ($p -match '^[a-zA-Z]:[\\/]' -or $p -match '^\\\\')
}

# Der Pfadteil einer Listenzeile, wie er dasteht (ohne Stufe, ohne Aufloesung); leer fuer Kommentar und Leerzeile.
function Get-ListenPfadRoh([string]$zeile) {
    $l = ([string]$zeile).Trim()
    if ($l -eq '' -or $l.StartsWith('#')) { return '' }
    if ($l -match $stufenRx) { $l = $matches[2].Trim() }
    return $l
}

function Get-FremdeEintraege([string]$datei, [bool]$win = $isWindowsHost) {
    $liste = @()
    if (-not $datei -or -not (Test-Path -LiteralPath $datei)) { return $liste }
    foreach ($line in Get-Content -LiteralPath $datei -Encoding UTF8) {
        $roh = Get-ListenPfadRoh $line
        if ($roh -and (Test-FremdePlattform $roh $win)) { $liste += $roh }
    }
    return $liste
}

# Vergleichsform eines fremden Eintrags: Windows-Pfade ohne Unterschied von Gross/Klein und Trenner, POSIX-Pfade
# woertlich; der Trenner am Ende zaehlt nicht.
function Get-FremdSchluessel([string]$p) {
    $p = ([string]$p).Trim().Trim('"').Trim("'")
    if ($p -match '^[a-zA-Z]:[\\/]' -or $p -match '^\\\\') { return $p.Replace('/', '\').TrimEnd('\').ToLowerInvariant() }
    return $p.TrimEnd('/')
}

# Entfernt Eintraege der anderen Plattform woertlich, ohne Pfadaufloesung. Rueckgabe: Zahl der entfernten Zeilen.
function Remove-FremderEintrag([string]$datei, [string]$eintrag, [bool]$win = $isWindowsHost) {
    if (-not $datei -or -not (Test-Path -LiteralPath $datei)) { return 0 }
    $soll = Get-FremdSchluessel $eintrag
    $neu = @(); $weg = 0
    foreach ($z in @(Get-Content -LiteralPath $datei -Encoding UTF8)) {
        $roh = Get-ListenPfadRoh $z
        if ($roh -and (Test-FremdePlattform $roh $win) -and ((Get-FremdSchluessel $roh) -ceq $soll)) { $weg++ } else { $neu += $z }
    }
    if ($weg -gt 0) { [System.IO.File]::WriteAllLines($datei, [string[]]$neu, (New-Object System.Text.UTF8Encoding($false))) }
    return $weg
}

# Scratchpad des Werkzeugs (seit 6.4 je Plattform, Issue #16): unter Windows <Temp>\claude, dazu die Langform ueber
# LOCALAPPDATA (TEMP kann in der 8.3-Kurzform stehen, das Werkzeug meldet die Langform); auf macOS und Linux
# <Temp>/claude und der Ort, den Claude Code dort tatsaechlich vorgibt: /tmp/claude-<uid>, auf macOS gemeldet als
# /private/tmp/claude-<uid> (/tmp zeigt dort auf /private/tmp). Liefert die Pfade roh; alle Werte kommen als
# Parameter, damit die Reihe beide Plattformen prueft.
function Get-ScratchRoh([bool]$win, [string]$temp, [string]$localAppData, [string]$uid) {
    $liste = @()
    if ($win) {
        $liste += $temp.TrimEnd('\', '/') + '\claude'
        if ($localAppData) { $liste += $localAppData.TrimEnd('\', '/') + '\Temp\claude' }
    } else {
        $liste += $temp.TrimEnd('/') + '/claude'
        if ($uid -match '^\d+$') { $liste += @("/tmp/claude-$uid", "/private/tmp/claude-$uid") }
    }
    return $liste
}

function Get-EigeneUid {
    if ($isWindowsHost) { return '' }
    try { return [string](& id -u 2>$null | Select-Object -First 1) } catch { return '' }
}

function Read-PfadListe([string]$datei, [switch]$NurSchreiben) {
    $list = @()
    if (-not $datei -or -not (Test-Path -LiteralPath $datei)) { return $list }
    foreach ($line in Get-Content -LiteralPath $datei -Encoding UTF8) {
        $z = Split-ListenZeile $line
        if (-not $z) { continue }
        if ($NurSchreiben -and $z.stufe -ne 'lesen-und-schreiben') { continue }
        $list += $z.pfad
    }
    return $list
}

# $indexOrdner: wo die beiden Listen liegen. Leer heisst <Repo>/00_INDEX. Die Schutzkopie der
# Haertung (sperre-haerten.ps1) gibt ihren eigenen Ordner an, damit dort die Kopien gelten, die
# nur mit Adminrechten zu aendern sind.
function Get-Arbeitsbereich([string]$repoRoh, [string]$indexOrdner = '') {
    $repo = Normalize-AbsolutePath $repoRoh
    $eltern = Split-Path -Parent $repo
    $name = Split-Path -Leaf $repo
    $index = Join-Path $repo '00_INDEX'
    $listen = if ($indexOrdner) { $indexOrdner } else { $index }
    $scratch = @(foreach ($s in (Get-ScratchRoh $isWindowsHost $tempPath $env:LOCALAPPDATA (Get-EigeneUid))) { Normalize-AbsolutePath $s })
    $werkzeugLesen = @()
    if ($homePath) {
        $claudeDir = Join-Path $homePath '.claude'
        # Claude Code legt den Projektordner unter dem Repo-Pfad ab, jedes Zeichen ausser
        # Buchstaben und Ziffern wird zum Bindestrich (C:\Leo -> C--Leo).
        $werkzeugLesen += Normalize-AbsolutePath (Join-Path (Join-Path $claudeDir 'projects') ($repo -replace '[^A-Za-z0-9]', '-'))
        $werkzeugLesen += Normalize-AbsolutePath (Join-Path $claudeDir 'skills')
        $werkzeugLesen += Normalize-AbsolutePath (Join-Path $claudeDir 'plugins')
    }
    # Programmordner, nur lesend (seit 5.0): Dort liegen Programme, keine Daten des Besitzers.
    # Ohne diese Zone wuerde jeder Aufruf eines Programms mit vollem Pfad (Chrome fuer einen
    # PDF-Export, LibreOffice, ein Python unter Programme) eine Freigabe verlangen, und ein Agent,
    # der seinen Besitzer fuer Selbstverstaendliches um Erlaubnis bittet, nervt.
    $programme = @()
    if ($isWindowsHost) {
        foreach ($v in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:SystemRoot)) {
            if ($v) { $programme += Normalize-AbsolutePath $v }
        }
        if ($env:LOCALAPPDATA) { $programme += Normalize-AbsolutePath (Join-Path $env:LOCALAPPDATA 'Programs') }
    } else {
        $programme = @('/Applications', '/System', '/usr', '/bin', '/sbin', '/opt', '/Library/Frameworks')
    }
    $freigabeDatei = if ($env:LEO_GUARD_FREIGABE_KONFIG) { $env:LEO_GUARD_FREIGABE_KONFIG } else { Join-Path $listen 'freigegebene-pfade.txt' }
    $sperrDatei = if ($env:LEO_GUARD_READ_KONFIG) { $env:LEO_GUARD_READ_KONFIG } else { Join-Path $listen 'gesperrte-pfade.txt' }
    return @{
        repo          = $repo
        name          = $name
        archiv        = Normalize-AbsolutePath (Join-Path $eltern ($name + ' Archiv'))
        artifacts     = Normalize-AbsolutePath (Join-Path $eltern ($name + ' Artifacts'))
        scratch       = $scratch
        werkzeugLesen = $werkzeugLesen
        programme     = @($programme | Where-Object { $_ })
        freigabeDatei = $freigabeDatei
        sperrDatei    = $sperrDatei
        freigaben     = @(Read-PfadListe $freigabeDatei)
        freigabenSchreiben = @(Read-PfadListe $freigabeDatei -NurSchreiben)
        sperren       = @(Read-PfadListe $sperrDatei)
        # In einem fremden Projekt (seit 6.0) gibt der Besitzer im Repo seines Leo-Kinds frei; der Verteiler
        # setzt dafuer LEO_KIND_REPO, bevor er die Sperre startet.
        freigebenSkript = Join-Path (Join-Path (Join-Path $(if ($env:LEO_KIND_REPO) { $env:LEO_KIND_REPO } else { $repo }) '00_INDEX') 'scripts') 'freigeben.ps1'
    }
}

# Die eingebauten Zonen, in denen gelesen UND geschrieben werden darf.
function Get-EingebauteZonen($ab) {
    return @($ab.repo, $ab.archiv, $ab.artifacts) + @($ab.scratch)
}

# Liefert die Sperre aus gesperrte-pfade.txt, unter der $p liegt, sonst $null.
function Get-Sperre([string]$p, $ab) {
    foreach ($s in @($ab.sperren)) {
        if (Test-PathWithin $p $s) { return $s }
    }
    return $null
}

function Test-Freigegeben([string]$p, $ab, [switch]$Schreiben) {
    if ($Schreiben) { return (Test-UnterWurzel $p $ab.freigabenSchreiben) }
    return (Test-UnterWurzel $p $ab.freigaben)
}

function Test-LesenErlaubt([string]$p, $ab) {
    if (Test-UnterWurzel $p ((Get-EingebauteZonen $ab) + @($ab.werkzeugLesen) + @($ab.programme))) { return $true }
    if (-not $isWindowsHost -and $p -match '^/dev/(null|stdout|stderr|stdin|tty|fd/)') { return $true }
    # Ein Programm mit vollem Pfad aufzurufen ist kein Lesen von Daten (python.exe, git.exe).
    if ($isWindowsHost -and $p -match '(?i)\.(exe|com|cmd|bat|msc)$') { return $true }
    return (Test-Freigegeben $p $ab)
}

# Eine Freigabe dieser Breite hebt die Sperre praktisch auf: Laufwerkswurzel, Benutzerordner
# selbst oder der Ordner aller Benutzer.
function Test-ZuWeit([string]$p) {
    $n = Normalize-AbsolutePath $p
    if (-not $n) { return $false }
    if ($isWindowsHost -and $n -match '^[a-zA-Z]:\\?$') { return $true }
    if ($n -eq '/') { return $true }
    if ($homePath) {
        $h = Normalize-AbsolutePath $homePath
        if ($h -and ($n.Equals($h, $pathComparison) -or $n.Equals((Split-Path -Parent $h), $pathComparison))) { return $true }
    }
    if ($n -match '^\\\\[^\\]+\\[^\\]+$') { return $true }
    return $false
}

# Der Ordner, den der Agent dem Besitzer zur Freigabe vorschlaegt: bei einer Datei ihr
# Ordner, nie eine Laufwerkswurzel oder der Benutzerordner selbst.
function Get-FreigabeZiel([string]$p) {
    $n = Normalize-AbsolutePath $p
    if (-not $n) { return $p }
    $ziel = $n
    $istDatei = $false
    try {
        if (Test-Path -LiteralPath $n -PathType Leaf) { $istDatei = $true }
        elseif (-not (Test-Path -LiteralPath $n -PathType Container) -and [System.IO.Path]::GetExtension($n)) { $istDatei = $true }
    } catch { }
    if ($istDatei) {
        # GetDirectoryName statt Split-Path (seit 6.5, Mac-Test von 6.4): Split-Path liest "datei::$DATA" auf macOS und
        # Linux als Anbieter-Pfad und bricht mit "Cannot find a provider" ab, statt den Sperrhinweis zu liefern.
        $eltern = $null
        try { $eltern = [System.IO.Path]::GetDirectoryName($n) } catch { $eltern = Split-Path -Parent $n }
        if ($eltern -and -not (Test-ZuWeit $eltern)) { $ziel = $eltern }
    }
    return $ziel
}

function Get-FreigabeBefehl([string]$ziel, $ab, [string]$schalter = '') {
    $exe = if ($isWindowsHost) { 'powershell -NoProfile -ExecutionPolicy Bypass -File' } else { 'pwsh -NoProfile -File' }
    $s = $exe + ' "' + $ab.freigebenSkript + '" "' + $ziel + '"'
    if ($schalter) { $s += ' -' + $schalter }
    return $s
}

# Beispielpfad fuer die Befehlshilfe von freigeben.ps1 (seit 6.5, Mac-Test von 6.4): auf macOS und Linux zeigte sie
# vorher einen Windows-Pfad.
function Get-BeispielPfad([bool]$win = $isWindowsHost) {
    if ($win) { return 'C:\Pfad\zum\Ordner' }
    return '~/Pfad/zum/Ordner'
}

# Committet eine Listendatei im Repo (freigeben.ps1). Rueckgabe: 'committet', 'unveraendert' (die Datei steht wie im
# letzten Commit, etwa nach Eintragen und Zuruecknehmen eines nie committeten Eintrags) oder 'fehler'. Seit 6.5 (Mac-Test
# von 6.4): Vorher meldete freigeben.ps1 im Fall 'unveraendert' einen Git-Fehler, weil git commit ohne Aenderung mit
# Exit 1 endet.
function Invoke-ListenCommit([string]$repoPfad, [string]$rel) {
    $alt = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & git -C $repoPfad add -- $rel 2>&1 | Out-Null
        & git -C $repoPfad diff --cached --quiet -- $rel 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { return 'unveraendert' }
        & git -C $repoPfad commit -q -m "Freigaben geaendert mit freigeben.ps1" -- $rel 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { return 'committet' }
        return 'fehler'
    } finally { $ErrorActionPreference = $alt }
}

function Get-ZonenText($ab) {
    return "im eigenen Repo (" + $ab.repo + "), in den Ordnern '" + $ab.name + " Archiv' und '" + $ab.name + " Artifacts' daneben und im Scratchpad"
}

# Der Hinweis, den jede Sperre der Standardsperre traegt (AGENTS.md Abschnitt 18): Grund,
# Sperre und der fertige Befehl, den nur der Besitzer selbst ausfuehrt.
function Get-SperrHinweis([string]$art, [string]$p, $ab) {
    $ziel = Get-FreigabeZiel $p
    $sperre = Get-Sperre $p $ab
    if ($sperre) {
        return ($art + " gesperrt: " + $p + " liegt unter '" + $sperre + "', und dieser Pfad steht in 00_INDEX/gesperrte-pfade.txt. Der Besitzer hat ihn bewusst gesperrt, auch wenn ein Ordner darueber freigegeben ist (AGENTS.md Abschnitt 18). Oeffne die Sperre nie selbst und such keinen anderen Weg an die Datei. Sag [NAME] in ein, zwei Saetzen, was du wolltest und dass dieser Ordner gesperrt ist. Will er ihn wirklich oeffnen, fuehrt er selbst in seinem eigenen PowerShell-Fenster aus (der Befehl fragt nur nach einer Bestaetigung; danach gilt dort die Stufe der Freigabe darueber): " + (Get-FreigabeBefehl $sperre $ab 'Entsperren'))
    }
    $nurLesend = ''
    if ($art -eq 'Schreiben' -and (Test-Freigegeben $p $ab)) {
        $nurLesend = " Der Ordner ist schon freigegeben, aber nur zum Lesen; derselbe Befehl fragt [NAME] erneut nach der Stufe."
    }
    return ($art + " gesperrt: " + $p + " liegt ausserhalb des Arbeitsbereichs." + $nurLesend + " Ab Werk liest und schreibt dieses System nur " + (Get-ZonenText $ab) + "; alles andere auf diesem Rechner bleibt zu, bis [NAME] es selbst freigibt, damit nichts ungefragt gelesen, veraendert oder zum Modellanbieter geschickt wird (AGENTS.md Abschnitt 18). Oeffne die Sperre nie selbst und such keinen anderen Weg an die Datei. Brauchst du den Ordner fuer die Aufgabe wirklich (sonst frag nicht und arbeite ohne ihn weiter), sag [NAME] in wenigen Saetzen: wozu du ihn brauchst; welches Risiko jede Stufe hat (nur Lesen: der Inhalt geht an den Modellanbieter; Lesen und Schreiben: dazu kannst du dort Dateien aendern und loeschen, ohne dass Git sie zurueckholt); welche Stufe die Aufgabe braucht. Die Stufe waehlt er selbst, der Befehl fragt ihn danach. Gib ihm in einem Codeblock diesen Befehl fuer sein eigenes PowerShell-Fenster, zeichengleich: " + (Get-FreigabeBefehl $ziel $ab) + " . Zugangsdaten bleiben auch nach einer Freigabe gesperrt.")
}

# Eine Zeile in eine Pfadliste eintragen oder daraus entfernen. Nur fuer freigeben.ps1 und die
# Testreihe; der Agent schreibt diese Listen nie (guard-workspace.ps1 blockiert es).
# $stufe ist bei der Freigabeliste "lesen" oder "lesen-und-schreiben", bei der Sperrliste leer.
# Rueckgabe: hinzugefuegt, geaendert (gleicher Pfad, andere Stufe), schon-da, entfernt, nicht-gefunden.
function Set-PfadInListe([string]$datei, [string]$pfad, [switch]$Entfernen, [string[]]$kopf = @(), [string]$stufe = '') {
    $ziel = Normalize-AbsolutePath $pfad
    if (-not $ziel) { throw "Kein absoluter Pfad: $pfad" }
    $zeile = if ($stufe) { $stufe + ': ' + $ziel } else { $ziel }
    $zeilen = @()
    if (Test-Path -LiteralPath $datei) { $zeilen = @(Get-Content -LiteralPath $datei -Encoding UTF8) }
    else { $zeilen = @($kopf) }
    $treffer = @()
    $gleicheStufe = $false
    for ($i = 0; $i -lt $zeilen.Count; $i++) {
        $z = Split-ListenZeile ([string]$zeilen[$i])
        if ($z -and $z.pfad.Equals($ziel, $pathComparison)) {
            $treffer += $i
            if (-not $stufe -or $z.stufe -eq $stufe) { $gleicheStufe = $true }
        }
    }
    if (-not $Entfernen -and $treffer.Count -gt 0 -and -not $gleicheStufe) {
        $neu = @()
        for ($i = 0; $i -lt $zeilen.Count; $i++) { if ($treffer -notcontains $i) { $neu += $zeilen[$i] } }
        $neu += $zeile
        [System.IO.File]::WriteAllLines($datei, [string[]]$neu, (New-Object System.Text.UTF8Encoding($false)))
        return 'geaendert'
    }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    if ($Entfernen) {
        if ($treffer.Count -eq 0) { return 'nicht-gefunden' }
        $neu = @()
        for ($i = 0; $i -lt $zeilen.Count; $i++) { if ($treffer -notcontains $i) { $neu += $zeilen[$i] } }
        [System.IO.File]::WriteAllLines($datei, [string[]]$neu, $utf8)
        return 'entfernt'
    }
    if ($treffer.Count -gt 0) { return 'schon-da' }
    $zeilen += $zeile
    [System.IO.File]::WriteAllLines($datei, [string[]]$zeilen, $utf8)
    return 'hinzugefuegt'
}

# --- Haertung mit verwalteten Einstellungen (sperre-haerten.ps1, seit 5.1) -------------------
# Wo Claude Code seine verwalteten Einstellungen liest und wo die Schutzkopie der Sperren liegt.
# Beides ist nur mit Administratorrechten zu aendern. $systemOrdner ersetzt den Systemordner in
# der Testreihe.
$haertungsDateien = @(
    '00_INDEX/scripts/guard-read.ps1', '00_INDEX/scripts/guard-workspace.ps1',
    '00_INDEX/scripts/guard-git.ps1', '00_INDEX/scripts/guard-mail.ps1',
    '00_INDEX/scripts/guard-fremdsysteme.ps1', '00_INDEX/scripts/guard-extern.ps1',
    '00_INDEX/scripts/leo-hook.ps1', '00_INDEX/scripts/lib/arbeitsbereich.ps1',
    '00_INDEX/scripts/lib/schutzliste.ps1', '00_INDEX/scripts/lib/eingehaengt-ausschluss.ps1',
    '00_INDEX/scripts/guard-finanzen.ps1', '00_INDEX/scripts/sicherheitsmail.json',
    '00_INDEX/scripts/guard-fremdinhalt.ps1', '00_INDEX/scripts/fremdinhalt.json',
    '00_INDEX/scripts/guard-pflichtlektuere.ps1', '00_INDEX/scripts/pflichtlektuere.json')
$haertungsListen = @('00_INDEX/freigegebene-pfade.txt', '00_INDEX/gesperrte-pfade.txt', '00_INDEX/extern-freigaben.txt')
# Die Sperren als Hook-Namen (seit 6.0 sechs, seit 6.1 sieben, seit 6.2 acht, seit 7.0 neun).
$sperrNamen = @('guard-read', 'guard-workspace', 'guard-git', 'guard-mail', 'guard-fremdsysteme', 'guard-extern', 'guard-finanzen', 'guard-fremdinhalt', 'guard-pflichtlektuere')
# Die Werkzeuge, bei denen jede Sperre laeuft. Eine Stelle fuer hooks-einrichten.ps1 (Profil und Projektdatei) und
# sperre-haerten.ps1 (Haertung): Seit der vierten Pruefung von 6.0 nimmt die Haertung die Matcher von hier und nicht
# aus .claude/settings.json, die der Agent beschreiben kann.
$matcherJe = @{
    'guard-workspace'    = 'Write|Edit|NotebookEdit|MultiEdit|Bash|PowerShell'
    'guard-git'          = 'Bash|PowerShell'
    'guard-mail'         = 'Bash|PowerShell'
    'guard-read'         = 'Read|Grep|Glob|NotebookRead|Bash|PowerShell'
    'guard-fremdsysteme' = 'Bash|PowerShell|Write|Edit|MultiEdit|NotebookEdit|Read|NotebookRead|Grep|Glob|mcp__.*(javascript|browser_batch|navigate).*'
    'guard-extern'       = 'mcp__.*'
    'guard-finanzen'     = 'Bash|PowerShell|Write|Edit|MultiEdit|NotebookEdit|Read|NotebookRead|Grep|Glob|mcp__.*__(javascript_tool|browser_batch|navigate|computer|form_input|find|read_page|get_page_text|preview_start|tabs_select|tabs_create|tabs_create_mcp|file_upload|upload_image|scroll_to)$'
    # Seit 6.2: Der Fremd-Modus muss jede Quelle fremden Inhalts sehen (Lesen, Web, Subagenten, Connectoren) und
    # jeden Weg nach aussen und in steuernde Dateien.
    'guard-fremdinhalt'  = 'Write|Edit|MultiEdit|NotebookEdit|Bash|PowerShell|Read|NotebookRead|Grep|WebFetch|WebSearch|Agent|Task|mcp__.*'
    # Seit 7.0: haelt eine Handlung an, bis das Regelmodul oder die lokale AGENTS.md dazu gelesen ist.
    'guard-pflichtlektuere' = 'Write|Edit|NotebookEdit|MultiEdit|Bash|PowerShell|Read|Grep|Glob|NotebookRead|mcp__.*'
}
# Sperren, die zusaetzlich nach dem Werkzeugaufruf oder beim Sessionstart laufen (seit 6.1). Nur PreToolUse traegt
# "onFailure": "block": Ein PostToolUse- oder SessionStart-Hook, der nicht startet, haelt keinen Aufruf auf, und
# ein "block" dort sperrte nichts, was nicht schon geschehen ist. Matcher und Zeitlimit stehen hier fest, nicht in
# der Projektdatei, aus demselben Grund wie $matcherJe.
$sperrZusatz = @(
    @{ name = 'guard-finanzen'; ereignis = 'PostToolUse'; matcher = 'Bash|PowerShell|Read|Grep|mcp__.*'; timeout = 20 }
    @{ name = 'guard-finanzen'; ereignis = 'SessionStart'; matcher = ''; timeout = 60 }
    # Seit 6.2 der Fremd-Modus: nach dem Werkzeugaufruf die Suche nach eingeschleusten Anweisungen in Web und
    # Connectoren (Lesen und Shell wertet er aus dem Verlauf aus), am Ende jeder Antwort die Meldepflicht (Stop).
    @{ name = 'guard-fremdinhalt'; ereignis = 'PostToolUse'; matcher = 'WebFetch|WebSearch|mcp__.*'; timeout = 60 }   # seit 7.0 statt 15: auf einem ausgelasteten Rechner lief der Hook sonst ab
    @{ name = 'guard-fremdinhalt'; ereignis = 'Stop'; matcher = ''; timeout = 60 }
    # Seit 7.0 die Pflichtlektuere: ein Entwurf an Dritte in der Schlussantwort, ohne dass die Voice-Datei gelesen ist.
    @{ name = 'guard-pflichtlektuere'; ereignis = 'Stop'; matcher = ''; timeout = 60 }
)

# Welche Dateien eine Kopie der Sperren braucht, gemessen an IHRER Version (seit 6.1): Eine Kopie aus einem aelteren
# Stand ist vollstaendig, wenn sie hat, was ihr eigener Stand verlangt. Gemessen an der neuen Liste galt nach einem
# Update jede Kopie aus 6.0 als unvollstaendig (guard-finanzen.ps1 fehlte), und Sessionstart und Reparatur meldeten
# faelschlich, die Sperren stuenden nicht. Quelle ist die Liste in der arbeitsbereich.ps1 dieses Stands.
function Get-SollAusText([string]$text) {
    if (-not $text) { return $null }
    $m = [regex]::Match($text, '(?s)\$haertungsDateien\s*=\s*@\((.*?)\)')
    if (-not $m.Success) { return $null }
    $liste = @([regex]::Matches($m.Groups[1].Value, '''(00_INDEX/[^'']+)''') | ForEach-Object { $_.Groups[1].Value })
    if ($liste.Count -eq 0) { return $null }
    return $liste
}
function Get-KopieSoll([string]$kopie) {
    $ab = Join-Path (Join-Path (Join-Path (Join-Path $kopie '00_INDEX') 'scripts') 'lib') 'arbeitsbereich.ps1'
    try {
        if (Test-Path -LiteralPath $ab) {
            $liste = Get-SollAusText ([System.IO.File]::ReadAllText($ab))
            if ($liste) { return $liste }
        }
    } catch { }
    return $haertungsDateien
}
function Get-KopieFehlt([string]$kopie) {
    return @(Get-KopieSoll $kopie | Where-Object { -not (Test-Path -LiteralPath (Join-Path $kopie $_)) })
}

# Der auf dem Grundgeruest gepruefte Stand der eingespielten Version (seit der vierten Pruefung von 6.0, fuer
# sperre-haerten.ps1; hooks-einrichten.ps1 prueft gleich). Liefert @{ stand = <commit>; version = <X.Y> } oder
# @{ grund = <Text> }. Git laeuft ohne Ersatzobjekte (git replace) und ls-remote ausserhalb des Repos mit leerer
# globaler Einstellung, damit weder refs/replace noch ein insteadOf in .git/config den Abgleich umlenkt.
function Get-GeprueftStand([string]$repo, [string]$quelle = 'https://github.com/flomeile/leo-core') {
    $version = $null; $agentsVersion = $null
    $ms = Join-Path $repo 'MEIN-SYSTEM.md'
    if (Test-Path -LiteralPath $ms) { if ((Get-Content -LiteralPath $ms -Raw -Encoding UTF8) -match '(?m)^\|\s*Eingespielte Version\s*\|\s*([0-9]+\.[0-9]+)\s*\|') { $version = $matches[1] } }
    $ag = Join-Path $repo 'AGENTS.md'
    if (Test-Path -LiteralPath $ag) { if (((Get-Content -LiteralPath $ag -Encoding UTF8 -TotalCount 12) -join "`n") -match '(?m)^version:\s*([0-9]+\.[0-9]+)\s*$') { $agentsVersion = $matches[1] } }
    if (-not $version) { $version = $agentsVersion }
    if (-not $version) { return @{ grund = 'keine eingespielte Version lesbar' } }
    if ($agentsVersion -and $version -ne $agentsVersion) { return @{ grund = "Update nicht abgeschlossen (MEIN-SYSTEM.md $version, AGENTS.md $agentsVersion)" } }
    $tag = 'v' + $version
    $altR = $env:GIT_NO_REPLACE_OBJECTS; $altG = $env:GIT_CONFIG_GLOBAL; $altS = $env:GIT_CONFIG_NOSYSTEM
    $leer = Join-Path ([System.IO.Path]::GetTempPath()) ('leo-gitleer-' + [System.Guid]::NewGuid().ToString('N'))
    try {
        $env:GIT_NO_REPLACE_OBJECTS = '1'
        $altE = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $lokal = @(& git -c safe.directory=* -C $repo rev-parse ($tag + '^{commit}') 2>$null)[0]
        New-Item -ItemType Directory -Force -Path $leer | Out-Null
        $leereDatei = Join-Path $leer 'leer.gitconfig'
        [System.IO.File]::WriteAllText($leereDatei, '')
        $env:GIT_CONFIG_GLOBAL = $leereDatei; $env:GIT_CONFIG_NOSYSTEM = '1'
        $zeilen = @(& git -C $leer ls-remote --tags $quelle ('refs/tags/' + $tag) ('refs/tags/' + $tag + '^{}') 2>$null)
        $ErrorActionPreference = $altE
    } finally {
        $env:GIT_NO_REPLACE_OBJECTS = $altR; $env:GIT_CONFIG_GLOBAL = $altG; $env:GIT_CONFIG_NOSYSTEM = $altS
        Remove-Item -LiteralPath $leer -Recurse -Force -ErrorAction SilentlyContinue
    }
    $fern = $null
    foreach ($z in $zeilen) { if ($z -match ('^([0-9a-f]{40})\s+refs/tags/' + [regex]::Escape($tag) + '\^\{\}$')) { $fern = $matches[1] } }
    if (-not $fern) { foreach ($z in $zeilen) { if ($z -match ('^([0-9a-f]{40})\s+refs/tags/' + [regex]::Escape($tag) + '$')) { $fern = $matches[1] } } }
    if (-not $lokal) { return @{ grund = "Tag $tag fehlt lokal" } }
    if (-not $fern) { return @{ grund = "Tag $tag auf dem Grundgeruest nicht erreichbar (kein Netz?)" } }
    if ($lokal -ne $fern) { return @{ grund = "Tag $tag zeigt lokal auf einen anderen Commit als auf dem Grundgeruest" } }
    return @{ stand = $lokal; version = $version }
}

# Ohne Adminrechte (seit 6.0): Die Kopie der Sperren liegt im Benutzerprofil, die Hooks stehen in den
# persoenlichen Einstellungen von Claude Code und gelten damit in jedem Projekt. Beides liegt ausserhalb des
# Arbeitsbereichs; die Schreibsperre haelt den Agenten davon fern. hooks-einrichten.ps1 befuellt die Kopie
# nur aus dem offiziellen Versionsstand, freigeben.ps1 traegt die Listen ein.
function Get-ProfilOrt([string]$repo, [string]$heimOrdner = '') {
    $h = if ($heimOrdner) { $heimOrdner } else { $homePath }
    $n = Normalize-AbsolutePath $repo
    $slug = ($n -replace '[^A-Za-z0-9]', '-').Trim('-')
    return @{
        kopie    = Join-Path (Join-Path $h '.leo-sperren') $slug
        settings = Join-Path (Join-Path $h '.claude') 'settings.json'
    }
}

function Get-HaertungsOrt([string]$repo, [string]$systemOrdner = '') {
    $sys = $systemOrdner
    if (-not $sys) {
        if ($isWindowsHost) { $sys = Join-Path $env:ProgramFiles 'ClaudeCode' }
        elseif ($IsMacOS) { $sys = '/Library/Application Support/ClaudeCode' }
        else { $sys = '/etc/claude-code' }
    }
    $n = Normalize-AbsolutePath $repo
    $slug = ($n -replace '[^A-Za-z0-9]', '-').Trim('-')
    return @{
        system = $sys
        dropin = Join-Path (Join-Path $sys 'managed-settings.d') ('50-leo-' + $slug + '.json')
        kopie  = Join-Path (Join-Path $sys 'leo') $slug
    }
}

# Stand der Haertung: fehlt, aktuell oder veraltet (die Schutzkopie weicht vom Repo ab, etwa nach
# einem Update oder einer Freigabe, die noch nicht uebernommen ist). Liefert dazu die Abweichungen.
function Get-HaertungsStand([string]$repo, $ort) {
    if (-not (Test-Path -LiteralPath $ort.dropin)) { return @{ stand = 'fehlt'; abweichend = @() } }
    $ab = @()
    foreach ($rel in ($haertungsDateien + $haertungsListen)) {
        $q = Join-Path $repo $rel
        $k = Join-Path $ort.kopie $rel
        $qda = Test-Path -LiteralPath $q
        $kda = Test-Path -LiteralPath $k
        if (-not $qda -and -not $kda) { continue }
        if ($qda -ne $kda) { $ab += $rel; continue }
        if ((Get-InhaltPruefsumme $q) -ne (Get-InhaltPruefsumme $k)) { $ab += $rel }
    }
    return @{ stand = $(if ($ab.Count -eq 0) { 'aktuell' } else { 'veraltet' }); abweichend = $ab }
}

# SHA-256 einer Datei ueber .NET statt Get-FileHash: Startet PowerShell 7 ein Windows PowerShell 5.1 (oder
# Claude Code, das aus einem PowerShell-7-Fenster kam, einen Hook), erbt 5.1 den Modulpfad von 7 und findet
# Get-FileHash nicht (gefunden in der Pruefung von 6.0).
function Get-DateiPruefsumme([string]$p) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($p))) } finally { $sha.Dispose() }
}

# Dieselbe Pruefsumme, aber CRLF zaehlt wie LF (seit 6.6, Issue #22): sperre-haerten.ps1 schreibt die Schutzkopie aus
# dem Git-Objekt (LF), im Arbeitsbaum steht unter Windows mit core.autocrlf=true CRLF. Der Vergleich der Rohbytes
# meldete deshalb jede Sperre direkt nach der Haertung als abweichend, und eine echte Abweichung fiel nicht mehr auf.
# Latin-1 bildet jedes Byte auf genau ein Zeichen ab, der Rest des Inhalts wird also weiterhin bytegenau verglichen.
function Get-InhaltPruefsumme([string]$p) {
    $latin1 = [System.Text.Encoding]::GetEncoding(28591)
    $text = $latin1.GetString([System.IO.File]::ReadAllBytes($p)).Replace("`r`n", "`n")
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($latin1.GetBytes($text))) } finally { $sha.Dispose() }
}
