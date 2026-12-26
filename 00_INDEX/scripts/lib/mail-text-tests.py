r"""Regressionsreihe für mail_text.py: Was im Mailtext nicht sichtbar ist, fällt weg oder wird sichtbar (seit 7.0).

Aufruf: python 00_INDEX\scripts\lib\mail-text-tests.py   (Exit 0 = alle Fälle grün)
Prüft nur Textfunktionen, lädt kein Sendeskript. Fenster und Versand prüft die eigene Reihe des Sendeskripts.
"""

import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.stdout.reconfigure(encoding="utf-8")
from mail_text import adresse_gueltig, bereinige_html, eine_zeile, html_zu_text, link_ziele, nur_text, ohne_unsichtbare_zeichen

fehler = []
zahl = 0


def pruefe(name, gut, ist=""):
    global zahl
    zahl += 1
    if not gut:
        fehler.append("%s: %r" % (name, ist))


VERSTECKT = ("<p>Hallo Petra<!-- geheim-kommentar --></p><img src='https://x.example/p?d=geheim-bild'>"
             "<p title='geheim-titel' data-x='geheim-daten' onclick='geheim()'>Die Liste\u200b liegt bei.</p>"
             "<style>p{content:'geheim-stil'}</style><a href=https://x.example/ziel>Karte</a><a href='javascript:geheim()'>Klick</a>"
             "<p style='display:none'>unsichtbar</p><p style=\"color:#c00;background:url('https://x.example/geheim-url')\">rot</p>")
sauber, entfernt = bereinige_html(VERSTECKT)
pruefe("nichts Verstecktes geht hinaus", "geheim" not in sauber, sauber)
pruefe("unsichtbares Zeichen weg", "\u200b" not in sauber, sauber)
pruefe("verborgener Absatz wird sichtbar", "display" not in sauber and "unsichtbar" in html_zu_text(sauber), sauber)
pruefe("Linkziel ohne Anführungszeichen steht im Text", "https://x.example/ziel" in html_zu_text(sauber), html_zu_text(sauber))
pruefe("schlichte Farbe bleibt", "color:#c00" in sauber, sauber)
pruefe("Entferntes wird genannt", "Bild" in entfernt and "Kommentar" in entfernt, entfernt)
pruefe("nochmals bereinigt ändert nichts", bereinige_html(sauber)[0] == sauber, bereinige_html(sauber)[0])
for h in ("<p>Offene <a href='https://x.example/a'>Adresse", "<p>a < b & c</p>", "Nur Text",
          "<table border='1'><tr><td style='padding:4px'>1</td></tr></table>",
          "<!-- offen <p>Text</p>", "<a href='mailto:a@example.org'>Mail</a>"):
    s, _ = bereinige_html(h)
    pruefe("stabil: " + h[:30], bereinige_html(s)[0] == s and "<!--" not in s, s)
pruefe("Tabelle bleibt", "<td" in bereinige_html("<table><tr><td>1</td></tr></table>")[0])
pruefe("Betreff ohne Leserichtungszeichen", ohne_unsichtbare_zeichen("An\u202egebot") == "Angebot")
pruefe("versteckter Text aus Variantenwählern weg", ohne_unsichtbare_zeichen("An" + "".join(chr(0xE0100 + b) for b in b"geheim") + "\ufe01\u3164\u2800\x07gebot") == "Angebot")
pruefe("Bildzeichen behält seine Darstellung", ohne_unsichtbare_zeichen("Gruss \u2764\ufe0f\ufe0f a\ufe0f") == "Gruss \u2764\ufe0f a")
pruefe("Zeilenumbruch und Tabulator bleiben", ohne_unsichtbare_zeichen("a\tb\r\nc") == "a\tb\r\nc")
pruefe("Linkziele entschlüsselt", link_ziele('<a href="https://x.example/?a=1&amp;b=2">x</a>') == ["https://x.example/?a=1&b=2"],
       link_ziele('<a href="https://x.example/?a=1&amp;b=2">x</a>'))

