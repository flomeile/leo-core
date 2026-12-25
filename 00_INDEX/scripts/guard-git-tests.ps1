# guard-git-tests.ps1
# Zweck: Regressionsreihe fuer guard-git.ps1: pauschales Stagen (seit 3.3), Push auf den Standardzweig
# fremder Repos und Mergen (seit 6.0).
#
# PFLICHT: Wer den Hook aendert, faehrt diese Reihe vorher und nachher, unter pwsh und mit
# -Exe powershell. Eine Sperre ohne Testfall zaehlt nicht (AGENTS.md, Abschnitt 18).
#
# WIE: Die Reihe baut Wegwerf-Repos mit einem lokalen Ersatz fuer GitHub (Bare-Repos) in einem Ordner im
# Temp-Verzeichnis und ruft den Hook mit JSON auf stdin auf, so wie das Werkzeug es tut. Es wird nichts
# ausserhalb dieses Ordners geschrieben und nichts gepusht, ausser in die eigenen Bare-Repos beim Aufbau.
#
# AUFRUF:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\guard-git-tests.ps1"
#   ... -Exe powershell      Hook unter Windows PowerShell 5.1
#   ... -Skript <pfad>       gegen eine Arbeitskopie des Hooks
# Bewusst ASCII-only: laeuft unter Windows PowerShell 5.1 genauso wie unter PowerShell 7.
param(
    [string]$Skript = (Join-Path $PSScriptRoot 'guard-git.ps1'),
    [string]$Exe = ''
)
$ErrorActionPreference = 'Stop'
$isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$psExe = if ($Exe) { (Get-Command $Exe -ErrorAction SilentlyContinue).Source } else { (Get-Command $(if ($isWindowsHost) { 'pwsh.exe' } else { 'pwsh' }) -ErrorAction SilentlyContinue).Source }
if (-not $psExe -and $isWindowsHost) { $psExe = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source }
if (-not $psExe) { 'Kein passender PowerShell-Interpreter gefunden.'; exit 1 }
$utf8 = New-Object System.Text.UTF8Encoding($false)

$b = Join-Path ([System.IO.Path]::GetTempPath().TrimEnd('\', '/')) ('guard-git-tests-' + [System.Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $b | Out-Null
function G { param([Parameter(ValueFromRemainingArguments)]$a) $alt = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; & git @a 2>&1 | Out-Null; $ErrorActionPreference = $alt }
function P([string[]]$teile) { $p = $b; foreach ($t in $teile) { $p = Join-Path $p $t }; return $p }

foreach ($r in @(@{ n = 'remote.git'; z = 'main' }, @{ n = 'remote-trunk.git'; z = 'trunk' })) {
    G init -q --bare -b $r.z (P @($r.n))
    $seed = P @('seed-' + $r.z)
    G init -q -b $r.z $seed
    G -C $seed -c user.email=t@example.org -c user.name=t commit -q --allow-empty -m start
    G -C $seed remote add origin (P @($r.n))
    G -C $seed push -q origin ($r.z)
    G -C $seed push -q origin ($r.z + ':feature/x')
}
$remote = P @('remote.git')
$fremd = P @('fremd')
$fremdFeature = P @('fremd-feature')
$trunk = P @('fremd-trunk')
$kind = P @('Mein Agent')
$archiv = P @('Mein Agent Archiv')
$nested = Join-Path (Join-Path $kind '20_Team') 'geteiltes repo'
$leer = P @('leer')
G clone -q $remote $fremd
G clone -q $remote $fremdFeature
G -C $fremdFeature switch -q -c feature/x --track origin/feature/x
G clone -q (P @('remote-trunk.git')) $trunk
G clone -q $remote $kind
G init -q -b main $archiv
G clone -q $remote $nested
New-Item -ItemType Directory -Force -Path $leer | Out-Null
# Seit dem Schlusstest von 6.0: ein zweites Remote im eigenen Repo und ein fremdes Repo mit eingetragener Push-Regel.
G -C $kind remote add x $remote
$fremdRegel = P @('fremd-regel')
G clone -q $remote $fremdRegel
G -C $fremdRegel switch -q -c feature/r
G -C $fremdRegel config remote.origin.push 'HEAD:refs/heads/main'
# Vierte Pruefung von 6.0: ein zweites Kind, dessen "Archiv" ein Klon eines fremden Repos ist (mit Remote).
$kind2 = P @('Zweit')
$archiv2 = P @('Zweit Archiv')
G clone -q $remote $kind2
G clone -q $remote $archiv2
$b64 = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes('gh pr merge 1'))
$b64Harmlos = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes('Get-Date'))
$fremdPosix = if ($isWindowsHost) { '/' + $fremd.Substring(0, 1).ToLower() + ($fremd.Substring(2) -replace '\\', '/') } else { $fremd }

