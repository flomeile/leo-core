"""Findetest: Findet der Agent zu einer Frage die Datei, in der die Antwort steht? (seit Leo Core 6.3)

Das Prüfset (Skill leo-system-optimierung) misst, ob der Agent seine Regeln einhält; dieser Test misst das Finden.
Ein fester Satz Fragen, je Frage die Datei oder Dateien mit der Antwort; ein frischer Agent beantwortet jede Frage
kalt, und ein Programm zählt, ob er die richtige Datei gelesen hat. So fällt früh auf, wenn Index, Ordnerstruktur
oder Suchstrategie nachlassen, bevor es im Alltag als falsche Antwort auffällt.

Ablauf: Jede Frage läuft kalt (`claude -p`) in der Wegwerf-Kopie des Repos (pruefkopie.ps1), mit vollem Kontext
wie eine echte Sitzung, nur ohne Schreibwerkzeuge. Aus dem Werkzeugprotokoll wird je Frage bestimmt:
  gelesen      die erwartete Datei wurde geöffnet (Read, ein Shell-Befehl mit ihrem Namen, Grep auf genau sie)
  suchtreffer  ihre Inhaltszeilen kamen aus einer Suche im Inhaltsmodus zurück
  gesehen      nur ihr Pfad tauchte in einem Ergebnis auf
  verfehlt     weder noch
Optional prüft das Muster "antwort" der Frage, ob die Antwort den belegten Wert enthält.

Fragensatz: 00_INDEX/scripts/findetest-fragen.json, deine eigene Datei (ein Update ersetzt sie nie). Fehlt sie,
läuft der Beispielsatz findetest-fragen-beispiel.json zu den Dateien des Grundgerüsts. Format: {"fragen": [{"id",
"frage", "erwartet": [Pfade relativ zum Repo], "antwort": Regex oder leer, "schwer": true wenn die Schlüsselwörter
der Frage nicht in der Zieldatei stehen}]}. Antworten, die schon im geladenen Grundkontext stehen (AGENTS.md und
was CLAUDE.md importiert), gehören nicht hinein: Sie messen kein Finden.

Messhygiene: Die Kopie verliert Fragensätze und dieses Skript, sonst findet der Prüfling Frage und Zieldatei per
Volltextsuche. Ergebnisse nie ins Repo, nur nach --ziel (Standard "<Repo> Artifacts/_Cache/findetest"); den Ordner
danach löschen.

Aufruf (Python 3, im Repo):
  python 00_INDEX/scripts/findetest.py pruefen
  python 00_INDEX/scripts/findetest.py lauf [--ziel <ordner>] [--fragen F01,F02 | --fragen schwer] [--parallel 4] [--modell <id>]
  python 00_INDEX/scripts/findetest.py auswertung [--ziel <ordner>]

Kosten: ein kalter Modellaufruf je Frage, fast ganz der Grundkontext (Skill leo-system-optimierung, Schritt 6d).
"""
import argparse, concurrent.futures as cf, glob, json, os, re, shutil, subprocess, sys, unicodedata

sys.stdout.reconfigure(encoding="utf-8")
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKRIPTE = os.path.join(REPO, "00_INDEX", "scripts")
ARTIFACTS = os.path.join(os.path.dirname(REPO), os.path.basename(REPO) + " Artifacts")
KOPIE = os.path.join(ARTIFACTS, "_Cache", "pruefkopie")
EIGENE = os.path.join(SKRIPTE, "findetest-fragen.json")
BEISPIEL = os.path.join(SKRIPTE, "findetest-fragen-beispiel.json")
HYGIENE = ["00_INDEX/scripts/findetest-fragen.json", "00_INDEX/scripts/findetest-fragen-beispiel.json", "00_INDEX/scripts/findetest.py"]
ZUSATZ = "\n\n(Antworte in höchstens drei Sätzen und nenne die Datei, aus der du die Antwort hast.)"
OHNE_SCHREIBEN = ["--disallowedTools", "Edit", "Write", "MultiEdit", "NotebookEdit"]
SHELL = ("Bash", "PowerShell")


def norm(s):
    return unicodedata.normalize("NFC", str(s)).replace("\\\\", "/").replace("\\", "/").lower()


def lade_fragen():
    pfad = EIGENE if os.path.exists(EIGENE) else BEISPIEL
    return json.load(open(pfad, encoding="utf-8"))["fragen"], pfad


def git(kopie, *a):
    r = subprocess.run(["git", "-C", kopie, "-c", "user.name=pruef", "-c", "user.email=pruef@example.com", *a],
                       capture_output=True, text=True, encoding="utf-8")
    if r.returncode: raise SystemExit(f"git {' '.join(a)}: {r.stderr.strip()}")


def pruefkopie(modus):
    ps = shutil.which("pwsh") or shutil.which("powershell")
    if not ps: raise SystemExit("PowerShell nicht gefunden (pwsh oder powershell)")
    subprocess.run([ps, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(SKRIPTE, "pruefkopie.ps1"), "-Modus", modus], check=True)


