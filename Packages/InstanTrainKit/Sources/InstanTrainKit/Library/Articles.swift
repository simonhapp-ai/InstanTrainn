import Foundation

/// A short explainer article ("Verstehen"). Shipped in the app and mirrored in the
/// Supabase `articles` table, so new articles can be published without an app update.
public struct Article: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var slug: String
    public var title: String
    public var summary: String
    public var body: String
    public var tags: [String]
    public var muscleGroups: [MuscleGroup]
    public var readingMinutes: Int

    public init(id: UUID, slug: String, title: String, summary: String, body: String, tags: [String],
                muscleGroups: [MuscleGroup], readingMinutes: Int) {
        self.id = id
        self.slug = slug
        self.title = title
        self.summary = summary
        self.body = body
        self.tags = tags
        self.muscleGroups = muscleGroups
        self.readingMinutes = readingMinutes
    }

    enum CodingKeys: String, CodingKey {
        case id, slug, title, summary, body, tags
        case muscleGroups = "muscle_groups"
        case readingMinutes = "reading_minutes"
    }

    /// Simple relevance score for search (title > summary > tags > body).
    public func relevance(for query: String) -> Int {
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
        guard !words.isEmpty else { return 0 }
        var score = 0
        for word in words {
            if title.lowercased().contains(word) { score += 5 }
            if summary.lowercased().contains(word) { score += 3 }
            if tags.contains(where: { $0.lowercased().contains(word) }) { score += 3 }
            if muscleGroups.contains(where: { $0.displayName.lowercased().contains(word) }) { score += 3 }
            if body.lowercased().contains(word) { score += 1 }
        }
        return score
    }
}

public enum ArticleLibrary {
    public static let bundled: [Article] = {
        guard let url = Bundle.module.url(forResource: "articles", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let articles = try? JSONDecoder().decode([Article].self, from: data)
        else {
            assertionFailure("Articles failed to load")
            return []
        }
        return articles
    }()

    public static func search(_ query: String, in articles: [Article] = bundled, limit: Int = 5) -> [Article] {
        articles
            .map { ($0, $0.relevance(for: query)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    public static func articles(for muscle: MuscleGroup, in articles: [Article] = bundled) -> [Article] {
        articles.filter { $0.muscleGroups.contains(muscle) }
    }
}

// MARK: - Categories and structured blocks

/// Article family – drives the header illustration. Derived from the tags, so the
/// Supabase `articles` table needs no extra column.
public enum ArticleCategory: String, CaseIterable, Sendable, Hashable {
    case hypertrophie, progression, regeneration, ernaehrung, technik, ausdauer

    public var displayName: String {
        switch self {
        case .hypertrophie: "Muskelaufbau"
        case .progression: "Progression"
        case .regeneration: "Erholung"
        case .ernaehrung: "Ernährung"
        case .technik: "Technik"
        case .ausdauer: "Ausdauer"
        }
    }

    public var symbol: String {
        switch self {
        case .hypertrophie: "figure.strengthtraining.traditional"
        case .progression: "chart.line.uptrend.xyaxis"
        case .regeneration: "moon.zzz.fill"
        case .ernaehrung: "fork.knife"
        case .technik: "scope"
        case .ausdauer: "figure.run"
        }
    }

    /// Tag spellings that map to a category (first match in the tag list wins).
    static let tagAliases: [String: ArticleCategory] = [
        "hypertrophie": .hypertrophie, "muskelaufbau": .hypertrophie,
        "progression": .progression,
        "regeneration": .regeneration, "erholung": .regeneration, "schlaf": .regeneration,
        "ernährung": .ernaehrung, "ernaehrung": .ernaehrung,
        "technik": .technik, "übungen": .technik,
        "ausdauer": .ausdauer, "cardio": .ausdauer,
    ]
}

/// A small diagram rendered inside an article (written as `::: visual <name>` in the body).
public enum ArticleVisual: String, CaseIterable, Sendable, Hashable {
    case doubleProgression = "double-progression"
    case repRange = "rep-range"
    case rir
    case weeklyVolume = "weekly-volume"
    case supercompensation
    case proteinTiming = "protein-timing"
    case energyBalance = "energy-balance"
    case cardioZones = "cardio-zones"
    case failureCurve = "failure-curve"
    case repsPercent = "reps-percent"
    case goalDose = "goal-dose"
}

/// One rendered piece of an article body. Bodies are a tiny Markdown subset plus
/// `> key takeaway` and `::: visual <name>`; unknown visuals are skipped, so older app
/// versions can read articles published later.
public enum ArticleBlock: Hashable, Sendable {
    case takeaway(String)
    case heading(String)
    case paragraph(String)
    case bullet(String)
    case numbered(Int, String)
    case visual(ArticleVisual)

    public static func parse(_ body: String) -> [ArticleBlock] {
        body.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasPrefix(":::") {
                let parts = trimmed.dropFirst(3).split(separator: " ").map(String.init)
                guard parts.count == 2, parts[0] == "visual", let visual = ArticleVisual(rawValue: parts[1]) else { return nil }
                return .visual(visual)
            }
            if trimmed.hasPrefix("> ") { return .takeaway(String(trimmed.dropFirst(2))) }
            if trimmed.hasPrefix("### ") { return .heading(String(trimmed.dropFirst(4))) }
            if trimmed.hasPrefix("- ") { return .bullet(String(trimmed.dropFirst(2))) }
            if let dot = trimmed.firstIndex(of: "."), let number = Int(trimmed[..<dot]),
               trimmed[trimmed.index(after: dot)...].hasPrefix(" ") {
                return .numbered(number, String(trimmed[trimmed.index(dot, offsetBy: 2)...]))
            }
            return .paragraph(trimmed)
        }
    }
}

public extension Article {
    var category: ArticleCategory {
        for tag in tags {
            if let category = ArticleCategory.tagAliases[tag.lowercased()] { return category }
        }
        return .hypertrophie
    }

    var blocks: [ArticleBlock] { ArticleBlock.parse(body) }

    /// The key takeaway (first `> ` line), shown on cards and at the top of the article.
    var takeaway: String? {
        for block in blocks { if case .takeaway(let text) = block { return text } }
        return nil
    }
}
