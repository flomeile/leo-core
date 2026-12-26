r"""Gemeinsame HTML/Text- und Adress-Hilfsfunktionen für Mails, genutzt von gmail-senden.py
(Freigabefenster, Zitatblock einer Antwort, Header-Aufbau). Eine Funktion, ein Ort statt zwei
Kopien, die auseinanderlaufen (AGENTS.md, Abschnitt 5). Kein Sendeweg, keine Google-Aufrufe:
reine Text- und Adressumwandlung.
"""

import re
import html as htmlmod
from html.parser import HTMLParser
from email.utils import getaddresses, parseaddr, formataddr

_BQ_START = "\x01BQ\x01"
_BQ_END = "\x02BQ\x02"

# Was nie als Text gelesen werden darf: Kopfbereich, Stylesheets, Skripte, Kommentare. Outlook- und
# Newsletter-HTML tragen davon Hunderte Zeilen; ohne diesen Schritt stand CSS als "Mailtext" im
# Fenster und in der Markdown.
_BLOCK_ANFANG = re.compile(r"(?i)<!--(-?>)?|<\s*(head|style|script|title)\b[^>]*>")
_BLOCK_ENDE = {"": re.compile(r"--!?>")}
for _t in ("head", "style", "script", "title"):
    _BLOCK_ENDE[_t] = re.compile(r"(?i)</\s*%s\s*>" % _t)


def _ohne_bloecke(html):
    """Kopfbereich, Stylesheets, Skripte und Kommentare durch ein Leerzeichen ersetzen. Als Durchlauf statt als ein Muster:
    160 KB offene Kommentare brauchen im Muster eine halbe Minute. Ein Block ohne Ende bleibt stehen."""
    aus, pos, ohne_ende, bis = [], 0, set(), html.rfind(">") + 1
    while True:
        m = _BLOCK_ANFANG.search(html, pos, bis)
        if not m:
            break
        art = (m.group(2) or "").lower()
        if m.group(1):                                # <!--> und <!---> sind leere Kommentare
            ende = m.end()
        elif art in ohne_ende:
            ende = None
        else:
            e = _BLOCK_ENDE[art].search(html, m.end())
            ende = e.end() if e else None
            if not e:
                ohne_ende.add(art)
        aus.append(html[pos:m.start()] if ende else html[pos:m.end()])
        if ende:
            aus.append(" ")
        pos = ende or m.end()
    return "".join(aus) + html[pos:]


def _ohne_tags(text, ersatz):
    bis = text.rfind(">") + 1                         # dahinter kann kein Tag mehr enden, sonst sucht jedes < bis zum Schluss
    return re.sub(r"<[^>]+>", ersatz, text[:bis]) + text[bis:]


def sichtbar_html(html):
    """Nur der sichtbare Teil eines HTML-Dokuments: ohne head, style, script, Kommentare, und bei
    einem vollstaendigen Dokument nur der Inhalt von <body>. Auch fuer den Zitatblock einer
    Antwort, damit kein fremdes Stylesheet in Leos Mail wandert."""
    html = _ohne_bloecke(html or "")
    # Die Huelle (html, body, DOCTYPE) faellt weg, ihr Inhalt bleibt; kein "erstes body nehmen":
    # ein Zitatblock kann ein ganzes fremdes Dokument enthalten, und dann laege alles vor und
    # nach dessen body ausserhalb des Treffers.
    bis = html.rfind(">") + 1
    return re.sub(r"(?is)<\s*(?:/\s*)?(html|body)\b[^>]*>|<!DOCTYPE[^>]*>", " ", html[:bis]) + html[bis:]


# ---------------------------------------------------------------- Gesendet wird nur, was sichtbar ist
# Seit 7.0: Kommentare, Bildadressen, Attribute und Links ohne Anführungszeichen gingen hinaus, ohne im Freigabefenster
# zu stehen. Das Fenster arbeitet deshalb auf dem Ergebnis von bereinige_html.