# --- Was im Fenster steht, sieht auch der Empfänger: Es zählt, was der Browser zeigt, nicht was im Quelltext steht
for name, h, weg in (("Schrift 0", "<p>Wir sind <span style='font-size:0'>nicht </span>einverstanden</p>", "font-size"),
                     ("Schrift 1px", "<p><span style='font-size:1px'>nicht</span></p>", "font-size"), ("font-Kurzform", "<p style='font:0 arial'>nicht</p>", "font:"),
                     ("weiss auf weiss", "<p style='color:#ffffff'>nicht</p>", "color"), ("fast weiss", "<p style='color:#fafafa'>nicht</p>", "color"),
                     ("weiss als Wort", "<font color='white'>nicht</font>", "color"), ("durchsichtig", "<p style='color:transparent'>nicht</p>", "color"),
                     ("achtstellig", "<p style='color:#00000000'>nicht</p>", "color"), ("schwarzer Grund", "<div style='background:#000'>nicht</div>", "background"),
                     ("aus dem Bild", "<p style='margin-left:-9999px'>nicht</p>", "margin"), ("nach rechts", "<p style='padding-left:9999px'>nicht</p>", "padding"),
                     ("Zeilenhöhe 0", "<p style='line-height:0'>nicht</p>", "line-height"),
                     ("Hintergrund geerbt", "<table bgcolor='#eeeeee'><tr><td style='color:#f0f0f0'>nicht</td></tr></table>", "color:")):
    s, _ = bereinige_html(h)
    pruefe("%s: unsichtbare Gestaltung fällt weg, der Text bleibt" % name, weg not in s and "nicht" in html_zu_text(s), s)
for name, h in (("style schlägt color", "<font style='color:#ffffff' color='#000000'>nicht</font>"),
                ("bgcolor wirkt nicht an span", "<span bgcolor='#000000' style='color:#ffffff'>nicht</span>"),
                ("bgcolor wirkt nicht an p", "<p bgcolor='#000000' style='color:#ffffff'>nicht</p>"),
                ("Farbe und Wort", "<span style='background:#000000 bold;color:#ffffff'>nicht</span>"),
                ("zwei Farben", "<span style='background:#000000 #000000;color:#ffffff'>nicht</span>"),
                ("background-color mit Wort", "<span style='background-color:#000000 solid;color:#ffffff'>nicht</span>"),
                ("doppeltes style", "<span style='color:#ffffff' style='color:#000000'>nicht</span>"),
                ("Zelle ohne Tabelle", "<td style='background:#333333'><span style='color:#ffffff'>nicht</span></td>"),
                ("Titel direkt in der Zeile", "<table bgcolor='#333333'><tr><h6 style='color:#ffffff'>nicht</h6></tr></table>"),
                ("Text direkt in der Tabelle", "<table bgcolor='#333333'><span style='color:#ffffff'>nicht</span><tr><td>x</td></tr></table>"),
                ("Tabelle direkt in der Zeile", "<table bgcolor='#333333'><tr><table><tr><td style='color:#ffffff'>nicht</td></tr></table></tr></table>")):
    s, w = bereinige_html(h)
    pruefe("%s: keine weisse Schrift" % name, "color:#ffffff" not in s and "nicht" in html_zu_text(s) and w, (s, w))
s, w = bereinige_html("<div style='margin-left:200px'>" * 40 + "nicht")
pruefe("verschachtelte Ränder schieben nicht aus dem Bild", s.count("margin-left") <= 3 and s.endswith("nicht" + "</div>" * 40) and w, (s[-200:], w))
s, w = bereinige_html("<blockquote>" * 60 + "nicht")
pruefe("verschachtelte Einzüge auch nicht", s.count("<blockquote>") <= 15 and "nicht" in s, s[:200])
for h in ("<h1 align='right' style='width:80em'>nicht</h1>", "<p align='right' style='width:60em;font-size:40px'>nicht</p>"):
    s, w = bereinige_html(h)
    pruefe("breiter Block rechtsbündig bleibt im Bild", "width" not in s and w, (s, w))
s, w = bereinige_html("<p style='margin-left:12em;font-size:100px'>nicht</p>")
pruefe("Rand in em zählt an der eigenen Schrift", "margin" not in s and w, (s, w))
s, w = bereinige_html("<font size='1'><span style='font-size:0.5em'>nicht</span></font>")
pruefe("kleine Schrift in kleiner Schrift", "0.5em" not in s and w, (s, w))
klein = bereinige_html("<small>" * 12 + "nicht" + "</small>" * 12)[0]
pruefe("verschachteltes small wird nicht unlesbar", klein.count("<small>") <= 5 and "nicht" in klein, klein)
s, w = bereinige_html("<div style='background:#0000ee;color:#ffffff'>Text <a href='https://example.com'>nicht</a></div>")
pruefe("Link auf blauem Grund bekommt die lesbare Schriftfarbe", '<a href="https://example.com" style="color:#ffffff">nicht</a>' in s, s)
# --- Übliche Gestaltung bleibt Zeichen für Zeichen
for h in ('<table><caption>T</caption><thead><tr><th>K</th></tr></thead><tbody><tr><td>A</td><td><table><tr><td>B</td></tr></table></td></tr></tbody></table>',
          '<table><tr><th style="background:#003366;color:#ffffff">Kopf</th></tr></table>',
          '<p>A <a href="https://example.com">B</a></p>',
          '<table bgcolor="#003366"><tr><td style="color:#ffffff">A <a href="https://example.com" style="color:#ffff00">B</a></td></tr></table>',
          '<div style="margin:0 0 0 40px;padding-left:12px;background:none"><blockquote>A</blockquote></div>',
          '<table><tr><td bgcolor="#003366"><font color="#ffffff">A</font></td></tr></table>'):
    pruefe("übliche Gestaltung bleibt unverändert", bereinige_html(h) == (h, []), (h, bereinige_html(h)))
