import SwiftUI

/// Provider details (§ 5 DDG, § 18 Abs. 2 MStV) – the same as in the provider's other apps.
enum Impressum {
    static let business = "Simon Happ Social Media"
    static let owner = "Simon Happ"
    static let street = "Henners Hof 13"
    static let city = "21217 Seevetal"
    static let email = "simon.happ@gmx.de"
    static let date = "Dezember 2026"

    static let sections: [(title: String, rows: [(label: String, value: String)])] = [
        ("Angaben gemäß § 5 DDG", [
            ("Betreiber", business),
            ("Inhaber", owner),
            ("Anschrift", "\(street)\n\(city)"),
        ]),
        ("Kontakt", [("E-Mail", email)]),
        ("Verantwortlich für den Inhalt gemäß § 18 Abs. 2 MStV", [
            ("Name", owner),
            ("Anschrift", "\(street), \(city)"),
        ]),
        ("Haftungsausschluss", [
            ("Training", "Die App gibt allgemeine Trainingshinweise und Schätzungen (z. B. Startgewichte). Sie ersetzen keine ärztliche oder trainerische Beratung. Trainiere im Rahmen deiner Gesundheit und hol dir bei Beschwerden ärztlichen Rat."),
            ("KI-Inhalte", "Von der KI erkannte Übungen und Antworten werden automatisch erstellt, als Vorschlag gezeigt und können Fehler enthalten."),
        ]),
    ]
}

struct ImpressumView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Impressum.sections, id: \.title) { section in
                    Card {
                        Text(section.title).font(.headline)
                        ForEach(section.rows, id: \.label) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.label).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                Text(row.value).font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                Text("Stand: \(Impressum.date)").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Impressum")
        .navigationBarTitleDisplayMode(.inline)
    }
}