_ERLAUBTE_TAGS = set("p br div span b strong i em u s sub sup small ul ol li table thead tbody tfoot tr td th caption a h1 h2 h3 h4 h5 h6 "
                     "blockquote hr pre code center font".split())
_LEERE_TAGS = {"br", "hr"}
_MASS_ATTRIBUTE = {"align", "valign", "width", "height", "border", "cellpadding", "cellspacing", "colspan", "rowspan", "bgcolor", "color", "size"}
_STIL = re.compile(r"^(color|background(-color)?|border(-(top|bottom|left|right|color|width|style|collapse|spacing|radius))?|padding(-(top|bottom|left|right))?"
                   r"|margin(-(top|bottom|left|right))?|font(-(size|weight|style|family))?|line-height|text-align|text-decoration|vertical-align"
                   r"|(max-|min-)?width|white-space|list-style(-type)?)$")
_WERT = re.compile(r"^(#([0-9a-f]{3}|[0-9a-f]{6})|-?\d{0,4}(\.\d{1,4})?(px|pt|em|ex|rem|%)?)$")
_ZAHL = re.compile(r"^(-?\d*\.?\d*)(px|pt|em|ex|rem|%)?$")
_FARBEN = {"black": "#000000", "white": "#ffffff", "gray": "#808080", "grey": "#808080", "silver": "#c0c0c0", "red": "#ff0000", "green": "#008000",
           "blue": "#0000ff", "navy": "#000080", "orange": "#ffa500", "yellow": "#ffff00"}
_WORTE = set("solid dashed dotted double none auto bold bolder normal italic underline line-through left right center justify top middle bottom baseline collapse "
             "separate nowrap pre pre-wrap smaller larger small medium large inherit transparent "
             "disc circle square decimal arial helvetica calibri verdana georgia tahoma sans-serif serif monospace consolas segoe ui courier new "
             "times roman aptos".split()) | set(_FARBEN)
# Zeichen, die niemand sieht: Steuerzeichen, Nullbreite, Leserichtung, weiches Trennzeichen, Füllzeichen, Darstellungswähler
# (nur hinter einem Bildzeichen behalten) und Unicode-Etiketten. Damit liesse sich Text am Besitzer vorbei mitschicken.
_UNSICHTBARE_ZEICHEN = re.compile(
    "[\x00-\x08\x0e-\x1f\x7f-\x84\x86-\x9f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b-\u200f\u202a-\u202e\u2060-\u206f\u2800\u3164"
    "\ufe00-\ufe0e\ufeff\uffa0\ufff0-\ufffb\U0001d173-\U0001d17a\U000e0000-\U000e0fff]"
    "|(?<![\u00a9\u00ae\u203c\u2049\u2122\u2139\u2190-\u21ff\u2300-\u23ff\u2460-\u24ff\u25a0-\u27bf\u2900-\u297f\u2b00-\u2bff\u3030\u303d\u3297\u3299"
    "\U0001f000-\U0001faff0-9#*])\ufe0f|(?<=[0-9#*])\ufe0f(?!\u20e3)")
_TRENNER = re.compile("[\x0b\x0c\x85\u2028\u2029]")


def ohne_unsichtbare_zeichen(text):
    return _UNSICHTBARE_ZEICHEN.sub("", _TRENNER.sub(" ", text or ""))


def eine_zeile(text):
    """Betreff und Adressen: ohne unsichtbare Zeichen, jeder Leerraum und Zeilenumbruch ein Leerzeichen. 400 Leerzeichen schieben
    das Ende eines Betreffs sonst aus dem Feld."""
    return re.sub(r"\s+", " ", ohne_unsichtbare_zeichen(text)).strip()


def _teile(wert):
    return [t for t in re.split(r"[\s,]+", (wert or "").lower().replace('"', "").replace("'", "")) if t]


def _wert_ok(wert):
    teile = _teile(wert)
    return bool(teile) and len(teile) <= 8 and all(_WERT.match(t) or t in _WORTE for t in teile)


