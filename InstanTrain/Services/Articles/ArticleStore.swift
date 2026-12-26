import Foundation
import Observation
import Supabase
import InstanTrainKit

/// Explainer articles. Bundled articles work offline; with a Supabase project the
/// `articles` table is loaded on top, so new articles don't need an app update.
@MainActor
@Observable
final class ArticleStore {
    private(set) var articles: [Article] = ArticleLibrary.bundled
    @ObservationIgnored private let client: SupabaseClient?
    @ObservationIgnored private var lastRefresh: Date?

    init(client: SupabaseClient?) {
        self.client = client
    }

    func refreshIfNeeded() async {
        guard let client, (lastRefresh ?? .distantPast) < .now.addingTimeInterval(-3_600) else { return }
        do {
            let response = try await client.from("articles").select().order("published_at", ascending: true).execute()
            let remote = try JSONDecoder().decode([Article].self, from: response.data)
            if !remote.isEmpty { articles = remote }
            lastRefresh = .now
        } catch {
            AppLog.network.info("Articles not refreshed, using bundled ones")
        }
    }

    func search(_ query: String) -> [Article] { ArticleLibrary.search(query, in: articles) }
    func articles(for muscle: MuscleGroup) -> [Article] { ArticleLibrary.articles(for: muscle, in: articles) }
}
