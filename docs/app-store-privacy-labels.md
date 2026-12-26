# App Store Connect – App-Datenschutz (InstanTrain 1.0)

Zum Durchklicken unter **App Store Connect → InstanTrain → App-Datenschutz → Los geht's**.
Grundlage: `PrivacyInfo.xcprivacy`, Supabase-Tabellen, Gemini-Edge-Function, `ProductAnalytics` (Stand 4. Dez. 2026).

## 1. „Sammeln Sie oder Ihre Drittanbieter Daten aus dieser App?“
**Ja, wir erfassen Daten aus dieser App.**

## 2. Datentypen ankreuzen

| Kategorie | Datentyp | Warum |
|---|---|---|
| Kontaktinformationen | **Name** | Anzeigename im Profil („Hi Alex“), wird mit dem Konto synchronisiert |
| Kontaktinformationen | **E-Mail-Adresse** | Konto (E-Mail, Apple, Google) |
| Gesundheit und Fitness | **Gesundheit** | Körpergewicht, Größe, Geschlecht/Geburtsjahr fürs Kraftprofil, Verletzungen, tägliches Befinden (Check-in), von Hand eingetragener Schlaf |
| Gesundheit und Fitness | **Fitness** | Workouts, Sätze, Gewichte, Läufe/Sporteinheiten, Trainingspläne |
| Benutzerinhalte | **Fotos oder Videos** | Maschinenfoto geht – nur mit Einwilligung, verpixelt – an Gemini (Google) |
| Benutzerinhalte | **Andere Benutzerinhalte** | Eigene Übungen; diktierte Texte gehen an Gemini |
| Identifikatoren | **Benutzer-ID** | Konto-ID (UUID) für den Sync |

**Nicht** ankreuzen: Standort, Finanzen, Kontakte, Browserverlauf, Suchverlauf, Kaufhistorie,
Nutzungsdaten, Diagnose, Geräte-ID, Audio (es geht nur Text raus, nie Audio), sensible Daten.
Apple-Health-Daten (Schritte, Schlaf) bleiben auf dem Gerät → zählen nicht als erfasst.
Analytics ist rein lokal (nur Debug-Log) → keine Nutzungsdaten.

## 3. Pro Datentyp beantworten

| Datentyp | Zweck | Mit Identität verknüpft? | Tracking? |
|---|---|---|---|
| Name | App-Funktionalität | Ja | Nein |
| E-Mail-Adresse | App-Funktionalität | Ja | Nein |
| Gesundheit | App-Funktionalität | Ja | Nein |
| Fitness | App-Funktionalität | Ja | Nein |
| Fotos oder Videos | App-Funktionalität | Nein | Nein |
| Andere Benutzerinhalte | App-Funktionalität | Ja (eigene Übungen hängen am Konto) | Nein |
| Benutzer-ID | App-Funktionalität | Ja | Nein |

Bei „Zweck“ immer nur **App-Funktionalität** wählen – keine Analyse, keine Werbung, keine Personalisierung durch Dritte.

## Ergebnis im Store
- **Nicht zum Tracking verwendet**
- **Mit dir verknüpfte Daten:** Gesundheit & Fitness, Kontaktinformationen, Benutzerinhalte, Identifikatoren
- **Nicht mit dir verknüpft:** Benutzerinhalte (Fotos)

## Hinweise
- Ohne Konto („Ohne Konto weiter“) bleibt alles lokal – die Labels gelten trotzdem, weil sie das Maximum beschreiben.
- Das Privacy-Manifest (`PrivacyInfo.xcprivacy`) enthält dieselben Datentypen (Name, Fotos und Benutzer-ID am 4. Dez. 2026 ergänzt).
- Ändert sich etwas (neue Datentypen, Analytics-Dienst), Labels und `PrivacyPolicy.version` gemeinsam anpassen.