# Sichtbar heisst: gross genug, mit Abstand zum Hintergrund und nicht aus dem Bild geschoben: "nicht" in
# Schriftgrösse 0 stünde im Fenster und fehlte beim Empfänger.
_KLEINSTE_SCHRIFT = 6.0        # Pixel
_KLEINSTER_KONTRAST = 1.3      # 1 = gleiche Farbe
_PX = {"px": 1.0, "pt": 4 / 3, "": 1.0}


def _farbe(teil):
    h = _FARBEN.get(teil, teil)
    if not re.match(r"^#([0-9a-f]{3}|[0-9a-f]{6})$", h):
        return None
    h = h[1:] if len(h) == 7 else "".join(c * 2 for c in h[1:])
    return tuple(int(h[k:k + 2], 16) for k in (0, 2, 4))


def _kontrast(a, b):
    def hell(f):
        w = [(c / 255) / 12.92 if c / 255 <= 0.03928 else ((c / 255 + 0.055) / 1.055) ** 2.4 for c in f]
        return 0.2126 * w[0] + 0.7152 * w[1] + 0.0722 * w[2]
    x, y = sorted((hell(a), hell(b)), reverse=True)
    return (x + 0.05) / (y + 0.05)


def _zahl(teil):
    m = _ZAHL.match(teil)
    try:
        return (float(m.group(1)), m.group(2) or "") if m else None
    except ValueError:
        return None


def _schrift(teil, eltern):
    """Schriftgrösse in Pixeln oder None, wenn der Teil keine nennt."""
    if teil in ("smaller", "larger", "small", "medium", "large", "inherit"):
        return {"smaller": eltern * 0.83, "larger": eltern * 1.2, "small": 13.0, "medium": 16.0, "large": 18.0, "inherit": eltern}[teil]
    z = _zahl(teil)
    if not z or (z[1] == "" and z[0] != 0):
        return None
    return z[0] * {"px": 1.0, "pt": 4 / 3, "em": eltern, "ex": eltern / 2, "rem": 16.0, "%": eltern / 100, "": 1.0}[z[1]]


def _masse_ok(name, wert):
    grenzen = {"margin": (0, 200, 12, 50), "padding": (0, 200, 12, 50), "line-height": (8, 100, 5, 500), "border": (0, 20, 2, 0), "vertical-align": (-50, 50, 3, 100),
               "width": (0, 1200, 80, 100), "min-width": (0, 1200, 80, 100)}
    unten, px, em, prozent = grenzen.get(name if name in grenzen else name.split("-")[0], (0, 2000, 120, 100))
    for z in filter(None, map(_zahl, _teile(wert))):
        zahl, einheit = z
        if name == "line-height" and einheit in ("", "em", "ex", "rem", "%"):
            if not 0.8 <= (zahl / 100 if einheit == "%" else zahl) <= em:
                return False
        elif einheit in _PX:
            if not unten <= zahl * _PX[einheit] <= px * 4 / 3:
                return False
        elif not (0 if unten >= 0 else -em) <= zahl <= (prozent if einheit == "%" else em):
            return False
    return True


def _links(name, wert, gross):
    """Wie weit eine Angabe zu margin oder padding den Text nach rechts schiebt, in Pixeln."""
    art, _, seite = name.partition("-")
    masse = [z for z in map(_zahl, _teile(wert)) if z]
    if art not in ("margin", "padding") or seite not in ("", "left") or not masse:
        return 0.0
    zahl, einheit = masse[3 if len(masse) == 4 else 1 if len(masse) > 1 else 0]
    return zahl * {"px": 1.0, "pt": 4 / 3, "em": gross, "ex": gross / 2, "rem": 16.0, "%": 6.0}.get(einheit, 1.0)