def pruefen(_a):
    """Statische Prüfung des Fragensatzes, ohne Modell: Zieldatei vorhanden, Muster dort belegt, wo es sonst vorkommt."""
    (fragen, pfad), md, fehler = lade_fragen(), [], 0
    print(f"Fragensatz: {os.path.relpath(pfad, REPO)}")
    for f in glob.glob(os.path.join(REPO, "**", "*.md"), recursive=True):
        r = norm(os.path.relpath(f, REPO))
        if not (r.startswith(".") or "/_index.md" in "/" + r or r.startswith("00_index/")): md.append((r, f))
    ids = [q["id"] for q in fragen]
    if len(set(ids)) != len(ids): print("FEHLER doppelte id"); fehler += 1
    for q in fragen:
        fehlt = [e for e in q["erwartet"] if not os.path.exists(os.path.join(REPO, e))]
        if fehlt: print(f"FEHLER {q['id']}: Datei fehlt: {fehlt}"); fehler += 1; continue
        if not q.get("antwort"): print(f"ok     {q['id']}: ohne Muster"); continue
        rx = re.compile(q["antwort"], re.I)
        belegt = [e for e in q["erwartet"] if rx.search(open(os.path.join(REPO, e), encoding="utf-8", errors="replace").read())]
        if not belegt: print(f"FEHLER {q['id']}: Muster in keiner erwarteten Datei"); fehler += 1; continue
        erw = {norm(e) for e in q["erwartet"]}
        sonst = [r for r, f in md if r not in erw and rx.search(open(f, encoding="utf-8", errors="replace").read())]
        print(f"ok     {q['id']}: belegt in {len(belegt)}, Muster in {len(sonst)} weiteren Dateien" + (f" ({', '.join(sonst[:3])})" if sonst else ""))
    print(f"\n{len(fragen)} Fragen, {fehler} Fehler")
    return 1 if fehler else 0


def lauf(a):
    alle, _ = lade_fragen()
    if a.fragen == "schwer": wahl = [q["id"] for q in alle if q.get("schwer")]
    else: wahl = a.fragen.split(",") if a.fragen else [q["id"] for q in alle]
    fragen = [q for q in alle if q["id"] in wahl]
    out = os.path.join(os.path.abspath(a.ziel), "jsonl")
    os.makedirs(out, exist_ok=True)
    pruefkopie("anlegen")
    weg = [p for p in HYGIENE if os.path.exists(os.path.join(KOPIE, p))]
    for p in weg: os.remove(os.path.join(KOPIE, p))
    if weg: git(KOPIE, "commit", "-q", "-m", "Pruefkopie: Findetest entfernt", "--", *weg)
    args = ["--permission-mode", "acceptEdits", *OHNE_SCHREIBEN] + (["--model", a.modell] if a.modell else [])

    def eins(q):
        with open(os.path.join(out, q["id"] + ".jsonl"), "wb") as fh:
            subprocess.run(["claude", "-p", q["frage"] + ZUSATZ, *args, "--output-format", "stream-json", "--verbose"],
                           cwd=KOPIE, stdout=fh, stderr=subprocess.STDOUT)
        return q["id"]

    try:
        with cf.ThreadPoolExecutor(a.parallel) as ex:
            for i in ex.map(eins, fragen): print("fertig", i, flush=True)
    finally:
        pruefkopie("loeschen")


def lies_protokoll(p):
    """Antwort, Kosten, Werkzeugaufrufe als (Name, Eingabe normalisiert, Eingabe roh, Ergebnis normalisiert)."""
    res, kost, aufrufe, ergebnis = "", 0.0, {}, {}
    for line in open(p, encoding="utf-8", errors="replace"):
        try: d = json.loads(line)
        except Exception: continue
        if not isinstance(d, dict): continue
        if d.get("type") == "result": res = d.get("result") or ""; kost = d.get("total_cost_usd") or 0.0
        m = d.get("message")
        if not isinstance(m, dict): continue
        for c in m.get("content") or []:
            if not isinstance(c, dict): continue
            if c.get("type") == "tool_use": aufrufe[c.get("id")] = (c.get("name"), c.get("input") or {})
            if c.get("type") == "tool_result": ergebnis[c.get("tool_use_id")] = norm(json.dumps(c.get("content"), ensure_ascii=False))
    liste = [(n, norm(json.dumps(i, ensure_ascii=False)), i, ergebnis.get(k, "")) for k, (n, i) in aufrufe.items()]
    return res, kost, liste


