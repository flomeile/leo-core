r"""Regressionsreihe für gmail-senden.py und mail_text.py: Gesendet wird genau, was im Fenster steht (Regel 8, seit 7.0).

Aufruf: python 00_INDEX\scripts\lib\gmail-senden-tests.py   (Exit 0 = alle Fälle grün)
Öffnet kein Fenster und sendet nichts: Fenster und Sendeaufruf sind durch Attrappen ersetzt.
"""

import importlib.util
import os
import pathlib
import sys
import tempfile

HIER = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HIER))
sys.stdout.reconfigure(encoding="utf-8")
from mail_text import bereinige_html, html_zu_text, link_ziele, ohne_unsichtbare_zeichen
from mail_sperrmuster import finde_zugangsdaten

spec = importlib.util.spec_from_file_location("gmail_senden", HIER / "gmail-senden.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
fehler = []
zahl = 0


def pruefe(name, gut, ist=""):
    global zahl
    zahl += 1
    if not gut:
        fehler.append("%s: %r" % (name, ist))


# --- Bereinigen
VERSTECKT = ("<p>Hallo Petra<!-- geheim-kommentar --></p><img src='https://x.example/p?d=geheim-bild'>"
             "<p title='geheim-titel' data-x='geheim-daten' onclick='geheim()'>Die Liste\u200b liegt bei.</p>"
             "<style>p{content:'geheim-stil'}</style><a href=https://x.example/ziel>Karte</a><a href='javascript:geheim()'>Klick</a>"
             "<p style='display:none'>unsichtbar</p><p style=\"color:#c00;background:url('https://x.example/geheim-url')\">rot</p>")
sauber, entfernt = bereinige_html(VERSTECKT)
pruefe("nichts Verstecktes geht hinaus", "geheim" not in sauber, sauber)
pruefe("unsichtbares Zeichen weg", "\u200b" not in sauber, sauber)
pruefe("verborgener Absatz wird sichtbar", "display" not in sauber and "unsichtbar" in html_zu_text(sauber), sauber)
pruefe("Linkziel ohne Anführungszeichen steht im Fenster", "https://x.example/ziel" in html_zu_text(sauber), html_zu_text(sauber))
pruefe("schlichte Farbe bleibt", "color:#c00" in sauber, sauber)
pruefe("Entferntes wird genannt", "Bild" in entfernt and "Kommentar" in entfernt, entfernt)
pruefe("nochmals bereinigt ändert nichts", bereinige_html(sauber)[0] == sauber, bereinige_html(sauber)[0])
for h in ("<p>Offene <a href='https://x.example/a'>Adresse", "<p>a < b & c</p>", "Nur Text", "<table border='1'><tr><td style='padding:4px'>1</td></tr></table>",
          "<!-- offen <p>Text</p>", "<a href='mailto:a@example.org'>Mail</a>"):
    s, _ = bereinige_html(h)
    pruefe("stabil: " + h[:30], bereinige_html(s)[0] == s and "<!--" not in s, s)
pruefe("Tabelle bleibt", "<td" in bereinige_html("<table><tr><td>1</td></tr></table>")[0])
pruefe("Betreff ohne Leserichtungszeichen", ohne_unsichtbare_zeichen("An\u202egebot") == "Angebot")
schluessel = "gh" + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xY" + "1234"
pruefe("Zugangsdaten im Linkziel gefunden", bool(finde_zugangsdaten(m.link_material("<a href='https://x.example/?t=%s'>hier</a>" % schluessel))))
geteilt = "<p>%s<b></b>%s</p>" % (schluessel[:4], schluessel[4:])
pruefe("Zugangsdaten mit einem Tag dazwischen gefunden, auch im zitierten Verlauf",
       bool(finde_zugangsdaten(m.pruefmaterial("B", geteilt, []))) and bool(finde_zugangsdaten(m.pruefmaterial("B", "<p>x</p>", [], geteilt))))
s = m.text_zu_html("Siehe https://x.example/?m=a@example.com und c@example.org.")
pruefe("Adresse in einer URL gibt keinen Link im Link",
       s == "<p>Siehe <a href='https://x.example/?m=a@example.com'>https://x.example/?m=a@example.com</a> und <a href='mailto:c@example.org'>c@example.org</a>.</p>", s)
pruefe("Linkziele entschlüsselt", link_ziele('<a href="https://x.example/?a=1&amp;b=2">x</a>') == ["https://x.example/?a=1&b=2"])

# --- Pfade
eigene = str(HIER / "gmail-senden.py")
faelle = [eigene]
if os.name == "nt":
    faelle += ["\\\\?\\" + eigene, "//?/" + eigene.replace("\\", "/"), "\\\\localhost\\C$" + eigene[2:]]
for pfad in faelle:
    try:
        m.pruefe_pfad(pfad, "Anhang"); grund = "durchgelassen"
    except m.Abgelehnt as e:
        grund = str(e)
    pruefe("Repo-Datei abgewiesen: " + pfad[:12], grund != "durchgelassen", grund)

# --- Fenster und Versand mit Attrappen
gezeigt, gesendet = {}, []


def fenster(aendern=None):
    def f(an, cc, betreff, html, anh, sprache, wartezeit=0, hinweis="", zitat_html=None, summen=None):
        gezeigt.update(html=html, betreff=betreff, hinweis=hinweis, zitat=zitat_html, summen=dict(summen))
        if aendern:
            aendern()
        return "senden", an, cc, betreff, html, anh, html_zu_text(html)
    return f


m._sende_roh = lambda msg, thread_id=None: gesendet.append(msg) or "id-1"
with tempfile.TemporaryDirectory() as d:
    d = pathlib.Path(d)
    (d / "mail.html").write_text(VERSTECKT, encoding="utf-8")
    anhang = d / "liste.txt"
    anhang.write_text("eins", encoding="utf-8")
    m.freigabe_im_fenster = fenster()
    m.freigabe_durchlaufen("a@example.org", [], "Lis\u200bte", d / "mail.html", [str(anhang)], "de", 1, zitat_html="<blockquote>alt<!-- geheim --></blockquote>")
    pruefe("gesendet", len(gesendet) == 1, len(gesendet))
    teile = [t.get_payload(decode=True).decode("utf-8", "replace") for t in gesendet[0].walk() if not t.is_multipart()] if gesendet else [""]
    pruefe("gesendeter Text ist der gezeigte", gezeigt["html"] in teile[1] and "geheim" not in "".join(teile), teile)
    pruefe("Fenster nennt, was entfernt wurde; Betreff bereinigt", "entfernt" in gezeigt["hinweis"] and gezeigt["betreff"] == "Liste", gezeigt)
    pruefe("Prüfsumme des Anhangs beim Öffnen", list(gezeigt["summen"]) == [str(anhang)])
    m.freigabe_im_fenster = fenster(lambda: anhang.write_text("zwei", encoding="utf-8"))
    try:
        m.freigabe_durchlaufen("a@example.org", [], "Liste", d / "mail.html", [str(anhang)], "de", 1); grund = "gesendet"
    except m.Abgelehnt as e:
        grund = str(e)
    pruefe("nach der Freigabe geänderter Anhang geht nicht hinaus", "veraendert" in grund and len(gesendet) == 1, grund)
    s = m.anhang_summen([str(anhang)])
    pruefe("unverändert: kein Hinweis", m.geaenderte_anhaenge([str(anhang)], s) == [])
    anhang.write_text("drei", encoding="utf-8")
    pruefe("geändert: erster Klick meldet, zweiter gibt frei", m.geaenderte_anhaenge([str(anhang)], s) == [str(anhang)] and m.geaenderte_anhaenge([str(anhang)], s) == [])

    # Anhang gelöscht, während das Fenster offen ist, dann Zeitablauf
    def fenster_zeit(an, cc, betreff, html, anh, sprache, *a, **k):
        pathlib.Path(anh[0]).unlink()
        return "zeit", an, cc, betreff, html, anh, html_zu_text(html)
    m.WIEDERVORLAGE = d / "wiedervorlage"
    m.freigabe_im_fenster = fenster_zeit
    _, _, kennung = m.freigabe_durchlaufen("a@example.org", [], "Liste", d / "mail.html", [str(anhang)], "de", 1)
    p = m.paket_laden(kennung)
    pruefe("gelöschter Anhang: Paket entsteht und nennt ihn", p["anhaenge"] == [] and "Anhang fehlt: liste.txt" in (p["hinweis"] or ""), p)

for f in fehler:
    print("FAIL " + f)
print("gmail-senden: %d bestanden, %d durchgefallen" % (zahl - len(fehler), len(fehler)))
sys.exit(1 if fehler else 0)