_RECHTS_HOECHSTENS = 600.0     # Pixel, über alle Ebenen zusammen
_EINZUG = {"blockquote": 40.0, "ul": 40.0, "ol": 40.0}
_LINKFARBE = (0, 0, 238)       # so zeigt jedes Mailprogramm einen Link ohne eigene Farbe
_ORT = {"bgcolor": {"table", "tr", "td", "th"}, "color": {"font"}}     # nur dort wirken die Attribute
_TABELLE = {"table", "thead", "tbody", "tfoot", "tr", "td", "th", "caption"}
_ZELLE = {"td", "th", "caption", "table"}
_BLOCK = {"p", "div", "ul", "ol", "table", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "hr", "pre", "center"}
_GROESSE = {"small": 0.83, "sub": 0.83, "sup": 0.83, "h1": 2.0, "h2": 1.5, "h3": 1.17, "h5": 0.83, "h6": 0.67}
_FONT_SIZE = (10.0, 13.0, 16.0, 18.0, 24.0, 32.0, 48.0)
_BREITER_HOECHSTENS = 1200.0   # Pixel
_OHNE_WERT = {"nowrap", "noshade", "hidden", "compact", "reversed", "border"}


class _Reiniger(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.aus, self.weg = [], []
        self.stapel, self.zahl = [], {}              # (tag, geschrieben, Schriftfarbe, Hintergrund, Schriftgrösse, Einzug links; in Pixeln)

    def _melde(self, was):
        if was not in self.weg:
            self.weg.append(was)

    def _lage(self):
        return self.stapel[-1][2:] if self.stapel else ((0, 0, 0), (255, 255, 255), 16.0, 0.0)

    def _bis(self, grenzen):
        """Schliesst alles, was über der nächsten offenen Ebene aus grenzen liegt, wie der Browser vor einem Tabellenteil."""
        while self.stapel and self.stapel[-1][0] not in grenzen:
            self._schliesse(self.stapel[-1][0])

    def _lage_vor_der_tabelle(self):
        """Inhalt direkt in table oder tr, ohne Zelle, schiebt der Browser vor die Tabelle: Dort gilt die Lage von ausserhalb."""
        k = max(i for i, e in enumerate(self.stapel) if e[0] == "table")
        return self.stapel[k - 1][2:] if k else ((0, 0, 0), (255, 255, 255), 16.0, 0.0)

    def _schliesse(self, tag, grenze=()):
        """Schliesst das letzte offene tag samt allem darin; False, wenn bis zur Grenze keines offen ist."""
        if not self.zahl.get(tag):
            return False
        k = len(self.stapel) - 1
        while k >= 0 and self.stapel[k][0] != tag:
            if self.stapel[k][0] in grenze:
                return False
            k -= 1
        while len(self.stapel) > k:
            t, geschrieben = self.stapel.pop()[:2]
            self.zahl[t] -= 1
            if geschrieben:
                self.aus.append("</%s>" % t)
        return True

    def ende(self):
        """Offene Tags schliessen: Sonst wirkte ein offenes div auf Signatur und Zitat."""
        while self.stapel:
            self._schliesse(self.stapel[-1][0])

    def handle_starttag(self, tag, attrs):
        if tag not in _ERLAUBTE_TAGS:
            if tag not in ("html", "body", "tbody", "o:p"):
                self._melde({"img": "Bild"}.get(tag, "<%s>" % tag[:20]))
            return
        if any(v is None and n not in _OHNE_WERT for n, v in attrs):
            self._melde("Text in spitzen Klammern (<%s %s>)" % (tag, " ".join(n for n, _ in attrs)[:30]))
        if tag in _TABELLE - {"table"} and not self.zahl.get("table"):
            self._melde("Tabellenteil ohne Tabelle")  # der Browser verwirft ihn, sein Hintergrund gälte sonst hier
            return
        if tag == "table" and self.stapel and self.stapel[-1][0] in _TABELLE - _ZELLE | {"table"}:
            self._schliesse("table")
        if tag in _BLOCK:
            self._schliesse("p", _ZELLE)
        if tag == "li":
            self._schliesse("li", _ZELLE | {"ul", "ol"})
        elif tag in ("td", "th"):
            self._bis({"tr", "thead", "tbody", "tfoot", "table"})
        elif tag == "tr":
            self._bis({"thead", "tbody", "tfoot", "table"})
        elif tag in ("thead", "tbody", "tfoot", "caption"):
            self._bis({"table"})
        werte, schreiben = [], True
        if tag == "a":
            self._schliesse("a")                      # html_zu_text zeigt nur geschlossene Links
            ziel = next((v for n, v in attrs if n == "href" and v), "")
            ziel = re.sub(r"\s+", "", ohne_unsichtbare_zeichen(ziel))
            schreiben = bool(re.match(r"(?i)(https?://|mailto:)", ziel))
            if schreiben:
                werte.append(("href", ziel))
            elif ziel:
                self._melde("Link mit unbekannter Art")
        vor_tabelle = tag not in _TABELLE and self.stapel and self.stapel[-1][0] in _TABELLE - _ZELLE | {"table"}
        schrift, grund, gross, einzug = self._lage_vor_der_tabelle() if vor_tabelle else self._lage()
        neu_schrift, neu_grund = _LINKFARBE if tag == "a" and schreiben else schrift, grund
        gross_neu = gross * _GROESSE.get(tag, 1.0)
        einzug_neu = einzug + _EINZUG.get(tag, 0.0)
        if gross_neu < _KLEINSTE_SCHRIFT or einzug_neu > _RECHTS_HOECHSTENS:
            schreiben, gross_neu, einzug_neu = False, gross, einzug
        # Wie im Browser: Von doppelten Attributen gilt das erste, und style schlägt color und bgcolor.
        einmal = {}
        for n, v in attrs:
            einmal.setdefault(n, v)
        for n, v in sorted(einmal.items(), key=lambda x: x[0] == "style") if schreiben else ():
            if n == "style":
                stil = []
                # die Schrift zuerst: em bei Breite und Abstand hängt an der eigenen Schriftgrösse
                for p in sorted((v or "").split(";"), key=lambda p: not p.strip().lower().startswith("font")):
                    a, _, b = p.partition(":")
                    a, b = a.strip().lower(), b.strip()
                    if not (_STIL.match(a) and _wert_ok(b) and _masse_ok(a, b)):
                        continue
                    teile = _teile(b)
                    farbe = next((f for f in map(_farbe, teile) if f), None)
                    if a == "color":
                        if len(teile) != 1 or not (farbe or teile[0] == "inherit"):
                            continue
                        neu_schrift = farbe or schrift
                    elif a.startswith("background"):
                        # genau eine Farbe: Was der Browser als ungültig verwirft, darf hier nicht als Hintergrund gelten
                        if len(teile) != 1 or not (farbe or teile[0] in ("transparent", "inherit") or teile[0] == "none" and a == "background"):
                            continue
                        neu_grund = farbe or grund
                    elif a in ("font", "font-size"):
                        groessen = [g for g in (_schrift(t, gross) for t in teile) if g is not None]
                        if any(g < _KLEINSTE_SCHRIFT or g > 200 for g in groessen):
                            self._melde("unlesbar kleine oder riesige Schrift")
                            continue
                        gross_neu = groessen[-1] if groessen else gross_neu
                    elif a in ("width", "min-width"):
                        z = _zahl(teile[0])
                        if z and z[1] in ("em", "ex", "rem") and _schrift(teile[0], gross_neu) > _BREITER_HOECHSTENS:
                            self._melde("aus dem Bild geschobener Text")
                            continue
                    elif _links(a, b, gross_neu):
                        if einzug_neu + _links(a, b, gross_neu) > _RECHTS_HOECHSTENS:
                            self._melde("aus dem Bild geschobener Text")
                            continue
                        einzug_neu += _links(a, b, gross_neu)
                    stil.append((a, b))
                if stil:
                    werte.append(("style", stil))
            elif n in _MASS_ATTRIBUTE and _wert_ok(v) and _masse_ok("border" if n in ("border", "cellpadding", "cellspacing") else n, v):
                if n in _ORT:
                    farbe = _farbe(_teile(v)[0])
                    if not farbe or tag not in _ORT[n]:
                        continue
                    neu_schrift, neu_grund = (farbe, neu_grund) if n == "color" else (neu_schrift, farbe)
                elif n == "size" and tag == "font":
                    if not re.match(r"^-?\d$", v.strip()):
                        continue
                    stufe = int(v) + (3 if v.strip().startswith("-") else 0)
                    gross_neu = _FONT_SIZE[min(max(stufe, 1), 7) - 1]
                werte.append((n, v))
            elif (tag == "ol" and (n == "start" and re.match(r"^\d{1,4}$", v or "") or n == "type" and v in ("1", "a", "A", "i", "I"))
                  or tag == "li" and n == "value" and re.match(r"^\d{1,4}$", v or "")):
                werte.append((n, v))
        if _kontrast(neu_schrift, neu_grund) < _KLEINSTER_KONTRAST:
            self._melde("Schrift in der Farbe des Hintergrunds")
            neu_schrift, neu_grund = schrift, grund
            werte = [(n, [(a, b) for a, b in v if a != "color" and not a.startswith("background")] if n == "style" else v) for n, v in werte if n not in ("color", "bgcolor")]
            if tag == "a":                            # sonst bliebe die Linkfarbe, die hier nicht zu sehen ist
                werte = [(n, v) for n, v in werte if n != "style"] + [("style", [x for n, v in werte if n == "style" for x in v] + [("color", "#%02x%02x%02x" % schrift)])]
        if schreiben:
            werte = [(n, ";".join("%s:%s" % x for x in v) if n == "style" else v) for n, v in werte if v]
            self.aus.append("<%s%s>" % (tag, "".join(' %s="%s"' % (n, htmlmod.escape(v, quote=True)) for n, v in werte)))
        if tag not in _LEERE_TAGS:
            self.stapel.append((tag, schreiben, neu_schrift, neu_grund, gross_neu, einzug_neu))
            self.zahl[tag] = self.zahl.get(tag, 0) + 1

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)              # <p/> öffnet in HTML wie <p>

    def handle_endtag(self, tag):
        if tag in _ERLAUBTE_TAGS and tag not in _LEERE_TAGS:
            self._schliesse(tag, () if tag == "table" else {"table"} if tag in _TABELLE else _ZELLE)

    def handle_data(self, data):
        self.aus.append(htmlmod.escape(ohne_unsichtbare_zeichen(data), quote=False))

    def handle_comment(self, data):
        self._melde("Kommentar")


