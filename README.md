# DungeonQuestGuide

Begleit-Addon für **WoW Forever** (Interface 16001), gebaut für den Steam Deck.
Es beantwortet die Frage, die das Addon [DungeonJournal](https://www.curseforge.com/wow/addons/dungeonjournal)
offen lässt: **Welche Dungeon-Quests muss ich wann und wo abholen?**

DungeonQuestGuide ist eigenständig und braucht DungeonJournal nicht. Beide laufen problemlos nebeneinander.

## Funktionen

- **Alle Dungeons inklusive der neuen von WoW Forever** (z. B. Hall of Thanes, Ruins of Lordaeron,
  Excavation Site: Wetlands, City of Dalaran, The Drowned City, Krol'dok Stronghold, Alcaz Prison,
  Blackmaw Hold).
- **Übersicht „Alle Dungeons“** (erster Eintrag der Dungeon-Auswahl): alle Dungeon-Quests in
  deinem Stufenbereich (Standard: 3 Stufen darunter bis 3 darüber, mit LT/RT oder
  `/dqg stufen 3 5` einstellbar), mit Dungeon-Namen an jeder Quest. Start erzeugt daraus eine
  **übergreifende Route**: alle Questgeber, Questziele und Abgaben aller passenden Dungeons in einer
  optimierten Reihenfolge, ohne festes Ziel am Ende.
- **Liste pro Dungeon**: alle Quests des Dungeons, sortiert nach „jetzt abholbar“, „im Questlog“,
  „Vorquest fehlt“ und „Stufe zu niedrig“. Erledigte und für deine Fraktion, Rasse oder Klasse
  unpassende Quests werden ausgeblendet.
- **Wo:** Questgeber mit Zone und Koordinaten. A (oder Linksklick) setzt einen Wegpunkt
  (Blizzard-Wegpunkt, zusätzlich TomTom, falls installiert). Ist die Quest schon im Log,
  führt der Wegpunkt zum Dungeon-Eingang bzw. nach Abschluss zum Abgabe-NPC.
- **Wann:** ab welcher Stufe die Quest annehmbar ist und welche **Vorquest** als Nächstes dran ist,
  samt Questgeber. Unten im Fenster steht die ganze Questreihe mit Status.
- **Abholliste / Tracker:** Y pinnt einen Dungeon an. Ein kleiner Tracker zeigt dann bis zu sechs
  offene Abholungen. Ein Klick auf eine Zeile setzt den Wegpunkt. X hakt eine Quest ab (ausblenden).
- **Hinweis in der Nähe:** kommst du an einem Questgeber für einen Dungeon deiner Stufe
  (oder den angepinnten) vorbei, gibt es eine Raidwarnung und einen Chat-Hinweis (Standard: 40 m).
- **Route durch alle Quests:** Start (oder der Button „Route starten“) führt dich Station für Station
  durch alle Abholungen eines Dungeons, die Questziele von Quests im Log (Gegner, Gegenstände,
  Orte – jeweils das nächstgelegene Gebiet) und fällige Abgaben von Vorquests, am Ende zum
  Dungeon-Eingang. Brauchen Dungeon-Quests mehrere Vorquests, kommen alle gleichzeitig annehmbaren
  aus allen Zweigen der Questreihe auf die Route. Die Reihenfolge ist auf kurze Wege optimiert (Weltkoordinaten, nächster Nachbar
  plus 2-opt, Kontinentwechsel werden bestraft). Nach jeder angenommenen oder abgegebenen Quest
  wird neu geplant, so dass Questreihen automatisch weitergehen. Der Wegpunkt springt selbst zur
  nächsten Station, der Tracker zeigt die Stationen der Reihe nach. Betrittst du den Dungeon, endet die Route.
- **Navigationspfeil** (ohne TomTom): zeigt Richtung und Entfernung zum aktuellen Wegpunkt bzw. zur
  nächsten Route-Station; grün = geradeaus, rot = falsche Richtung, Haken = angekommen.
  Verschiebbar, Rechtsklick blendet ihn aus, `/dqg pfeil aus` schaltet ihn ab. In Dungeons ausgeblendet.
- **Lernt mit:** sprichst du mit einem Questgeber, merkt sich das Addon dessen tatsächliche Position.
  Damit werden falsche Koordinaten aus den Daten automatisch korrigiert.

## Steuerung (Gamepad)

Unten im Fenster zeigt eine Legende die Tasten als Symbole (die Gamepad-Grafiken des Spiels,
sonst selbst gezeichnete A/B/X/Y-Knöpfe, Steuerkreuz, Schulter- und Menütasten) sowie die
Statussymbole. Maus-Hinweise erscheinen als Tooltip über der Legende.

| Taste | Aktion |
|---|---|
| Steuerkreuz hoch/runter | Quest auswählen |
| A | Wegpunkt setzen |
| X | abhaken / zurückholen |
| Y | Dungeon im Tracker anpinnen |
| LB / RB | vorheriger / nächster Dungeon |
| Steuerkreuz links/rechts | nur offene / alle Quests |
| Start | Route durch alle Quests des Dungeons (bzw. aller Dungeons deiner Stufe) starten/beenden |
| LT / RT | Stufenbereich der Übersicht kleiner / größer |
| B | schließen |

Das Fenster öffnet sich nur außerhalb des Kampfes und schließt sich beim Pull automatisch.

Tasten zum Öffnen belegen: Spielmenü → Tastenbelegung → AddOns → DungeonQuestGuide, oder per Chat:

```
/dqg bind fenster SHIFT-PADBACK
/dqg bind naechster SHIFT-PADFORWARD
/dqg bind route SHIFT-PAD4
/dqg bind skip SHIFT-PAD3
```

`naechster` setzt einen Wegpunkt zum nächstgelegenen offenen Questgeber des angepinnten Dungeons.

## Befehle

```
/dqg                 Fenster öffnen/schließen
/dqg next            Wegpunkt zum nächsten Questgeber
/dqg route [Name]    Route starten/beenden (/dqg route stop)
/dqg route alle      Route durch alle Dungeon-Quests deines Stufenbereichs
/dqg stufen 3 5      Stufenbereich der Übersicht (3 darunter, 5 darüber)
/dqg skip            Route: aktuelle Station überspringen
/dqg pin [Name]      Dungeon anpinnen (ohne Name: der gerade angezeigte)
/dqg unpin
/dqg tracker on|off
/dqg pfeil an|aus    Navigationspfeil
/dqg alerts on|off   Hinweis in der Nähe
/dqg range ZAHL      Entfernung für den Hinweis
/dqg here            aktuelle Karten-ID und Position (für Fehlermeldungen)
/dqg reset
```

## Installation

**WoWDeck (Steam Deck):** Decky → WoWDeck → „From a link“ → `https://github.com/PatrickLaabs/DungeonQuestGuide` eintragen.

Oder neueste ZIP herunterladen:
https://github.com/PatrickLaabs/DungeonQuestGuide/releases/latest/download/DungeonQuestGuide.zip
und nach `Interface/AddOns` der WoW-Forever-Installation entpacken, sodass
`Interface/AddOns/DungeonQuestGuide/DungeonQuestGuide.toc` existiert.

Ein Release entsteht durch einen Tag `v*` (z. B. `git tag v0.1.0 && git push --tags`).

## Daten

`DungeonQuestGuide/Data.lua` wird aus den Forever-Daten von
[QuestieDB](https://github.com/Questie/QuestieDB) erzeugt (Quests, Questgeber, Koordinaten,
Vorquests, deutsche Namen). Die Datei nicht von Hand bearbeiten, sondern neu erzeugen:

```
git clone --depth 1 https://github.com/Questie/QuestieDB /tmp/QuestieDB
git clone --depth 1 https://github.com/Questie/Questie /tmp/Questie
python3 -I tools/extract.py /tmp/QuestieDB /tmp/Questie DungeonQuestGuide/Data.lua
```

Nur Quests, die es auf WoW Forever gibt: Questies Quest-Blacklist
(`Database/Corrections/QuestieQuestBlacklist.lua`) wird mit den Forever-Einstellungen
ausgewertet (`Questie.IsForever = true`, Era-Inhalte, kein SoD). Damit fallen
Season-of-Discovery-Quests, entfernte Quests und Duplikate heraus. Auch diese Datei wird
nur als Daten gelesen, nicht ausgeführt.

Das Skript wendet dabei die statischen Forever-Korrekturen von QuestieDB an
(legacy → generated delta-base → traces → authored fixes), ohne Code aus QuestieDB auszuführen:
die Korrekturtabellen werden nur als Daten gelesen. Nicht angewendet werden die
fraktionsabhängigen Dynamic-Traces.

Ausgewählt werden alle Quests, die QuestieDB einem Dungeon oder Raid zuordnet, plus alle
Vorquests dieser Quests, samt Fundorten ihrer Questziele.

## Lizenz

GPLv3 (siehe `LICENSE.md`), weil die mitgelieferten Daten aus QuestieDB unter GPLv3 stehen.
