# InstanTrain – Designprinzipien

Stand: 3. Dezember 2026. Gilt für alle neuen Screens. Quelle der Werte ist immer `Theme`
(`InstanTrain/Core/DesignSystem/DesignSystem.swift`) – keine lokalen Farben, Radien oder Kurven.

## Grundhaltung

* **Duolingo/Yazio, leicht comic:** flache Farben, kräftige Konturen, jede Taste ist ein 3D-Schlüssel
  mit dunklerer Unterkante. Keine Verläufe, keine Glow-Schatten, keine generischen „KI-Icons“.
* **Markenorange** für Aktionen, Streak und das, was gerade trainiert wird. **Blau** (`Theme.training`)
  für Training und Verlauf, **Grün** (`Theme.positive`) für Erledigtes, **Gold** für Bestleistungen.
* Jeder Screen muss in **hell und dunkel** gleich gut lesbar sein – nach jeder UI-Änderung beide
  Varianten rendern (`-uiPreview …`) und ansehen.

## Icons (`IconTile`, `ExerciseIcon`)

Ein Icon ist ein kleines 3D-Plättchen, kein bloßes Glyph:

| Ebene | Hell | Dunkel |
| --- | --- | --- |
| Unterkante (versetzt um 7 % der Größe) | Farbton abgedunkelt (`tint.edge(0.45)`, 55 %) | Farbton selbst, 55 % – sonst verschwindet sie auf Schwarz |
| Fläche | Kartenfarbe + Farbton 20 % | Kartenfarbe + Farbton 34 % |
| Kontur | – | 1 pt Farbton 50 % |
| Glanzlicht | weiße Kapsel oben links, 35 % | 28 % |
| Symbol | SF Symbol, fett, 50 % der Größe, in der Farbe | gleich |
| „Extrusion“ | dunklere Kopie 4,5 % tiefer (`tint.edge(0.4)`) | Schwarz 55 % – mehr Kontrast auf dunklem Grund |

Regeln:

* **Farbe = Bedeutung**, immer aus `Theme`: Brust orange, Rücken blau, Schultern gold, Arme
  orange-rot, Beine grün, Rumpf dunkelgrün (`MuscleGroup.tint`), Schlaf `Theme.night`.
* **Übungs-Icons** (`ExerciseIcon`): Figur nach Bewegung (`ExerciseDefinition.iconSymbol` – Drücken,
  Ziehen, Rudern, Beugen, Heben …), Farbe nach Muskelgruppe, **Geräte-Badge** unten rechts
  (Maschine ⚙︎, Kabelzug, Langhantel, Körpergewicht) – so unterscheiden sich Übungen derselben
  Bewegung. Hat der Nutzer ein eigenes Foto der Maschine, ersetzt es das Icon (`ExerciseThumb`).
* Größen: 34 pt in Tasten, 36–40 pt in Zeilen, 48–52 pt in Karten. Mindestens 44 pt Tippfläche um das Icon.
* Zweifarbige Symbole nur über `accent` (z. B. Mond + Sterne) – nie Verläufe.
* Icons sind dekorativ (`accessibilityHidden`); die Bedeutung steht immer im Text daneben.

## Muskelgrafik (`MuscleGroupGraphic`)

* Dieselbe Athletenfigur wie die Körperkarte (`DetailFigure`), aber im **Comic-Stil**
  (`style: .comic`): 4 pt Silhouette und 1,5 pt Muskelkonturen in `Theme.bodyInk`, runde Linienenden.
* **Farben wie gewohnt:** trainierte Hauptmuskeln Markenorange, Hilfsmuskeln Orange 40 %, alles
  andere `Theme.bodyBase`. Keine Legende – die Namen stehen als Chips daneben (`MuscleChips`).
* **Feine Muskeln, nicht Gruppen:** `DetailMuscle.trained(by:)` wählt die Teilmuskeln der Bewegung
  (Reverse Flys → hintere Schulter, Schrägbank → obere Brust). Die Seite folgt den Hauptmuskeln
  (`DetailMuscle.side(showing:)`), der Ausschnitt dem Körperteil (Oberkörper/Unterkörper größer).
* Die Erklärung daneben ist ein Satz für Menschen ohne Anatomiebuch (`DetailMuscle.plainExplanation`).

## Trainingsfläche (Heute während eines Trainings)

Drei Blöcke, sonst nichts:

1. **Übung** (`ExerciseFocusCard`): links Name, „wo“ (Gerät oder eigenes Foto + Setup wie
   „Life Fitness · Sitz 4“), Erklärung und Muskel-Chips; rechts die Muskelgrafik. Darunter drei
   gleich große Tasten: **Wechseln · Einsprechen · Fotografieren**. Derselbe Block zeigt an Ort und
   Stelle die Alternativen, das Zuhören, das Lesen des Fotos und den Vorschlag – kein Pop-up.
   **Wechseln**: die Alternativen als Raster, das die Breite füllt und nach unten wächst (Kacheln mit
   Bild, Name, Startwert; zuletzt „Alle Übungen“). **Fotografieren**: der Block selbst wird zum
   Kamerafeld (Rahmen-Ecken, großer Auslöser, „Aus Fotos“, „Abbrechen“) – kein Vollbild-Picker.
   Die Frage, ob die KI das Foto sehen darf, steht einmal im Block („Erlauben“ / „Nur auf dem Gerät“).
2. **Satz** (`SetCard`): „Satz 1 von 3“ mit Punkten, Chip mit **demselben Satz vom letzten Mal**
   („27. Nov.: 65 × 10“), Zeile **„Neuer PR-Vorschlag“** (schlägt die beste letzte Leistung) bzw.
   **„Ziel heute“** – ein Tipp übernimmt sie –, zwei Werte mit „Vorher“, ein Knopf
   „✓ Satz 1 abschließen · 65 × 10“. Ohne Verlauf sagt der Chip, woher der Start kommt
   (umgerechnet / aus deinen Angaben · geschätzt). Alles Weitere steckt im „…“-Menü.
   **Nie mehr Sätze als geplant**: nach dem letzten Satz geht es von selbst zur nächsten offenen
   Übung – oben eine leise Zeile „✓ Bankdrücken geschafft · 3 Sätze“ (Pokal bei neuem Bestwert),
   die Pause läuft weiter, die Ansicht springt nach oben. Zurück auf einer fertigen Übung:
   „3 von 3 geschafft“ und „Weiter: …“. Ein Satz mehr nur bewusst über „…“ → „Satz dazu“.
3. **Nächste Übung** (`NextExerciseCard`): ein Tipp wechselt; Übersicht „Übung 2 von 5“ und „+ Übung“.

## Obere Leiste

* Streak und Kraftentwicklung sind eigene kleine 3D-Kapseln (`.toolbarKey`: Kartenfläche, 2-pt-Rand,
  dunklere Unterkante) – nie in der Glas-Kapsel von iOS 26, dort werden sie abgeschnitten und getönt.
* Flamme orange mit dunklerer „Extrusion“, wenn heute gezählt; grau, solange heute offen ist.

## Bewegung

* Nur `Theme.Motion` (`standard`, `focus`, `flip`, `step`); Reduce Motion → Überblenden.
* Feiern bleibt kurz und blockiert nie: PR-Kapsel springt kurz, Haptik bei neuem Bestwert.