def bereinige_html(html):
    """(html, entfernt): nur Text, Links auf http, https und mailto und schlichte Formatierung. Alles, was html_zu_text nicht
    zeigen kann (Kommentare, Bilder, fremde Attribute, unsichtbare Zeichen) oder der Empfänger nicht sähe (winzige Schrift,
    Schrift in der Farbe des Hintergrunds, aus dem Bild geschobener Text), fällt weg; entfernt nennt die Arten."""
    html = html or ""
    r = _Reiniger()
    if "<!--" in html:
        r._melde("Kommentar")
    r.feed(sichtbar_html(html))
    r.close()
    r.ende()
    return "".join(r.aus).strip(), r.weg


def link_ziele(html):
    """Alle Linkziele, für die Prüfung auf Zugangsdaten (nur_text zeigt sie nicht)."""
    return [htmlmod.unescape(z) for z in re.findall(r"(?is)<a\s[^>]*?href=[\"']([^\"']+)", html or "")]


def nur_text(html, tag_ersatz=" "):
    """HTML zu lesbarem Text: Absätze und Zeilenumbrüche bleiben als Zeilen erhalten. Grobe
    Vorschau (Sperrbegriff-Suche, Spracherkennung, Signatur-Anzeige im Fenster), keine Links
    oder Listen-Aufbereitung; dafür html_zu_text. tag_ersatz="" klebt zusammen, was nur ein Tag trennt (Suche nach Zugangsdaten)."""
    t = sichtbar_html(html)
    t = re.sub(r"(?i)<\s*(br|/p|/div|/li|/tr|/h[1-6])\s*/?>", "\n", t)
    t = re.sub(r"(?i)<\s*/t[dh]\s*>", "\t", t)          # Zellgrenze bleibt sichtbar
    t = _ohne_tags(t, tag_ersatz)
    t = htmlmod.unescape(t)
    t = re.sub(r"[ \t]+", " ", t)
    t = "\n".join(z.strip() for z in t.splitlines())
    return re.sub(r"\n\s*\n+", "\n\n", t).strip()


