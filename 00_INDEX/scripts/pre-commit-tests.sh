#!/bin/sh
# Regressionsreihe fuer 00_INDEX/githooks/pre-commit (seit 6.7), in einem Wegwerf-Repo im Temp-Ordner. Exit 0 = alles gruen.
# Pflicht vor und nach jeder Aenderung am Hook.
# Aufruf: sh 00_INDEX/scripts/pre-commit-tests.sh
# Die Testschluessel sind erfunden und werden hier aus Stuecken gebaut, damit diese Datei selbst nie anschlaegt.
hook=$(cd "$(dirname "$0")/../githooks" && pwd)
t=$(mktemp -d) || exit 1
cd "$t" || exit 1
git init -q . && git config user.name Test && git config user.email test@example.com && git config core.autocrlf false && git config core.hooksPath "$hook"
gut=0; schlecht=0
z20=abcdefghij0123456789; z35=${z20}ABCDEFGHIJ01234; z33=${z20}ABCDEFGHIJ012; z40=${z20}${z20}
echo start > start.txt; git add start.txt; git commit -qm start >/dev/null 2>&1
pruefe() { # name, erwartet (ja = Commit geht durch), danach steht der Index bereit
    if git commit -qm test >/dev/null 2>&1; then ist=ja; else ist=nein; fi
    if [ "$ist" = "$2" ]; then gut=$((gut+1)); else schlecht=$((schlecht+1)); echo "FAIL [$1] erwartet $2, ist $ist"; fi
    git reset -q --hard HEAD >/dev/null 2>&1
}
neu() { printf '%s\n' "$2" > "$1"; git add "$1"; }
neu a.txt "harmloser Text"; pruefe "harmlos" ja
neu a.json "\"client_secret\": \"GOCSPX""-$z20\""; pruefe "Google Client-Geheimnis" nein
neu a.ps1 "key=AIz""a$z35"; pruefe "Google API-Schluessel" nein
neu a.json "\"refresh_token\": \"1/""/0$z35\""; pruefe "Google Refresh-Token" nein
neu a.txt "123456789"":AA$z33"; pruefe "Telegram-Bot-Token" nein
neu a.txt "sk-""ant-$z40"; pruefe "Anthropic-Schluessel" nein
neu a.txt "ghp""_$z20""ABCDEFGHIJ012345"; pruefe "GitHub-Token" nein
neu a.md "Das Muster GOCSPX- steht nur in der Doku, 1//0 auch, Uhrzeit 12345678:AA"; pruefe "Doku ueber Muster" ja
i=0; while [ $i -lt 30 ]; do echo "Zeile $i"; i=$((i+1)); done > alt.txt; git add alt.txt; git commit -qm alt >/dev/null 2>&1
git mv alt.txt neu.txt; echo "123456789"":AA$z33" >> neu.txt; git add neu.txt; pruefe "Schluessel in umbenannter Datei" nein
printf '# T\n' > k.md; i=0; while [ $i -lt 30 ]; do echo "Zeile $i"; i=$((i+1)); done >> k.md; git add k.md; git commit -qm k >/dev/null 2>&1
git mv k.md k2.md; printf '%s\n' "<<<<<<""< HEAD" >> k2.md; git add k2.md; pruefe "Konfliktmarker in umbenannter Datei" nein
# Bytes, die kein UTF-8 sind (Latin-1), vor dem Schluessel: Unter macOS brach die Pruefung dort ab.
{ printf 'M\374ller\n'; printf '%s\n' "123456789"":AA$z33"; } > l.txt; git add l.txt; pruefe "Schluessel hinter Latin-1" nein
# Feste Grenze des Grundkontexts (seit 7.0): 200 Byte erlaubt, gezaehlt ueber alle Dateien, die jede Session laedt.
viel() { i=0; while [ $i -lt "$2" ]; do printf 'abcdefghi\n'; i=$((i+1)); done > "$1"; git add "$1"; }
mkdir -p 00_INDEX 01_Basiskontext 10_System
CLAUDECODE=1; export CLAUDECODE
# Update auf 7.0 in einem System, das schon ueber der Zahl ab Werk liegt: Der Besitzer waehlt die Startzahl, die Datei ist neu.
viel AGENTS.md 30; git commit -qm alt >/dev/null 2>&1
viel AGENTS.md 29; neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=319"; pruefe "Update setzt die Startzahl ueber dem heutigen Stand" ja
viel AGENTS.md 31; pruefe "danach waechst der Kontext bis zur Startzahl" ja
viel AGENTS.md 32; pruefe "danach nicht darueber hinaus" nein
neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=200"; viel AGENTS.md 10; viel "01_Basiskontext/Meine Stimme.md" 9; git commit -qm gk >/dev/null 2>&1
viel AGENTS.md 11; pruefe "Grundkontext genau an der Grenze" ja
viel AGENTS.md 12; pruefe "Grundkontext ueber der Grenze, Claude-Session" nein
viel "01_Basiskontext/Meine Stimme.md" 12; pruefe "ueber der Grenze durch eine Datei mit Leerzeichen" nein
viel 01_Basiskontext/README.md 40; pruefe "README im Basiskontext zaehlt nicht" ja
viel 10_System/Modul.md 90; pruefe "Datei ausserhalb des Grundkontexts zaehlt nicht" ja
viel AGENTS.md 30; neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=500"; pruefe "Claude hebt die Grenze im selben Commit" nein
neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=500"; pruefe "Claude hebt die Grenze in einem eigenen Commit" nein
neu 00_INDEX/grundkontext-grenze.txt "# ohne Zahl"; pruefe "Claude entfernt die Zahl" nein
git rm -q 00_INDEX/grundkontext-grenze.txt; pruefe "Claude loescht die Datei" nein
git mv 00_INDEX/grundkontext-grenze.txt 00_INDEX/alt.txt; pruefe "Claude benennt die Datei um" nein
printf '# neuer Kommentar\ngrenze_byte=200\n' > 00_INDEX/grundkontext-grenze.txt; git add 00_INDEX/grundkontext-grenze.txt; pruefe "Claude aendert nur den Kommentar" ja
neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=195"; pruefe "Claude senkt die Grenze" ja
neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=200"; CLAUDECODE= git commit -qm gk1 >/dev/null 2>&1
CLAUDECODE=; viel AGENTS.md 30; neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=500"; pruefe "der Besitzer hebt die Grenze" ja
CLAUDECODE=1; viel AGENTS.md 31; pruefe "danach darf Claude wieder wachsen" ja
neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=200"; git commit -qm gk2 >/dev/null 2>&1
CLAUDECODE=; viel AGENTS.md 30; neu 00_INDEX/grundkontext-grenze.txt "grenze_byte=200"; pruefe "ausserhalb von Claude nur ein Hinweis" ja
viel AGENTS.md 60; git commit -qm gross >/dev/null 2>&1; CLAUDECODE=1
viel AGENTS.md 50; pruefe "ueber der Grenze, aber kleiner als vorher" ja
unset CLAUDECODE
cd / && rm -rf "$t"
echo "pre-commit: $gut bestanden, $schlecht durchgefallen"
[ $schlecht -eq 0 ]
