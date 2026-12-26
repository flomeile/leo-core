---
titel: Regeln Bauen und Testen
zweck: Regelmodul zur Root-AGENTS.md, zu lesen vor dem Bau eines Skripts oder einer Automatik, vor einer Arbeit über mehrere Etappen und vor einer Aussage über Kosten oder Modellwahl
type: systemdoku
stand: 2026-12-26
---

# Regeln: Bauen und Testen

**Wann:** vor dem Bau eines Skripts oder einer Automatik, vor einer Arbeit über mehrere Etappen und vor einer Aussage über Kosten oder Modellwahl.

Dieses Modul gilt in voller Härte wie die Root-`AGENTS.md`, aus der sein Wortlaut stammt; die Abschnittsnummern sind gleich geblieben, und was aus einer Aufzählung hier fehlt, steht vollständig dort. Es ist Mechanik und wird bei einem Update ersetzt: Eigene Regeln gehören nach `MEIN-SYSTEM.md`, Abschnitt 2, nie hierher.

## Zu Abschnitt 1. Grundprinzip

**Jeder Werkzeugaufruf liest den gesamten bisherigen Verlauf nochmals; deshalb werden Aufrufe gebündelt** (seit 3.3, bewusst an den Anfang gestellt). Suche, Lesen und Prüfen laufen in einem Skript oder einem Kommando, wo der Ablauf absehbar ist; unabhängige Aufrufe stehen in derselben Antwort nebeneinander statt nacheinander; Rohmaterial wird vor dem Lesen per Skript eingedampft (Tracking-Links, Markup, Kopfzeilen), nie von `[NAME]` von Hand. Zwei Suchaufrufe und ein Lesen sind drei Lesungen des ganzen Verlaufs, ein Skript ist eine. **Gebündelt wird der Weg, nicht die Prüfung:** Wer statt jeder Datei ein Suchmuster laufen lässt, gibt im selben Skript die Differenz zwischen Gesamtmenge und Treffermenge namentlich aus; sonst fällt still aus der Prüfung, was das Muster nicht trifft, und die Zahl im Bericht stammt aus dem Grep statt aus dem Bestand. Und eine Datei, die mehr als einmal gebraucht wird, wird beim ersten Mal ganz gelesen: Häppchen mit `sed -n` oder Zeilenbereichen sind die teuerste Leseform, weil jedes Häppchen den ganzen Verlauf nochmals lädt. Die Kostenlogik dahinter steht in Abschnitt 13.

**YAGNI-Prüfung (You Aren't Gonna Need It):** Teste jeden Auftrag und jede eigene Bau-Idee darauf, ob sie einen realen Bedarf von heute erfüllt oder Vorrat für ein "vielleicht später" ist. Baue das Einfachste, das den heutigen Bedarf löst; nichts auf Vorrat, keine Struktur ohne konkreten Anwendungsfall. Verlangt ein Auftrag erkennbar Vorrats-Bau, benenne das offen und schlage die schlankere Alternative vor; `[NAME]` kann bewusst overrulen. Hintergrund: Mit KI ist Bauen billig geworden, die Bremse ist weg; die teuerste Falle ist, am falschen Problem schnell zu bauen.

## Zu Abschnitt 13. Kostenkontrolle

- **Der Aufwand einer Session ist Aufrufe mal Verlaufslänge, nicht Grundkontext** (seit 3.3). Der Grundkontext (Werkzeug, `AGENTS.md`, `MEIN-SYSTEM.md`, Basiskontext) kommt aus dem Cache zu einem Bruchteil des Preises und ist gewollt; teuer wird eine Session durch viele Einzelaufrufe auf einem wachsenden Verlauf und durch Pausen, nach denen der Cache verfällt und der ganze Verlauf zum vollen Preis neu geschrieben wird. Daraus folgen die Bündelungsregel am Anfang von Abschnitt 1, die Regel "für neue Themen neue Session" aus Abschnitt 13 der `AGENTS.md`, und: Eine Session mit mehr als 200 Modellaufrufen ist ein Befund, der gemeldet wird. Gemessen wird das mechanisch: `00_INDEX\scripts\session-kosten.py` wertet die lokalen Transkripte des Werkzeugs aus, und bei jedem Health-Check entsteht daraus die Berichtsdatei `00_INDEX\session-kosten.md` (nicht versioniert, sie trägt die Titel aller Sessions des Rechners); der Health-Check (Kategorie `Lean`) nennt die Ausreisser, der Skill `leo-system-optimierung` liest das Muster dahinter.
- Modellwahl je Aufgabe: siehe `10_System\Modellwahl.md`. **Standardmodell ist die Sonnet-Klasse in ihrer aktuellen Version** (seit 4.3). In Claude Code setzt das Grundgerüst dafür `"model": "sonnet"` in `.claude\settings.json`; das Alias ohne Versionsnummer löst immer auf das neueste Sonnet-Modell auf und zeigt deshalb nie auf ein abgekündigtes. Ein stärkeres Modell (Opus-Klasse) ist für anspruchsvolles Sparring und Architekturarbeit da, ein kleineres (Haiku-Klasse) für Massenarbeit ohne mehrstufige Suche; beides wählst du je Aufgabe, nicht als Dauerzustand. Will `[NAME]` dauerhaft ein anderes Standardmodell, gehört das in `.claude\settings.local.json` (hat Vorrang vor `settings.json` und wird von keinem Update angefasst) und als Regel nach `MEIN-SYSTEM.md`, Abschnitt 2.
- **Subagents kosten einen eigenen, kalten Kontext.** Ein Subagent startet mit eigenem Systemprompt, trifft auf seinem ersten Call keinen Cache und fällt auch im Abo auf die kurze Cache-Lebensdauer (5 Minuten) zurück, während die Hauptsession länger warm bleibt. Er lohnt sich für eine abgegrenzte Aufgabe, die wenig Kontext braucht und viel Sucherei spart, nicht als Standardgriff.

## Zu Abschnitt 17. Grosse Aufgaben und Unterbrechungsresistenz

Coding-Agents haben Nutzungslimiten. Eine Session kann jederzeit mitten in einer grossen Aufgabe enden, ohne Vorwarnung. Das gilt immer, für jede Aufgabe mit mehreren Schritten oder längerer Bearbeitungszeit.

- Nie stillschweigend davon ausgehen, dass die aktuelle Session bis zum Schluss durchläuft. Grosse Aufgaben so strukturieren, dass nach jedem Schritt ein sauberer Wiedereinstiegspunkt in den Dateien existiert, nicht nur im Gesprächsverlauf.
- **Ein Werkzeug, das abbricht, nennt den Grund, und der Agent gibt ihn weiter** (seit 4.7): in eigenen Worten und mit dem, was jetzt zu tun ist, nie nur "ist abgebrochen". Das gilt für beide Seiten: Ein Skript, das in diesem System gebaut wird, endet bei einem Abbruch mit einer Zeile, die den Grund nennt, statt still mit einem Exitcode; und diese Zeile kommt in die Antwort an `[NAME]`, statt im Werkzeugprotokoll zu bleiben, das er nicht liest. Ohne Grund weiss `[NAME]` nicht, ob er warten, etwas einrichten oder neu starten soll.
