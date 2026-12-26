# guard-fremdinhalt-gh-lesen-tests.ps1
# Regressionsreihe fuer das Lesen von gh-Aufrufen in guard-fremdinhalt.ps1 (Get-GhOrte, seit 7.0): Befehle in Woerter
# zerlegen (Bash und PowerShell), Ziel-Repo bestimmen, Laufzeit bei langen Befehlen. Die Funktionen werden aus dem Skript
# geholt und direkt aufgerufen; den Weg durch die ganze Sperre prueft guard-fremdinhalt-gh-tests.ps1. Kein Netz, kein gh.
# PFLICHT vor und nach jeder Aenderung an der Sperre, unter beiden Interpretern:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File guard-fremdinhalt-gh-lesen-tests.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File guard-fremdinhalt-gh-lesen-tests.ps1
# Exit 0 = alles gruen. ASCII-only.
$ErrorActionPreference = 'Stop'
$istWin = [IO.Path]::DirectorySeparatorChar -eq '\'
$text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'guard-fremdinhalt.ps1'))
$a = $text.IndexOf('# ---------------------------------------------------------------- Veroeffentlichen ueber gh'); $e = $text.IndexOf('function Get-Urteile(')
if ($a -lt 0 -or $e -lt $a) { 'FAIL Abschnitt im Skript nicht gefunden'; exit 1 }
. ([scriptblock]::Create($text.Substring($a, $e - $a)))
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'guard-fremdinhalt.ps1'), [ref]$null, [ref]$null)
$fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-EigenesKonto' }, $true)
. ([scriptblock]::Create($fn.Extent.Text))
# Wegwerf-Repo: Das eigene Konto liest die Sperre aus seinem Remote
$eigen = Join-Path ([IO.Path]::GetTempPath()) ('leo-gh-lesen-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $eigen | Out-Null
$ErrorActionPreference = 'Continue'
& git -C $eigen init -q 2>&1 | Out-Null
& git -C $eigen config remote.origin.url https://github.com/mein-konto/notizen.git 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
$Repo = $eigen
$falsch = @(); $anzahl = 0
function Fall([string]$soll, [string]$befehl, [bool]$ps = $false, [string]$cwd = $eigen, [double]$sek = 0) {
    $script:anzahl++; $u = [Diagnostics.Stopwatch]::StartNew()
    try { $o = @(Get-GhOrte $befehl $ps $cwd | Where-Object { $_ }) } catch { $o = @("FEHLER $($_.Exception.Message) Zeile $($_.InvocationInfo.ScriptLineNumber)"); if ($soll -eq 'ask') { $soll = 'kein Fehler' } }
    $ist = if ($o.Count) { 'ask' } else { 'frei' }
    $kurz = $befehl.Substring(0, [math]::Min(150, $befehl.Length)) -replace '\r?\n', '\n'
    if ($ist -ne $soll) { $script:falsch += "soll $soll, ist $ist [$($o -join ', ')]: $(if ($ps) { 'PS ' })$kurz" }
    if ($sek -and $u.Elapsed.TotalSeconds -gt $sek) { $script:falsch += "Laufzeit $([math]::Round($u.Elapsed.TotalSeconds, 1)) s, erlaubt ${sek}: $kurz" }
}
$n = "`n"; $q = [string][char]34; $s = [string][char]39
foreach ($ps in @($false, $true)) {
    # Anfuehrungszeichen vor dem Ziel
    Fall 'ask' 'gh pr create --title "Titel" -R fremd/repo --body "Das ist ein Text"' $ps
    Fall 'ask' 'gh pr create --title "Titel" -R "fremd/repo"' $ps
    Fall 'ask' "gh issue create --title 'Fehler' -R fremd/repo --body 'Das ist ein Text'" $ps
    Fall 'frei' 'gh issue comment 1 -R mein-konto/notizen --body "siehe -R fremd/repo dort"' $ps
    Fall 'frei' 'gh issue comment 1 --body "gh pr create -R fremd/repo; gh gist create a.txt"' $ps
    Fall 'ask' 'gh issue comment 1 --body "a; b" -R fremd/repo' $ps
    Fall 'ask' ('gh issue comment 1 --body "eins' + $n + 'zwei; drei" -R fremd/repo') $ps
    # Schreibweisen des Ziels
    Fall 'frei' 'gh issue comment 1 --repo=mein-konto/notizen --body x' $ps 'C:\gibt\es\nicht'
    Fall 'frei' 'gh issue comment 1 -Rmein-konto/notizen --body x' $ps 'C:\gibt\es\nicht'
    Fall 'frei' 'gh issue comment 1 -R=mein-konto/notizen --body x' $ps 'C:\gibt\es\nicht'
    Fall 'ask' 'gh issue comment 1 --body --help -R fremd/repo' $ps
    Fall 'ask' 'gh repo create --public' $ps
    Fall 'ask' 'gh repo edit --visibility public' $ps
    Fall 'ask' 'gh repo create -c fremd/neu --private' $ps
    Fall 'ask' 'gh repo create --private -s . fremd/neu' $ps
    Fall 'ask' 'gh repo create --private -g Python fremd/neu' $ps
    Fall 'frei' 'gh repo create neu --private -d "a/b und c"' $ps
    Fall 'ask' 'gh repo sync && gh issue comment 1 -R fremd/repo --body x' $ps
    Fall 'ask' 'cd "a|b"; gh issue comment 1 --body x' $ps
    # Schalter ohne Wert, anderer Host, Ziel in einer Variablen
    Fall 'ask' 'gh pr review --comment https://github.com/fremd/repo/pull/3 --body x' $ps
    Fall 'ask' 'gh issue edit --remove-milestone https://github.com/fremd/repo/issues/5 --body x' $ps
    Fall 'ask' 'gh repo create --private --add-readme fremd/neu' $ps
    Fall 'ask' 'gh repo edit --template fremd/repo' $ps
    Fall 'ask' 'gh issue transfer 5 fremd/repo' $ps
    Fall 'frei' 'gh issue close 12 --comment "siehe https://github.com/fremd/repo/issues/3"' $ps
    Fall 'frei' 'gh issue close 12 --comment https://github.com/fremd/repo/issues/3' $ps
    Fall 'ask' 'gh issue comment 1 -R boese.example/mein-konto/x --body y' $ps
    Fall 'ask' 'gh issue comment 1 -R github.com/fremd/repo --body y' $ps
    Fall 'ask' 'gh issue comment 1 -R https://github.com/fremd/repo.git --body y' $ps
    Fall 'frei' 'gh issue comment 1 -R github.com/mein-konto/x --body y' $ps 'C:\gibt\es\nicht'
    Fall 'ask' 'gh issue comment https://boese.example/mein-konto/x/issues/1 --body y' $ps
    Fall 'ask' 'gh api --hostname boese.example repos/mein-konto/x/issues -f body=y' $ps
    Fall 'frei' 'gh api --hostname github.com repos/mein-konto/x/issues -f body=y' $ps
    Fall 'ask' 'bash -ec "gh issue comment 1 -R fremd/repo --body x"' $ps
    Fall 'ask' 'cmd //c gh issue comment 1 -R fremd/repo --body x' $ps
    Fall 'ask' 'pwsh -Comm "gh issue comment 1 -R fremd/repo --body x"' $ps
    Fall 'ask' 'powershell "gh issue comment 1 -R fremd/repo --body x"' $ps
    Fall 'ask' 'gh discussion create -R fremd/repo --title x' $ps
    Fall 'ask' 'gh -R fremd/repo issue comment 1 --body x' $ps
    Fall 'ask' 'gh issue -R fremd/repo comment 1 --body x' $ps
    Fall 'ask' 'gh issue comment 1 --repo=fremd/repo --body x' $ps
    Fall 'ask' 'gh issue comment 1 --repo fremd/repo --body x' $ps
    Fall 'ask' 'gh issue comment 1 -Rfremd/repo --body x' $ps
    Fall 'frei' 'gh issue comment 1 -R https://github.com/mein-konto/notizen --body x' $ps
    Fall 'ask' 'gh issue comment https://github.com/fremd/repo/issues/3 -R mein-konto/notizen --body x' $ps
    Fall 'frei' 'gh issue comment 1 -R mein-konto/notizen --body https://github.com/fremd/repo/issues/3' $ps
    Fall 'ask' 'gh pr review --approve https://github.com/fremd/repo/pull/3' $ps
    # -r ist nicht -R
    Fall 'frei' 'gh issue close 12 -r completed' $ps
    Fall 'frei' 'gh pr create -r petra --title x --body y' $ps
    Fall 'ask' 'gh pr create -r mein-konto/team --title x' $ps 'C:\gibt\es\nicht'
    Fall 'frei' 'gh pr merge 3 -r -d -R mein-konto/notizen' $ps
    Fall 'ask' 'gh pr review 3 -a -R fremd/repo' $ps
    # weitere Unterbefehle
    Fall 'ask' 'gh issue new -R fremd/repo --title x' $ps
    Fall 'ask' 'gh pr new -R fremd/repo --title x' $ps
    Fall 'ask' 'gh pr merge 3 -R fremd/repo' $ps
    Fall 'ask' 'gh label create x -R fremd/repo' $ps
    Fall 'ask' 'gh secret set NAME -R fremd/repo --body wert' $ps
    Fall 'ask' 'gh workflow run bau.yml -R fremd/repo' $ps
    Fall 'ask' 'gh release upload v1 a.zip -R fremd/repo' $ps
    Fall 'frei' 'gh release download v1 -R fremd/repo' $ps
    Fall 'frei' 'gh issue view 3 -R fremd/repo --comments' $ps
    Fall 'frei' 'gh search issues "gh pr create" --repo fremd/repo' $ps
    Fall 'frei' 'gh auth status' $ps
    Fall 'frei' 'gh issue create --help' $ps
    Fall 'ask' 'gh gist new a.txt' $ps
    Fall 'ask' 'gh gist create a.txt --desc "x"' $ps
    Fall 'frei' 'gh gist list' $ps
    Fall 'ask' 'gh project item-create 1 --owner fremd --title x' $ps
    Fall 'frei' 'gh project item-create 1 --owner "@me" --title x' $ps
    Fall 'frei' 'gh project item-create 1 --owner mein-konto --title x' $ps
    Fall 'ask' 'gh run rerun 5 -R fremd/repo' $ps
    # Repos anlegen und umstellen
    Fall 'ask' 'gh repo create --private fremd/neu' $ps
    Fall 'ask' 'gh repo create "neu" --public --description "ein Test"' $ps
    Fall 'ask' 'gh repo create neu --visibility public' $ps
    Fall 'frei' 'gh repo create neu --private --description "ein public Test"' $ps
    Fall 'frei' 'gh repo clone fremd/repo' $ps
    Fall 'frei' 'gh repo fork fremd/repo --clone' $ps
    Fall 'ask' 'gh repo edit fremd/repo --description x' $ps
    # api
    Fall 'ask' 'gh api repos/fremd/repo/issues -f title="a" -X POST -f body="-X GET"' $ps
    Fall 'ask' 'gh api repos/fremd/repo/issues -ftitle=x' $ps
    Fall 'ask' 'gh api -f body="repos/mein-konto/notizen" repos/fremd/repo/issues' $ps
    Fall 'ask' 'gh api --method=PATCH /repos/fremd/repo/issues/1 --input a.json' $ps
    Fall 'ask' 'gh api https://api.github.com/repos/fremd/repo/issues -f title=x' $ps
    Fall 'frei' 'gh api repos/fremd/repo/issues --jq ".[].title"' $ps
    Fall 'frei' 'gh api -XGET search/issues -f q=x' $ps
    Fall 'frei' 'gh api orgs/mein-konto/teams -f name=x' $ps
    Fall 'ask' 'gh api orgs/fremd/teams -f name=x' $ps
    Fall 'ask' 'gh api gists -f description=x' $ps
    Fall 'ask' 'gh api graphql -F query=@a.graphql' $ps
    Fall 'ask' ('gh api graphql -f query=' + $s + 'mutation { x }' + $s) $ps
    Fall 'frei' ('gh api graphql -f owner=fremd -f query=' + $s + 'query($owner: String!) { viewer { login } }' + $s) $ps
    # mehrere Aufrufe, Kommentare, kein Aufruf
    Fall 'ask' 'gh issue list -R mein-konto/notizen; gh pr create -R fremd/repo --title y' $ps
    Fall 'frei' ('# gh pr create -R fremd/repo' + $n + 'gh pr list') $ps
    Fall 'frei' 'echo "gh pr create -R fremd/repo"' $ps
    Fall 'ask' 'cd C:/gibt/es/nicht && gh pr create --title x' $ps
}
# Bash
Fall 'ask' 'gh issue comment 1 --body "Er sagt \"ok\"" -R "fremd/repo"'
Fall 'ask' 'gh issue comment 1 --body "siehe \"a; b\" dort" -R fremd/repo'
$hd = 'gh pr create --title x --body "$(cat <<' + $s + 'EOF' + $s + $n + "Text mit `"Zitat; mehr`", don't und (Klammer" + $n + 'EOF' + $n + ')" -R '
Fall 'ask' ($hd + 'fremd/repo')
Fall 'frei' ($hd + 'mein-konto/notizen')
Fall 'ask' ("cat > a.md <<EOF${n}don't gh pr create${n}EOF${n}gh pr create -R fremd/repo --title x")
Fall 'frei' ("cat > a.md <<'EOF'${n}gh pr create -R fremd/repo${n}EOF${n}gh pr list")
Fall 'ask' ("bash <<'EOF'${n}gh pr create -R fremd/repo --title x${n}EOF")
Fall 'ask' ("cat <<EOF${n}`$(gh pr create -R fremd/repo --title x)${n}EOF")
Fall 'frei' 'URL=$(gh pr create --title x --body y -R mein-konto/notizen)'
Fall 'ask' 'URL=$(gh pr create --title x --body y -R fremd/repo)'
Fall 'ask' 'echo "$(gh pr create --title "a b" -R fremd/repo)"'
Fall 'ask' 'echo `gh pr create --title x -R fremd/repo`'
Fall 'frei' 'cd "$(git rev-parse --show-toplevel)" && gh pr create --title x'
Fall 'frei' '(cd C:/gibt/es/nicht && ls); gh pr create --title x'
Fall 'ask' 'for i in 1 2; do gh issue comment $i -R fremd/repo --body x; done'
Fall 'ask' 'if true; then gh pr create -R fremd/repo --title x; fi'
Fall 'ask' 'timeout 60 gh pr create -R fremd/repo --title x'
Fall 'ask' 'env GH_REPO=fremd/repo gh pr create --title x'
Fall 'ask' 'echo 1 2 | xargs -n1 gh issue close -R fremd/repo'
Fall 'ask' 'bash -c "gh pr create -R fremd/repo --title x"'
Fall 'ask' "bash -lc 'cd /tmp; gh gist create a.txt'"
Fall 'ask' "pwsh -NoProfile -Command 'gh gist create a.txt'"
Fall 'ask' '"/c/Program Files/GitHub CLI/gh.exe" pr create -R fremd/repo --title x'
Fall 'ask' 'GH_TOKEN=x gh gist create a.txt'
Fall 'ask' 'export GH_REPO=fremd/repo; gh pr create --title x'
Fall 'frei' 'GH_REPO=fremd/repo gh issue list; gh pr create --title x'
Fall 'ask' 'GH_REPO=mein-konto/notizen gh issue list; gh issue comment 1 --body x' $false 'C:\gibt\es\nicht'
Fall 'ask' 'gh api graphql -f query="$Q"'
Fall 'ask' 'gh issue comment 1 -R "$ZIEL" --body x'
Fall 'ask' 'gh api repos/$R/issues -f title=x'
Fall 'frei' 'git commit -m "gh pr create -R fremd/repo" && gh pr view 3'
Fall 'frei' "git commit -m 'don'\''t; gh gist create a.txt'"
Fall 'ask' ("echo 'offen${n}gh pr create -R fremd/repo --title x")
Fall 'ask' "gh pr create --title x \${n}  -R fremd/repo"
Fall 'ask' "gh pr create --title x \`r${n}  -R fremd/repo"
Fall 'frei' 'gh pr create --title x 2>/dev/null | tee a.log'
Fall 'ask' ('jq -r .x <<< "$json"' + $n + 'gh issue comment 1 -R fremd/repo --body x')
Fall 'ask' ('cat <<< hallo' + $n + 'gh issue comment 1 -R fremd/repo --body x')
Fall 'frei' ('cat <<< "gh issue comment 1 -R fremd/repo"' + $n + 'gh pr list')
Fall 'ask' ("cat <<EOF${n}a${n}gh issue comment 1 -R fremd/repo --body x")
Fall 'ask' 'function f { gh issue comment 1 -R fremd/repo --body x; }; f'
Fall 'ask' 'f() { gh issue comment 1 -R fremd/repo --body x; }; f'
# PowerShell
Fall 'frei' '$x = (gh pr list --json number | ConvertFrom-Json) ?? @(); $x.Count' $true
Fall 'ask' '$x = (gh pr create -R fremd/repo --title x) ?? @(); $x.Count' $true
Fall 'ask' 'function f { gh issue comment 1 -R fremd/repo --body x }; f' $true
Fall 'ask' '$env:GH_REPO = "fremd/repo"; gh pr create --title x' $true
Fall 'ask' '$env:GH_REPO = $z; gh pr create --title x' $true
Fall 'frei' '$env:GH_REPO = "mein-konto/notizen"; gh pr create --title x' $true 'C:\gibt\es\nicht'
Fall 'ask' 'if (Test-Path x) { & "C:\Program Files\GitHub CLI\gh.exe" pr create -R fremd/repo --title x }' $true
Fall 'ask' '1..3 | ForEach-Object { gh issue comment $_ -R fremd/repo --body x }' $true
Fall 'ask' ("gh pr create --title x ``${n}  -R fremd/repo") $true
Fall 'ask' ("`$b = @'${n}Text mit `"Zitat; mehr`"${n}'@${n}gh pr create --title x --body `$b -R fremd/repo") $true
Fall 'frei' ("`$b = @'${n}gh pr create -R fremd/repo${n}'@${n}gh pr create --title x --body `$b") $true
Fall 'ask' 'gh issue comment 1 -R $ziel --body x' $true
Fall 'ask' 'iex "gh pr create -R fremd/repo --title x"' $true
Fall 'frei' 'gh pr create --title x && gh pr view' $true
Fall 'ask' 'gh pr create --title "Er sagt `"ok; gut`"" -R fremd/repo' $true
Fall 'frei' 'Set-Location "C:\gibt\es\nicht"; Get-ChildItem' $true
Fall 'ask' 'U=https://github.com/fremd/repo/issues/1; gh issue comment "$U" --body x'
Fall 'ask' 'for u in https://github.com/fremd/repo/issues/1; do gh issue comment $u --body x; done'
Fall 'ask' 'echo https://github.com/fremd/repo/issues/1 | xargs -I{} gh issue comment {} --body x'
Fall 'ask' 'echo https://github.com/fremd/repo/issues/1 | xargs gh issue comment --body x'
Fall 'ask' '$u = "https://github.com/fremd/repo/issues/1"; gh issue comment $u --body x' $true
Fall 'frei' 'N=$(gh issue list --json number -q ".[0].number"); gh issue comment "$N" --body x'
Fall 'frei' 'U=https://github.com/mein-konto/grundgeruest/issues/1; gh issue comment "$U" --body x'
Fall 'ask' 'GH_HOST=boese.example gh issue comment 1 -R mein-konto/x --body y'
Fall 'ask' '$env:GH_HOST = "boese.example"; gh issue comment 1 -R mein-konto/x --body y' $true
Fall 'frei' 'GH_HOST=github.com gh issue comment 1 -R mein-konto/x --body y'
Fall 'ask' 'echo ${x:-$(gh issue comment 1 -R fremd/repo --body y)}'
Fall 'ask' 'echo "${x:-`gh issue comment 1 -R fremd/repo --body y`}"'
Fall 'ask' 'echo ${x:-$(gh issue comment 1 --body } -R fremd/repo)}'
Fall 'frei' 'echo ${x:-a} ${y%/*} ${#z}; gh issue comment 1 -R mein-konto/x --body "${b}"'
Fall 'ask' 'find . -name "*.md" -exec gh issue comment 1 -R fremd/repo --body-file {} \;'
Fall 'frei' '$x = $a ?? 1; gh pr create --title x --body y' $true
Fall 'ask' '$x = $a ?? 1; gh pr create --title x --body y -R fremd/repo' $true
Fall 'ask' (('${x:-' * 5000) + '; gh pr create -R fremd/repo --title x') $false $eigen 6
# -Exec ist kein -c, eigenes -R neben einer fremden Adresse im Text, Abbruch nach Zeit
Fall 'ask' 'pwsh -NoProfile -Exec Bypass -Command "gh issue comment 1 -R fremd/repo --body x"'
Fall 'ask' 'powershell -exec bypass -c "gh issue comment 1 -R fremd/repo --body x"'
Fall 'frei' 'N=5; gh issue comment $N -R mein-konto/x --body "Vorbild: https://github.com/fremd/repo"'
Fall 'ask' 'U=https://github.com/fremd/repo/issues/1; gh issue comment $U -R mein-konto/x --body y'
Fall 'ask' ('gh issue comment 1 --body "' + ('$(x)' * 20000) + '" -R fremd/repo') $false $eigen 12
# Laufzeit: im Betrieb hat die ganze Sperre 15 Sekunden
Fall 'frei' ((';a=1' * 15000) + '; gh pr list') $false $eigen 6
Fall 'ask' ('echo "' + ('x' * 100000) + "${n}gh pr create -R fremd/repo") $false $eigen 6
Fall 'ask' ("echo '" + ('x y ' * 25000) + "${n}gh pr create -R fremd/repo") $false $eigen 6
Fall 'ask' (("gh issue comment 1 --body x${n}" * 300) + 'gh issue comment 1 -R fremd/repo --body x') $false $eigen 6
Fall 'frei' (("${n}" * 200000) + 'gh pr list') $false $eigen 7
Fall 'ask' (('(' * 60) + 'gh pr create -R fremd/repo --title x' + (')' * 60)) $false $eigen 6
Fall 'ask' (('$(' * 5000) + 'gh pr create -R fremd/repo --title x') $false $eigen 6
Fall 'ask' (("gh issue comment 1 --body x${n}" * 300) + 'gh issue comment 1 -R fremd/repo --body x') $true $eigen 6
Fall 'frei' (('a b ' * 90000) + ' ohne Aufruf') $false $eigen 1
# Remotes. ~ steht fuer das At-Zeichen, damit hier nichts wie eine Mailadresse aussieht.
foreach ($r in @(@('https://github.com/fremd/repo.git', 'fremd/repo'), @('https://name~github.com/fremd/repo', 'fremd/repo'), @('git~github.com:fremd/repo.git', 'fremd/repo'), @('ssh://git~ssh.github.com:443/fremd/repo.git', 'fremd/repo'), @('ssh://git~github.com:22/fremd/repo.git', 'fremd/repo'),
        @('git~github-privat:fremd/repo.git', '?'), @('ssh://git~github-privat/fremd/repo.git', '?'), @('gh:fremd/repo', '?'), @('https://gitlab.com/fremd/repo.git', ''), @('C:/git/repo', ''), @('../repo', ''))) {
    $anzahl++; $ist = [string](Get-GhRemote @("remote.origin.url $($r[0].Replace('~', '@'))")); if ($ist -cne $r[1]) { $falsch += "Remote $($r[0]): soll '$($r[1])', ist '$ist'" }
}
# Eigenes Konto: ein Remote ueber Port 443 zaehlt, ohne Remote auf GitHub gehoert kein Repo dazu
foreach ($r in @(@(('ssh://git' + [char]64 + 'ssh.github.com:443/mein-konto/notizen.git'), 'frei'), @('https://gitlab.com/mein-konto/notizen.git', 'ask'))) {
    $ErrorActionPreference = 'Continue'; & git -C $eigen config remote.origin.url $r[0] 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
    $script:eigenesKonto = $null
    Fall $r[1] 'gh issue comment 1 -R mein-konto/notizen --body x'
}
Remove-Item -LiteralPath $eigen -Recurse -Force
foreach ($x in $falsch) { "FAIL $x" }
"guard-fremdinhalt-gh-lesen ($($PSVersionTable.PSVersion)): $anzahl Faelle, $($falsch.Count) Fehler"
exit $(if ($falsch.Count) { 1 } else { 0 })
