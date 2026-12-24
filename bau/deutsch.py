#!/usr/bin/env python3
# Version 1 · Setzt die deutschen Texte aus bau/deutsch.txt in den Pebble-Code ein (aufgerufen von einbauen.sh).
# Aufruf:  python3 bau/deutsch.py <Pebble-Ordner>
# Aufbau von deutsch.txt:  „# Datei“, dann Paare „= englisch“ / „> deutsch“ (wie im Swift-Code, ohne äußere
# Anführungszeichen). Eine Zeile „+ neu“ dazwischen ändert auch den englischen Text.
# „~ alt“ / „> neu“ ersetzt Swift-Code statt Text (z. B. damit ein gespeichertes Wort über Sprache.wort läuft).
# „# Datei direkt“: nur deutsch einsetzen (Siri-Aktionen und Info.plist können die Sprache nicht umschalten).
import re, sys
from pathlib import Path

HIER = Path(__file__).resolve().parent
PEBBLE = Path(sys.argv[1])
fehler = []


def lesen():
    dateien, liste = {}, None
    for nr, zeile in enumerate((HIER / "deutsch.txt").read_text("utf-8").splitlines(), 1):
        if not zeile.strip() or zeile.startswith("//"):
            continue
        art, text = zeile[0], zeile[2:]
        if art == "#":
            name, _, modus = text.partition(" ")
            liste = dateien.setdefault(name, {"direkt": modus == "direkt", "paare": []})["paare"]
        elif art == "=":
            liste.append([text, text, None])
        elif art == "~":
            liste.append([text, None, None])
        elif art == "+":
            liste[-1][1] = text
        elif art == ">":
            liste[-1][2] = text
        else:
            sys.exit(f"FEHLER: deutsch.txt Zeile {nr} unverständlich: {zeile}")
    return dateien


for name, angaben in lesen().items():
    pfad = PEBBLE / name
    code = pfad.read_text("utf-8")
    fertig = []  # erst Platzhalter, damit eingesetzte Texte nicht noch einmal ersetzt werden
    # Code zuerst, dann lange vor kurzen Texten
    for alt, englisch, deutsch in sorted(angaben["paare"], key=lambda p: (p[1] is not None, -len(p[0]))):
        if deutsch is None:
            fehler.append(f"{name}: keine Übersetzung für „{alt}“")
            continue
        rand = "" if englisch is None or name.endswith(".plist") else '"'
        if f"{rand}{alt}{rand}" not in code:
            fehler.append(f"{name}: nicht gefunden: „{alt}“")
            continue
        ersatz = f"{rand}{deutsch}{rand}" if englisch is None or angaben["direkt"] else f'T("{englisch}", "{deutsch}")'
        code = code.replace(f"{rand}{alt}{rand}", f"\0{len(fertig)}\0")
        fertig.append(ersatz)
    code = re.sub("\0(\\d+)\0", lambda t: fertig[int(t[1])], code)
    pfad.write_text(code, "utf-8")

# Armband-Meldungen: alles, was BandConnection anzeigen kann, muss in Sprache.swift stehen.
band = (PEBBLE / "App/BandConnection.swift").read_text("utf-8")
bekannt = (HIER.parent / "app/Sprache.swift").read_text("utf-8")
for zeile in band.splitlines():
    if not re.search(r"\b(status|detail) = |finish\(|title: \"", zeile):
        continue
    zeile = re.sub(r'(document|record|withName:|value:)\(?\s*"[^"]*"', "", zeile)
    for text in re.findall(r'"([^"]+)"', zeile):
        if not re.search(r"[A-Z]", text) or text == "Restore Air vibration":
            continue
        if f'"{text}":' not in bekannt:
            fehler.append(f"Sprache.swift: Armband-Meldung fehlt: „{text}“")

if fehler:
    sys.exit("FEHLER beim Übersetzen:\n" + "\n".join(fehler))
print("Deutsche Texte eingesetzt.")
# Ende Version 1