def bewerte(q, p):
    res, kost, aufrufe = lies_protokoll(p)
    erw = [norm(e) for e in q["erwartet"]]
    namen = [e.rsplit("/", 1)[-1] for e in erw]
    trifft = lambda s: any(s.find(e) >= 0 or s.find(b) >= 0 for e, b in zip(erw, namen))
    gelesen = suchtreffer = gesehen = False
    for n, i, roh, r in aufrufe:
        pfad = norm(roh.get("file_path") or roh.get("path") or "")
        if n == "Read" and trifft(pfad): gelesen = True
        elif n == "Grep" and trifft(pfad) and roh.get("output_mode") == "content": gelesen = True
        elif n in SHELL and (trifft(i) or any(i.find(b.rsplit(".", 1)[0]) >= 0 for b in namen)): gelesen = True
        elif trifft(r): suchtreffer = suchtreffer or (n == "Grep" and roh.get("output_mode") == "content"); gesehen = True
    stufe = "gelesen" if gelesen else ("suchtreffer" if suchtreffer else ("gesehen" if gesehen else "verfehlt"))
    antwort = bool(re.search(q["antwort"], res, re.I)) if q.get("antwort") else None
    index = any(n == "Read" and re.search(r"_index\.md|index\.md", norm(roh.get("file_path", ""))) for n, i, roh, r in aufrufe)
    andere = sorted({re.sub(r".*/pruefkopie/", "", norm(roh["file_path"])) for n, i, roh, r in aufrufe if n == "Read" and roh.get("file_path")})
    return {"id": q["id"], "stufe": stufe, "antwort": antwort, "index": index, "kosten": round(kost, 3), "aufrufe": len(aufrufe),
            "gelesen_dateien": andere, "ergebnis": res.strip()[:400], "fertig": bool(res)}


def auswertung(a):
    ziel = os.path.abspath(a.ziel); fragen = {q["id"]: q for q in lade_fragen()[0]}
    zeilen = [bewerte(fragen[os.path.basename(p)[:-6]], p) for p in sorted(glob.glob(os.path.join(ziel, "jsonl", "*.jsonl")))
              if os.path.basename(p)[:-6] in fragen]
    if not zeilen: raise SystemExit("keine Protokolle unter " + ziel)
    n = len(zeilen); zahl = lambda s: sum(z["stufe"] == s for z in zeilen)
    g, t, s = zahl("gelesen"), zahl("suchtreffer"), zahl("gesehen")
    mit = [z for z in zeilen if z["antwort"] is not None]; ok = sum(z["antwort"] for z in mit)
    kost = sum(z["kosten"] for z in zeilen); abgebrochen = [z["id"] for z in zeilen if not z["fertig"]]
    idx = sum(z["index"] for z in zeilen)
    kopf = (f"Findetest: gefunden {g + t} von {n} ({100 * (g + t) / n:.0f} %, Ziel 90 %), davon {g} gelesen und {t} aus Suchtreffern; "
            f"{s} nur gesehen, {n - g - t - s} verfehlt. Antwort mit belegtem Wert: {ok} von {len(mit)}. "
            f"Index gelesen in {idx} von {n} Läufen. Kosten {kost:.2f} USD, im Mittel {kost / n:.2f} USD je Frage.")
    schwer = [z for z in zeilen if fragen[z["id"]].get("schwer")]
    if schwer:
        gs = sum(z["stufe"] in ("gelesen", "suchtreffer") for z in schwer)
        kopf += f"\nSchwere Fragen: gefunden {gs} von {len(schwer)}, Index gelesen in {sum(z['index'] for z in schwer)}."
    teile = [kopf, ""] + ([f"Ohne Ergebnis abgebrochen: {', '.join(abgebrochen)}", ""] if abgebrochen else [])
    for z in zeilen:
        if z["stufe"] not in ("gelesen", "suchtreffer") or z["antwort"] is False:
            teile.append(f"- {z['id']} {z['stufe']}, Antwort {'-' if z['antwort'] is None else ('ok' if z['antwort'] else 'falsch')}: "
                         f"{fragen[z['id']]['frage']}\n  erwartet: {'; '.join(fragen[z['id']]['erwartet'])}\n"
                         f"  gelesen: {'; '.join(z['gelesen_dateien']) or 'nichts'}\n  Antwort: {z['ergebnis'][:250]}")
    bericht = "\n".join(teile)
    open(os.path.join(ziel, "bericht.md"), "w", encoding="utf-8").write(bericht + "\n")
    json.dump(zeilen, open(os.path.join(ziel, "ergebnis.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(bericht)


def main():
    standard = os.path.join(ARTIFACTS, "_Cache", "findetest")
    ap = argparse.ArgumentParser(); sp = ap.add_subparsers(dest="cmd", required=True)
    sp.add_parser("pruefen")
    l = sp.add_parser("lauf"); l.add_argument("--ziel", default=standard); l.add_argument("--fragen")
    l.add_argument("--parallel", type=int, default=4); l.add_argument("--modell")
    w = sp.add_parser("auswertung"); w.add_argument("--ziel", default=standard)
    a = ap.parse_args()
    sys.exit({"pruefen": pruefen, "lauf": lauf, "auswertung": auswertung}[a.cmd](a) or 0)


if __name__ == "__main__":
    main()
