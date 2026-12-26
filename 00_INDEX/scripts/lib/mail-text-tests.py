r"""Regressionsreihe für mail_text.py: Was im Mailtext nicht sichtbar ist, fällt weg oder wird sichtbar (seit 7.0).

Aufruf: python 00_INDEX\scripts\lib\mail-text-tests.py   (Exit 0 = alle Fälle grün)
Prüft nur Textfunktionen, lädt kein Sendeskript. Fenster und Versand prüft die eigene Reihe des Sendeskripts.
"""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.stdout.reconfigure(encoding="utf-8")
from mail_text import bereinige_html, html_zu_text, link_ziele, ohne_unsichtbare_zeichen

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