def html_zu_text(html, zitate_markieren=False):
    """Lesbarer Klartext aus HTML: Absätze bleiben Absätze, Links werden zu "Text (URL)",
    Aufzählungen zu "- ", Tabellenzellen durch Tabulator getrennt, damit beim Bearbeiten oder
    Lesen nichts Unsichtbares verloren geht oder zusammenklebt.

    zitate_markieren=True (fürs Lesen eingehender Mails, wenn kein text/plain-Teil vorliegt):
    <blockquote>-Blöcke (der zitierte Vorgänger in einer Antwort) werden zeilenweise mit "> "
    gekennzeichnet statt wie jeder andere Block einfach durchzulaufen. Default False ändert am
    bestehenden Verhalten (Freigabefenster-Editor) nichts."""
    html = sichtbar_html(html)
    if zitate_markieren:
        # Sentinels auf eigene Zeilen, damit die Tiefenzählung unten zeilenweise arbeiten kann
        html = re.sub(r"(?is)<blockquote[^>]*>", "\n" + _BQ_START + "\n", html)
        html = re.sub(r"(?is)</blockquote>", "\n" + _BQ_END + "\n", html)

    def link(m):
        url, text = m.group(1), re.sub(r"<[^>]+>", "", m.group(2)).strip()
        return text if (text == url or url.startswith("mailto:") and url[7:] == text) else "%s (%s)" % (text, url)

    t = re.sub(r"(?is)<a\s[^>]*href=['\"]([^'\"]+)['\"][^>]*>(.*?)</a>", link, html)
    t = re.sub(r"(?i)<\s*li[^>]*>", "\n- ", t)
    t = re.sub(r"(?i)<\s*br\s*/?>", "\n", t)
    t = re.sub(r"(?i)<\s*/(p|div|ul|ol|table|h[1-6])\s*>", "\n\n", t)   # Blockende = Absatzgrenze
    t = re.sub(r"(?i)<\s*/tr\s*>", "\n", t)
    t = re.sub(r"(?i)<\s*/t[dh]\s*>", "\t", t)
    t = _ohne_tags(t, "")
    t = htmlmod.unescape(t)
    t = "\n".join(z.strip() for z in t.splitlines())
    t = re.sub(r"\n{3,}", "\n\n", t).strip()
    if zitate_markieren:
        t = _markiere_zitate(t)
    return t


