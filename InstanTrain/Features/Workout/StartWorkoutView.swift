import SwiftUI
import InstanTrainKit

/// "Was trainierst du?" – one tap starts the workout.
struct StartWorkoutView: View {
    let onStart: (WorkoutFocus) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsMuscles = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(WorkoutFocus.quickOptions) { focus in
                            focusButton(focus)
                        }
                        Button {
                            withAnimation(.snappy) { showsMuscles.toggle() }
                        } label: {
                            tile(title: "Muskel wählen", subtitle: "Eine Muskelgruppe", symbol: "scope", selected: showsMuscles)
                        }
                        .buttonStyle(.plain)
                        focusButton(.free)
                    }

                    if showsMuscles {
                        SectionLabel("Muskelgruppe")
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(MuscleGroup.allCases) { group in
                                Button(group.displayName) { onStart(.muscle(group)) }
                                    .buttonStyle(.secondary)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Was trainierst du?")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
        }
    }

    private func focusButton(_ focus: WorkoutFocus) -> some View {
        Button { onStart(focus) } label: {
            tile(title: focus.displayName, subtitle: focus.subtitle, symbol: focus.symbolName, selected: false)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Startet ein \(focus.displayName)-Training")
    }

    private func tile(title: String, subtitle: String, symbol: String, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent)
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(selected ? Theme.accent : .clear, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }
}
