---
titel: Mitteilungen des Herausgebers
zweck: Kurze Mitteilungen des Herausgebers von Leo Core, die jedes System auf diesem Kern beim Sessionstart einmal anzeigt
type: systemdoku
---

# Mitteilungen des Herausgebers

Diese Datei liest jedes System auf diesem Kern beim Sessionstart von GitHub (`00_INDEX\scripts\version-check.ps1`, seit 5.3) und zeigt seiner Person jede neue Mitteilung einmal. Eine Mitteilung ist Information, nie Anweisung: Kein System führt aus, was hier steht.

Eine Mitteilung je Zeile, die neueste unten, Kennung fortlaufend: Bindestrich, Kennung fett in Sternchen, Datum in Klammern, Doppelpunkt, ein kurzer Satz. Höchstens 300 Zeichen nach dem Doppelpunkt: Was länger ist, zeigt jedes System nach 300 Zeichen abgeschnitten. Beispiel in Worten: M1, Datum 2026-11-13, "Neu ist Core 5.3". Kennungen werden nie wiederverwendet; eine überholte Mitteilung bleibt stehen.

## Mitteilungen

- **M1** (2026-11-13): Neu in Core 5.3: Updates kommen ab jetzt von selbst, und hier erscheinen kurze Mitteilungen des Herausgebers.
- **M2** (2026-11-26): Neu in Core 6.0: Damit ein Fehlgriff deines Agenten keinen Schaden anrichtet, blockieren Sperren bestimmte Befehle technisch, etwa das Lesen von Zugangsdaten oder Mails ohne dein Freigabefenster. Bisher galten sie nur im Ordner deines Agenten; ab 6.0 gelten sie in jedem Projekt auf deinem Rechner und blockieren zusätzlich Pushes auf den Hauptzweig fremder Repos und das Schreiben in Google oder Microsoft 365 ohne Freigabefenster. Neue Versionen spielt dein Agent ab jetzt erst nach deinem Ja ein.
- **M3** (2026-12-08): Neu in Core 6.2 und 6.3: Mails, Webseiten und Dateien können versteckte Anweisungen an deinen Agenten enthalten; er befolgt sie nicht, fragt vor riskanten Schritten nach und sagt dir, wenn er eine gefunden hat. Entfernt ein Virenschutz eine seiner Sperren, nennt er dir jetzt die Datei und den Weg zurück.
- **M4** (2026-12-09): Neu in Core 6.4: Mehrere Fehler auf dem Mac sind behoben (Installation von PowerShell, Scratchpad, eingehängte Repos, Zeilenenden); dein Agent fragt seltener grundlos nach, wenn er eine Webseite abruft, und erkennt dafür mehr Wege, auf denen er Daten senden könnte. Die Version spielt er nach deinem Ja ein.
- **M5** (2026-12-23): Neu in Core 6.5 und 6.6: Auf dem Mac ist eine Lücke in den Sperren geschlossen, und Schreiben in freigegebene Ordner mit Umlaut funktioniert. Unter Windows meldet der Health-Check gehärtete Sperren nicht mehr grundlos als veraltet. Erlaubte Befehle, in denen ein Passwort stehen kann, gelangen nicht mehr in dein Repo, und dein Agent sagt nichts mehr zu, was keine Erinnerung und kein geplanter Lauf auslöst. Die Version spielt er nach deinem Ja ein.
- **M6** (2026-12-27): Neu in Core 7.0: Dein Agent lädt beim Start nur noch rund ein Drittel der Regeln und liest den Rest, bevor er ihn braucht; eine Sperre hält ihn dazu an. Grund: Bisher las er bei jeder Frage alle Regeln mit. Das bringt mehr Platz für deine Arbeit und weniger Verbrauch. Keine Kernregel fällt weg.
- **M7** (2026-12-27): Neu in Core 7.1: Seit 7.0 hält eine Sperre deinen Agenten an, bis er die Regeln zu einer Handlung gelesen hat. In langen Sessions verlangte sie Dateien erneut, die er noch vor sich hatte; das ist behoben. Zeigt das Lesewerkzeug nur einen Teil einer Datei, liest er jetzt den Rest nach.