def _markiere_zitate(t):
    """Zeilenweise Tiefenzählung: eine Zeile, die nur den Start-Sentinel trägt, erhöht die Tiefe,
    eine mit dem Ende-Sentinel senkt sie, jede andere Zeile bekommt "> " je Tiefe. Zwei frühere
    Fassungen scheiterten an verschachtelten Zitaten (Antwort auf eine Antwort): die naive
    Paarung liess "BQ" als Text stehen, die stückweise Zählung klebte an der Grenze zweier
    Ebenen Präfixe zusammen (">> >")."""
    ergebnis, tiefe, am_anfang, trenner = [], 0, False, False

    def leerzeile():
        return ("> " * tiefe).rstrip()
    for zeile in t.split("\n"):
        if zeile == _BQ_START:
            if trenner:
                ergebnis.append(leerzeile())
                trenner = False
            tiefe += 1
            am_anfang = True                                   # Leerzeilen am Blockanfang fallen weg
        elif zeile == _BQ_END:
            while ergebnis and ergebnis[-1] == leerzeile():    # und am Blockende
                ergebnis.pop()
            tiefe = max(0, tiefe - 1)
            trenner = True                                     # nach dem Block eine Leerzeile, bevor es weitergeht
        elif zeile.strip():
            if trenner:
                ergebnis.append(leerzeile())
                trenner = False
            ergebnis.append(("> " * tiefe + zeile) if tiefe else zeile)
            am_anfang = False
        elif tiefe == 0:
            ergebnis.append(zeile)
        elif not am_anfang and not trenner and ergebnis and ergebnis[-1] != leerzeile():
            ergebnis.append(leerzeile())                       # hoechstens eine Leerzeile je Absatz
    return re.sub(r"\n{3,}", "\n\n", "\n".join(ergebnis)).strip("\n")