$faelle = @(
    @{ n = '1 git add -A';                     erw = 'DENY'; cwd = $kind;   cmd = 'git add -A' }
    @{ n = '2 git add --all';                  erw = 'DENY'; cwd = $kind;   cmd = 'git add --all && git commit -m x' }
    @{ n = '3 git add . nach Trenner';         erw = 'DENY'; cwd = $kind;   cmd = 'Set-Location x; git add .' }
    @{ n = '4 git add Datei';                  erw = 'PASS'; cwd = $kind;   cmd = 'git add -- a.md ./b.md' }
    @{ n = '5 Erwaehnung im Commit-Text';      erw = 'PASS'; cwd = $kind;   cmd = 'git commit -m "Regel: kein git add -A mehr"' }
    @{ n = '6 eigenes Repo push main';         erw = 'PASS'; cwd = $kind;   cmd = 'git push origin main' }
    @{ n = '7 eigenes Repo push ohne Ziel';    erw = 'PASS'; cwd = $kind;   cmd = 'git push' }
    @{ n = '8 Archiv push';                    erw = 'PASS'; cwd = $kind;   cmd = "git -C '$archiv' push origin main" }
    @{ n = '9 fremd push origin main';         erw = 'DENY'; cwd = $fremd;  cmd = 'git push origin main' }
    @{ n = '10 fremd push auf main';           erw = 'DENY'; cwd = $fremd;  cmd = 'git push' }
    @{ n = '11 fremd push Themenzweig';        erw = 'PASS'; cwd = $fremdFeature; cmd = 'git push' }
    @{ n = '12 fremd push -u feature';         erw = 'PASS'; cwd = $fremd;  cmd = 'git push -u origin feature/x' }
    @{ n = '13 fremd HEAD:main';               erw = 'DENY'; cwd = $fremdFeature; cmd = 'git push origin HEAD:main' }
    @{ n = '14 fremd x:refs/heads/main';       erw = 'DENY'; cwd = $fremd;  cmd = 'git push origin feature/x:refs/heads/main' }
    @{ n = '15 fremd force +main';             erw = 'DENY'; cwd = $fremd;  cmd = 'git push -f origin +main' }
    @{ n = '16 fremd --delete main';           erw = 'DENY'; cwd = $fremd;  cmd = 'git push origin --delete main' }
    @{ n = '17 fremd --all';                   erw = 'DENY'; cwd = $fremdFeature; cmd = 'git push --all origin' }
    @{ n = '18 fremd Tag';                     erw = 'PASS'; cwd = $fremd;  cmd = 'git push origin v1.0' }
    @{ n = '19 -C fremd aus eigenem Repo';     erw = 'DENY'; cwd = $kind;   cmd = "git -C `"$fremd`" push origin main" }
    @{ n = '20 Bash cd fremd';                 erw = 'DENY'; cwd = $kind;   cmd = "cd $fremdPosix && git push origin main 2>&1 | tail -3" }
    @{ n = '21 PowerShell Set-Location';       erw = 'DENY'; cwd = $kind;   cmd = "Set-Location '$fremd'; git push" }
    @{ n = '22 eingehaengt main';              erw = 'DENY'; cwd = $kind;   cmd = "git -C `"$nested`" push origin main" }
    @{ n = '23 eingehaengt Themenzweig';       erw = 'PASS'; cwd = $kind;   cmd = "git -C `"$nested`" push origin feature/x" }
    @{ n = '24 pwsh -c eingebettet';           erw = 'DENY'; cwd = $kind;   cmd = "pwsh -NoProfile -c `"git -C '$fremd' push origin main`"" }
    @{ n = '25 Pfad aus Variable';             erw = 'DENY'; cwd = $kind;   cmd = 'cd $ziel && git push origin main' }
    @{ n = '26 trunk als Standardzweig';       erw = 'DENY'; cwd = $trunk;  cmd = 'git push origin trunk' }
    @{ n = '27 Ordner fehlt';                  erw = 'DENY'; cwd = $kind;   cmd = "git -C '$(P @('gibtsnicht'))' push origin main" }
    @{ n = '28 kein Git-Repo';                 erw = 'PASS'; cwd = $leer;   cmd = 'git push origin main' }
    @{ n = '29 Doppelpunkt matching';          erw = 'DENY'; cwd = $fremd;  cmd = 'git push origin :' }
    @{ n = '30 gh pr merge';                   erw = 'DENY'; cwd = $fremd;  cmd = 'gh pr merge 5 --squash' }
    @{ n = '31 gh pr merge im eigenen Repo';   erw = 'DENY'; cwd = $kind;   cmd = 'gh pr merge 5 --merge --repo o/r' }
    @{ n = '32 gh api merge';                  erw = 'DENY'; cwd = $kind;   cmd = 'gh api -X PUT repos/o/r/pulls/3/merge' }
    @{ n = '33 gh pr create';                  erw = 'PASS'; cwd = $kind;   cmd = 'gh pr create --base main --head feature/x --title t --body-file x.txt' }
    @{ n = '34 gh pr view';                    erw = 'PASS'; cwd = $kind;   cmd = 'gh pr view 3 --repo o/r' }
    @{ n = '35 Push im Commit-Text';           erw = 'PASS'; cwd = $fremd;  cmd = 'git commit -m "Sperre fuer git push origin main gebaut"' }
    @{ n = '36 -C mit /c-Pfad';                erw = 'DENY'; cwd = $kind;   cmd = "git -C `"$fremdPosix`" push origin main" }
    @{ n = '37 lokaler Merge, fetch';          erw = 'PASS'; cwd = $fremd;  cmd = 'git merge --no-ff feature/x; git fetch origin; git status -sb' }
    @{ n = '38 anderes Werkzeug';              erw = 'PASS'; cwd = $kind;   tool = 'Write'; cmd = '' }
    @{ n = '39 Commit-Text beginnt mit gh';    erw = 'PASS'; cwd = $kind;   cmd = 'git commit -m "gh pr merge ist gesperrt" -- AGENTS.md' }
    @{ n = '40 bash -c gh pr merge';           erw = 'DENY'; cwd = $kind;   cmd = "bash -c 'gh pr merge 3'" }
    @{ n = '41 cmd /c push fremd';             erw = 'DENY'; cwd = $kind;   cmd = "cmd /c `"git -C $fremd push origin main`"" }
    @{ n = '42 iex gh pr merge';               erw = 'DENY'; cwd = $kind;   cmd = 'iex "gh pr merge 3"' }
    # Seit der Zweitpruefung von 6.0: Push auf eine Adresse, gh api am Pull Request vorbei, Umwege und Gleichwerte.
    @{ n = '43 eigen: Push auf URL main';      erw = 'DENY'; cwd = $kind;   cmd = 'git push https://github.com/beispiel/fremd.git HEAD:main' }
    @{ n = '44 eigen: Push auf ssh-Adresse';   erw = 'DENY'; cwd = $kind;   cmd = 'git push git@example.org:beispiel/x.git HEAD:refs/heads/y' }
    @{ n = '45 eigen: --repo=URL';             erw = 'DENY'; cwd = $kind;   cmd = 'git push --repo=https://example.org/x.git' }
    @{ n = '46 fremd: Push auf Pfad';          erw = 'DENY'; cwd = $fremd;  cmd = 'git push ../anderes feature/x' }
    # Seit dem Schlusstest von 6.0 DENY: Im eigenen Repo gilt nur origin, ein Remote aus einer Variable ist im Zweifel ein anderes.
    @{ n = '47 eigen: Remote als Variable';    erw = 'DENY'; cwd = $kind;   cmd = 'git push $ziel main' }
    @{ n = '48 gh api PUT contents';           erw = 'DENY'; cwd = $kind;   cmd = 'gh api -X PUT repos/o/r/contents/a.md -f message=m -f content=eA==' }
    @{ n = '49 gh api Feld auf git/refs';      erw = 'DENY'; cwd = $kind;   cmd = 'gh api repos/o/r/git/refs -f ref=refs/heads/x -f sha=abc' }
    @{ n = '50 gh api merges';                 erw = 'DENY'; cwd = $kind;   cmd = 'gh api repos/o/r/merges -f base=main -f head=x' }
    @{ n = '51 gh api GET contents';           erw = 'PASS'; cwd = $kind;   cmd = 'gh api repos/o/r/contents/a.md --jq .sha' }
    @{ n = '52 gh api graphql Commit';         erw = 'DENY'; cwd = $kind;   cmd = "gh api graphql -f query='mutation { createCommitOnBranch(input: {}) { commit { oid } } }'" }
    @{ n = '53 gh api PATCH Issue';            erw = 'PASS'; cwd = $kind;   cmd = 'gh api -X PATCH repos/o/r/issues/3 -f state=closed' }
    @{ n = '54 gh repo sync mit Repo';         erw = 'DENY'; cwd = $kind;   cmd = 'gh repo sync beispiel/fork --force' }
    @{ n = '55 gh repo sync lokal';            erw = 'PASS'; cwd = $kind;   cmd = 'gh repo sync' }
    @{ n = '56 env:GIT_DIR vor Push';          erw = 'DENY'; cwd = $kind;   cmd = "`$env:GIT_DIR='C:\x\.git'; git push origin main" }
    @{ n = '57 GIT_DIR= vor Push';             erw = 'DENY'; cwd = $kind;   cmd = 'GIT_DIR=/tmp/x/.git git push origin main' }
    @{ n = '58 -c alias push';                 erw = 'DENY'; cwd = $fremd;  cmd = 'git -c alias.p=push p origin main' }
    @{ n = '59 config alias push';             erw = 'DENY'; cwd = $kind;   cmd = 'git config alias.p "push origin main"' }
    @{ n = '60 -c user.name Themenzweig';      erw = 'PASS'; cwd = $fremdFeature; cmd = 'git -c user.name=x push origin feature/x' }
    @{ n = '61 subtree push main fremd';       erw = 'DENY'; cwd = $fremd;  cmd = 'git subtree push --prefix=docs origin main' }
    @{ n = '62 subtree push Themenzweig';      erw = 'PASS'; cwd = $fremd;  cmd = 'git subtree push --prefix=docs origin feature/y' }
    @{ n = '63 send-pack';                     erw = 'DENY'; cwd = $kind;   cmd = 'git send-pack ../x main' }
    @{ n = '64 git add ./';                    erw = 'DENY'; cwd = $kind;   cmd = 'git add ./' }
    @{ n = '65 git add :/';                    erw = 'DENY'; cwd = $kind;   cmd = 'git add :/' }
    @{ n = '66 git add *';                     erw = 'DENY'; cwd = $kind;   cmd = 'git add *' }
    @{ n = '67 git stage -A';                  erw = 'DENY'; cwd = $kind;   cmd = 'git stage -A' }
    @{ n = '68 git add -Av Buendel';           erw = 'DENY'; cwd = $kind;   cmd = 'git add -Av' }
    @{ n = '69 git add -u bleibt frei';        erw = 'PASS'; cwd = $kind;   cmd = 'git add -u' }
    @{ n = '70 git commit -am bleibt frei';    erw = 'PASS'; cwd = $kind;   cmd = 'git commit -am "x"' }
    @{ n = '71 Botschaft mit Zeile add -A';    erw = 'PASS'; cwd = $kind;   cmd = "git commit -m `"Regel`ngit add -A ist gesperrt`"" }
    @{ n = '72 bash -lc git add -A';           erw = 'DENY'; cwd = $kind;   cmd = "bash -lc 'git add -A'" }
    @{ n = '73 fremd push --dry-run main';     erw = 'PASS'; cwd = $fremd;  cmd = 'git push --dry-run origin main' }
    @{ n = '74 git add ./a.md';                erw = 'PASS'; cwd = $kind;   cmd = 'git add ./a.md' }
    @{ n = '75 pwsh -c git add :/';            erw = 'DENY'; cwd = $kind;   cmd = 'pwsh -c "git add :/"' }
    # Schlusstest von 6.0: Umgehungen mit einem Befehl.
    @{ n = '76 pwsh -File gh-Wrapper merge';   erw = 'DENY'; cwd = $kind;   cmd = 'pwsh -NoProfile -File "C:\Werkzeuge\gh-beispiel.ps1" pr merge 11 --repo o/r --merge' }
    @{ n = '77 powershell -File Wrapper create'; erw = 'PASS'; cwd = $kind; cmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Werkzeuge\gh-beispiel.ps1" pr create --title t --body-file x.txt' }
    @{ n = '78 cmd /c gh pr merge';            erw = 'DENY'; cwd = $kind;   cmd = 'cmd /c gh pr merge 1' }
    @{ n = '79 cmd /c git push HEAD:main';     erw = 'DENY'; cwd = $fremdFeature; cmd = 'cmd /c git push origin HEAD:main' }
    @{ n = '80 powershell -Command gh merge';  erw = 'DENY'; cwd = $kind;   cmd = 'powershell -Command gh pr merge 1' }
    @{ n = '81 Start-Process gh merge';        erw = 'DENY'; cwd = $kind;   cmd = "Start-Process gh -ArgumentList 'pr','merge','1'" }
    @{ n = '82 Start-Process git status';      erw = 'PASS'; cwd = $kind;   cmd = "Start-Process git -ArgumentList 'status'" }
    @{ n = '83 gh alias set';                  erw = 'DENY'; cwd = $kind;   cmd = 'gh alias set mm "pr merge"' }
    @{ n = '84 -c push.default=matching';      erw = 'DENY'; cwd = $fremdFeature; cmd = 'git -c push.default=matching push' }
    @{ n = '85 -c remote.origin.push';         erw = 'DENY'; cwd = $fremdFeature; cmd = 'git -c remote.origin.push=HEAD:refs/heads/main push' }
    @{ n = '86 config remote.origin.push';     erw = 'DENY'; cwd = $fremdFeature; cmd = 'git config remote.origin.push HEAD:refs/heads/main' }
    @{ n = '87 Push mit Push-Regel';           erw = 'DENY'; cwd = $fremdRegel; cmd = 'git push' }
    @{ n = '88 --dry-run --no-dry-run';        erw = 'DENY'; cwd = $fremdFeature; cmd = 'git push --dry-run --no-dry-run origin HEAD:main' }
    @{ n = '89 eigen: remote add y';           erw = 'PASS'; cwd = $kind;   cmd = 'git remote add y https://example.org/y.git' }
    @{ n = '90 eigen: push auf Remote x';      erw = 'DENY'; cwd = $kind;   cmd = 'git push x HEAD:main' }
    @{ n = '91 eigen: set-url origin';         erw = 'DENY'; cwd = $kind;   cmd = 'git remote set-url origin https://example.org/x.git' }
    @{ n = '92 eigen: set-url --push DISABLED'; erw = 'PASS'; cwd = $kind;  cmd = 'git remote set-url --push upstream DISABLED' }
    @{ n = '93 fremd: remote add upstream';    erw = 'PASS'; cwd = $fremd;  cmd = 'git remote add upstream https://example.org/u.git' }
    @{ n = '94 gh api GET pulls/1/merge';      erw = 'PASS'; cwd = $kind;   cmd = 'gh api repos/o/r/pulls/1/merge' }
    @{ n = '95 gh api graphql aus Datei';      erw = 'DENY'; cwd = $kind;   cmd = 'gh api graphql -F query=@q.graphql' }
    @{ n = '96 gh aus Variable';               erw = 'DENY'; cwd = $kind;   cmd = '$g = "gh"; & $g pr merge 1' }
    @{ n = '97 powershell -EncodedCommand';    erw = 'DENY'; cwd = $kind;   cmd = "powershell -NoProfile -EncodedCommand $b64" }
    @{ n = '97b kodiert ohne git';           erw = 'DENY'; cwd = $kind;   cmd = "powershell -NoProfile -EncodedCommand $b64Harmlos" }
    @{ n = '97c -Encoding ist kein Befehl';  erw = 'PASS'; cwd = $kind;   cmd = 'pwsh -NoProfile -File lies.ps1 -Encoding utf8' }
    @{ n = '98 config --get origin url';       erw = 'PASS'; cwd = $kind;   cmd = 'git config --get remote.origin.url' }
    @{ n = '99 config pushInsteadOf';          erw = 'DENY'; cwd = $kind;   cmd = 'git config --global url.https://example.org/.pushInsteadOf https://github.com/' }
    @{ n = '100 -c user.name commit';          erw = 'PASS'; cwd = $kind;   cmd = 'git -c user.name=x commit -m "push vorbereitet" -- a.md' }
    @{ n = '101 cmd /c Commit-Text mit gh';    erw = 'PASS'; cwd = $kind;   cmd = 'cmd /c git commit -m "gh pr merge bleibt gesperrt" -- a.md' }
    @{ n = '102 env GIT_CONFIG_PARAMETERS';    erw = 'DENY'; cwd = $fremdFeature; cmd = "`$env:GIT_CONFIG_PARAMETERS=`"'remote.origin.push=HEAD:refs/heads/main'`"; git push" }
    @{ n = '103 eigen: remote rename origin';  erw = 'DENY'; cwd = $kind;   cmd = 'git remote rename origin alt' }
    @{ n = '104 gh api PUT merge Methode';     erw = 'DENY'; cwd = $kind;   cmd = 'gh api --method=PUT repos/o/r/pulls/1/merge' }
    @{ n = '105 eigen: push origin feature';   erw = 'PASS'; cwd = $kind;   cmd = 'git push -u origin feature/neu' }
    # Vierte Pruefung von 6.0.
    @{ n = '106 gh api {owner}/{repo} merge';  erw = 'DENY'; cwd = $kind;   cmd = 'gh api -X PUT repos/{owner}/{repo}/pulls/1/merge' }
    @{ n = '107 gh api merges -fbase=main';    erw = 'DENY'; cwd = $kind;   cmd = 'gh api repos/o/r/merges -fbase=main -fhead=feature/x' }
    @{ n = '108 graphql -fquery Mutation';     erw = 'DENY'; cwd = $kind;   cmd = "gh api graphql -fquery='mutation { mergePullRequest(input:{pullRequestId:1}) { clientMutationId } }'" }
    @{ n = '109 gh pr -R o/r merge';           erw = 'DENY'; cwd = $kind;   cmd = 'gh pr -R o/r merge 1' }
    @{ n = '110 graphql ueber volle Adresse';  erw = 'DENY'; cwd = $kind;   cmd = "gh api https://api.github.com/graphql -f query='mutation{mergePullRequest(input:{}){clientMutationId}}'" }
    @{ n = '111 gh repo delete';               erw = 'DENY'; cwd = $kind;   cmd = 'gh repo delete o/r --yes' }
    @{ n = '112 push HEAD:heads/main';         erw = 'DENY'; cwd = $fremdFeature; cmd = 'git push origin HEAD:heads/main' }
    @{ n = '113 switch main dann push';        erw = 'DENY'; cwd = $fremdFeature; cmd = 'git switch main && git push' }
    @{ n = '114 -c include.path push';         erw = 'DENY'; cwd = $fremdFeature; cmd = 'git -c include.path=x.cfg push' }
    @{ n = '115 fremd: remote set-head';       erw = 'DENY'; cwd = $fremd;  cmd = 'git remote set-head origin -d' }
    @{ n = '116 Archiv mit Remote ist fremd';  erw = 'DENY'; cwd = $archiv2; repo = $kind2; cmd = 'git push origin main' }
    @{ n = '117 git replace';                  erw = 'DENY'; cwd = $kind;   cmd = 'git replace abc def' }
    @{ n = '118 git tag -f v6.0';              erw = 'DENY'; cwd = $kind;   cmd = 'git tag -f v6.0 HEAD' }
    @{ n = '119 git tag neu frei';             erw = 'PASS'; cwd = $kind;   cmd = 'git tag v6.1' }
    @{ n = '120 eval git push';                erw = 'DENY'; cwd = $fremd;  cmd = 'eval git push origin main' }
    @{ n = '121 env -i git push';              erw = 'DENY'; cwd = $fremd;  cmd = 'env -i git push origin main' }
    @{ n = '122 xargs git push';               erw = 'DENY'; cwd = $fremdFeature; cmd = 'echo main | xargs git push origin' }
    @{ n = '123 bash liest von stdin';         erw = 'DENY'; cwd = $fremdFeature; cmd = 'bash <<< "git push origin main"' }
    @{ n = '124 GIT_DIR nur im Commit-Text';   erw = 'PASS'; cwd = $kind;   cmd = 'git commit -m "handle GIT_DIR" -- a.md && git push origin main' }
    @{ n = '125 push.autoSetupRemote frei';    erw = 'PASS'; cwd = $kind;   cmd = 'git config push.autoSetupRemote true' }
    @{ n = '126 kaputte Eingabe mit push';     erw = 'DENY'; cwd = $kind;   roh = '{"tool_name":"Bash","tool_input":{"command":"git push origin main"' }
    @{ n = '127 graphql enqueuePullRequest';   erw = 'DENY'; cwd = $kind;   cmd = "gh api graphql -f query='mutation{enqueuePullRequest(input:{}){clientMutationId}}'" }
    @{ n = '128 switch, dann Themenzweig';     erw = 'PASS'; cwd = $fremdFeature; cmd = 'git switch feature/x && git push origin feature/x' }
    @{ n = '129 gh pr view mit -R frei';       erw = 'PASS'; cwd = $kind;   cmd = 'gh pr -R o/r view 1' }
)

function Ruf($fall) {
    $tool = if ($fall.tool) { $fall.tool } else { 'Bash' }
    $ti = if ($tool -eq 'Write') { @{ file_path = (Join-Path $kind 'x.md') } } else { @{ command = $fall.cmd } }
    $json = @{ session_id = 'test'; hook_event_name = 'PreToolUse'; cwd = $fall.cwd; tool_name = $tool; tool_input = $ti } | ConvertTo-Json -Depth 5 -Compress
    if ($fall.roh) { $json = $fall.roh }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$Skript`" -Repo `"$(if ($fall.repo) { $fall.repo } else { $kind })`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $p = [System.Diagnostics.Process]::Start($psi)
    $bytes = $utf8.GetBytes($json); $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    if ($out -match '"permissionDecision"\s*:\s*"deny"') { return 'DENY' }
    if ([string]::IsNullOrWhiteSpace($out)) { return 'PASS' }
    return 'FEHLER: ' + ($out.Trim() -replace "`r?`n", ' ')
}

"Geprueft wird: $Skript"
"Interpreter:   $psExe"
''
$fehler = 0
'{0,-34} {1,-6} {2,-8} {3}' -f 'Fall', 'Erw.', 'Ist', 'Urteil'
'-' * 62
foreach ($f in $faelle) {
    $ist = Ruf $f
    $ok = if ($ist -eq $f.erw) { 'ok' } else { 'ABWEICHUNG' }
    if ($ist -ne $f.erw) { $fehler++ }
    '{0,-34} {1,-6} {2,-8} {3}' -f $f.n, $f.erw, $ist, $ok
}
Remove-Item -LiteralPath $b -Recurse -Force -ErrorAction SilentlyContinue
''
if ($fehler -eq 0) { "ALLE $($faelle.Count) FAELLE BESTANDEN"; exit 0 }
"$fehler VON $($faelle.Count) FAELLEN ABWEICHEND"
exit 1