s = bereinige_html("<p>A</p><div style='color:#336699'><b>offen")[0]
pruefe("offene Tags werden geschlossen", s.endswith("<b>offen</b></div>"), s)
s = bereinige_html("<ol start='3' type='a'><li>Drei<li value='7'>Sieben</ol>")[0]
pruefe("Nummerierung bleibt", s == '<ol start="3" type="a"><li>Drei</li><li value="7">Sieben</li></ol>', s)
for name, h in (("--!>", "<!-- x --!><p>B</p><p>C</p><!-- y -->"), ("leerer Kommentar", "<!--><p>B</p><p>C</p><!-- y -->"),
                ("Kommentar im Kommentar", "<p>B</p><!-- <!-- x --><p>C</p>")):
    pruefe("Kommentar %s verschluckt keinen Text" % name, html_zu_text(bereinige_html(h)[0]).split() == ["B", "C"], bereinige_html(h)[0])
pruefe("Text in spitzen Klammern wird gemeldet", any("spitzen" in x for x in bereinige_html("a<b und c>d")[1]), bereinige_html("a<b und c>d"))
# --- Zeichen, Kopffelder, Adressen
for z in "\u034f \u061c \u115f \u180e \u2800 \u3164 \uffa0 \ufe00 \ufe0e \ufe0f \U000e0100 \U000e01ef \U000e0041 \x07 \x1b \x9b".split(" "):
    pruefe("U+%04X fällt weg" % ord(z), ohne_unsichtbare_zeichen("a%sb" % z) == "ab", ascii(ohne_unsichtbare_zeichen("a%sb" % z)))
pruefe("Bildzeichen und Umlaute bleiben", ohne_unsichtbare_zeichen("Grüezi \u2764\ufe0f 1\ufe0f\u20e3 é ñ 漢字\n\tx") == "Grüezi \u2764\ufe0f 1\ufe0f\u20e3 é ñ 漢字\n\tx")
pruefe("Betreff: Leerraum gekürzt, kein Zeilenumbruch", eine_zeile("Offerte" + " " * 400 + "Geheim\r\nBcc: x@example.com") == "Offerte Geheim Bcc: x@example.com")
pruefe("fremdes Zeichen in der Adresse ist ungültig", not adresse_gueltig("kunde@ex\u0430mple.com") and adresse_gueltig("kunde@example.com"))
pruefe("Text ohne Lücke an den Tags", nur_text("<p>gh<b></b>p_x</p>", "") == "ghp_x" and nur_text("<p>gh<b></b>p_x</p>") == "gh p_x", nur_text("<p>gh<b></b>p_x</p>", ""))
# --- Laufzeit
for name, h in (("offene Kommentare", "<!-- x " * 23000), ("Leerraum nach <", "<" + " " * 60000), ("nur <", "<" * 60000), ("offene style", "<style>" * 20000),
                ("offene div", "<div>" * 20000 + "</b>" * 20000),
                ("Outlook", "<p class=MsoNormal style='margin:0cm;font-size:11pt'><span lang=DE>Guten Tag<o:p></o:p></span></p>" * 10000)):
    t0 = time.time(); s, _ = bereinige_html(h); nur_text(s); html_zu_text(s); dauer = time.time() - t0
    pruefe("Laufzeit %s" % name, dauer < 6, round(dauer, 1))

# Jedes Fenster des Kerns: Ohne diese Zeile führt tkinter .Tk.py und .Tk.tcl aus HOME oder dem Arbeitsordner aus. Nur gelesen, nicht geladen.
fenster = []
for datei in pathlib.Path(__file__).resolve().parent.parent.rglob("*.py"):
    zeilen = datei.read_text(encoding="utf-8").splitlines()
    fenster += [(datei.name, i + 1, i > 0 and zeilen[i - 1].strip().startswith("tk.Tk.readprofile = lambda *_: None"))
                for i, z in enumerate(zeilen) if z.strip().endswith("= tk.Tk()")]
pruefe("vor jedem Fenster ist das Tk-Profil abgeschaltet", fenster and all(gut for _, _, gut in fenster), fenster)
for f in fehler:
    print("FAIL " + f)
print("mail-text: %d bestanden, %d durchgefallen" % (zahl - len(fehler), len(fehler)))
sys.exit(1 if fehler else 0)