# ---------------------------------------------------------------- Zeichensatz eines MIME-Teils

def dekodiere(rohbytes, content_type=""):
    """Bytes eines text/*-Teils zu str. Die Gmail-API liefert Body-Bytes im Zeichensatz des
    Absenders, nicht in UTF-8; aeltere Mail-Clients kommen als iso-8859-1 oder
    windows-1252, und ein blindes UTF-8-Decode macht aus jedem Umlaut ein Ersatzzeichen.
    Reihenfolge: strikt UTF-8 (trifft die Mehrheit und laesst sich an einem Latin-1-Text mit
    Umlauten nicht faelschlich erreichen), dann der deklarierte Zeichensatz, dann UTF-8 mit
    Ersatzzeichen."""
    if not rohbytes:
        return ""
    try:
        return rohbytes.decode("utf-8")
    except UnicodeDecodeError:
        pass
    m = re.search(r"(?i)charset\s*=\s*\"?([\w.:-]+)", content_type or "")
    if m:
        try:
            return rohbytes.decode(m.group(1).strip('"').lower())
        except (UnicodeDecodeError, LookupError):
            pass
    return rohbytes.decode("utf-8", errors="replace")


# ---------------------------------------------------------------- Adressen

_ADRESSE = re.compile(r"^[^@\s<>\"',;]+@[^@\s<>\"',;]+\.[^@\s<>\"',;]+$")


def parse_adressen(text):
    """Eine von Hand oder aus einem Header stammende Empfaengerangabe in [(name, adresse)].
    Toleriert Komma, Semikolon (Outlook) und blosses Leerzeichen als Trenner, "Name <adresse>",
    Namen mit Komma in Anfuehrungszeichen und leere Eintraege; laesst Ungueltiges als Eintrag
    stehen, damit der Aufrufer es benennen kann (adresse_gueltig)."""
    s = (text or "").replace(";", ",")
    if "<" in s or '"' in s:
        paare = getaddresses([s])
    else:
        paare = [("", t) for t in re.split(r"[,\s]+", s)]
    return [(n.strip(), a.strip()) for n, a in paare if a and a.strip()]


def adresse_gueltig(adresse):
    a = (adresse or "").strip()
    return a.isascii() and bool(_ADRESSE.match(a))    # ein kyrillisches a sieht aus wie ein lateinisches


def nur_adresse(eintrag):
    """'Name <a@example.com>' oder 'a@example.com' -> 'a@example.com' (klein)."""
    return parseaddr(eintrag or "")[1].strip().lower()


def anzeige(name, adresse):
    """Lesbare Form fuers Fenster und die Ablage: 'Name <adresse>' oder nackte Adresse, ohne
    Header-Kodierung."""
    return "%s <%s>" % (name, adresse) if name else adresse


def header_wert(eintraege):
    """RFC-konformer Header aus Anzeige-Strings: jeder Eintrag einzeln geparst und mit
    formataddr kodiert. Noetig, weil ein Header wie 'Juerg Mueller <j@example.com>' mit echten Umlauten
    als Ganzes zu einem einzigen encoded-word wird, Adresse inklusive, und die Mail dann keinen
    gueltigen Empfaenger mehr traegt."""
    teile = []
    for e in eintraege:
        for n, a in parse_adressen(e):
            teile.append(formataddr((n, a)))
    return ", ".join(teile)
