import Foundation

/// The seeded system exercise library and conversion rules.
///
/// Source of truth: `Resources/exercise_library.json` and `Resources/conversion_rules.json`.
/// `scripts/generate_seed_sql.mjs` turns the same files into the Supabase seed migration,
/// so ids are identical on device and in Postgres.
public enum ExerciseLibrary {
    public static let exercises: [ExerciseDefinition] = {
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode([ExerciseDefinition].self, from: resource("exercise_library"))
        } catch {
            assertionFailure("Exercise library failed to load: \(error)")
            return []
        }
    }()

    public static let conversionRules: [ConversionRule] = {
        do {
            return try JSONDecoder().decode([ConversionRule].self, from: resource("conversion_rules"))
        } catch {
            assertionFailure("Conversion rules failed to load: \(error)")
            return []
        }
    }()

    private static let byId: [UUID: ExerciseDefinition] = Dictionary(
        exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
    )

    public static func exercise(id: UUID) -> ExerciseDefinition? { byId[id] }

    public static func exercise(named name: String) -> ExerciseDefinition? {
        let lowered = name.lowercased()
        return exercises.first { $0.name.lowercased() == lowered }
            ?? exercises.first { $0.displayName?.lowercased() == lowered }
            ?? exercises.first { $0.aliases.contains { $0.lowercased() == lowered } }
    }

    private static func resource(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }
}

/// Combines the system library with the user's custom exercises.
public struct ExerciseCatalog: Sendable {
    public private(set) var all: [ExerciseDefinition]
    public var rules: [ConversionRule]
    private var index: [UUID: ExerciseDefinition]

    public init(
        system: [ExerciseDefinition] = ExerciseLibrary.exercises,
        custom: [ExerciseDefinition] = [],
        rules: [ConversionRule] = ExerciseLibrary.conversionRules
    ) {
        self.all = system + custom
        self.rules = rules
        self.index = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func exercise(id: UUID) -> ExerciseDefinition? { index[id] }

    /// Exercises offered for new choices (retired variants only resolve old history).
    public var selectable: [ExerciseDefinition] { all.filter(\.isSelectable) }

    public func search(_ query: String) -> [ExerciseDefinition] {
        // Best match first: exact name, then names that start with the query, then shorter (more basic) titles.
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        func rank(_ exercise: ExerciseDefinition) -> Int {
            let names = [exercise.name, exercise.title] + exercise.aliases
            if names.contains(where: { $0.lowercased() == needle }) { return 0 }
            if names.contains(where: { $0.lowercased().hasPrefix(needle) }) { return 1 }
            return 2
        }
        return selectable.filter { $0.matches(query) }.sorted {
            let (left, right) = (rank($0), rank($1))
            if left != right { return left < right }
            if $0.name.count != $1.name.count { return $0.name.count < $1.name.count }
            return $0.title < $1.title
        }
    }
}
