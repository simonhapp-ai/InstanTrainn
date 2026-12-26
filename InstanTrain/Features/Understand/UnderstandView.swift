import SwiftUI
import InstanTrainKit

/// "Verstehen & Bodymap": interactive body, muscle focus, search with AI answer, articles.
struct UnderstandView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var selected: DetailMuscle?
    @State private var openZone: BodyZone?
    @State private var question = ""
    @State private var askedQuestion: AskedQuestion?
    @State private var editing: MuscleGroup?
    @State private var path = NavigationPath()
    @Environment(AppModel.self) private var model

    private var previewZone: BodyZone? {
        #if DEBUG
        if let zone = model.bodyMapPreview?.zone { return BodyZone(rawValue: zone) }
        #endif
        return nil
    }

    struct AskedQuestion: Identifiable {
        let id = UUID()
        let text: String
    }

    var body: some View {
        let _ = session.store.revision
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        mapHeader
                        MuscleMapView(profile: workout.strengthProfile, height: 440,
                                      unit: session.profile.units,
                                      lines: { MuscleInsight.lines(for: $0, workout: workout, display: session.weightDisplay) },
                                      weekText: { muscle in
                                          muscle.group.map { "\(stats.sets(for: $0)) Sätze diese Woche · \(RecoveryStatus(lastTrained: stats.lastTrained[$0]).label)" }
                                      },
                                      onEdit: { editing = $0 }, selected: $selected, initialZone: previewZone,
                                      openZone: $openZone)
                    }
                    .sensoryFeedback(.selection, trigger: selected)
                    .firstStepBadge(!session.isDone(.bodyMap, photos: model.photos))
                    .onChange(of: selected) { _, group in if group != nil { session.markFirstStep(.bodyMap) } }

                    // List alternative to tapping the figure.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(BodyZone.allCases) { zone in
                                ChoiceChip(title: zone.displayName, isSelected: openZone == zone) {
                                    withAnimation(Theme.Motion.standard) {
                                        selected = nil
                                        openZone = openZone == zone ? nil : zone
                                    }
                                }
                            }
                        }
                    }

                    if let group = selected?.group {
                        MuscleFocusCard(muscle: group, stats: stats)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        Text("Tippe auf einen Muskel, um wichtige Übungen und deine Werte zu sehen.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).fontWeight(.bold)
                        TextField("Frag etwas, z. B. Wie wachsen Muskeln?", text: $question)
                            .submitLabel(.search)
                            .onSubmit(ask)
                        if !question.isEmpty {
                            Button("Fragen", action: ask).font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(12)
                    .cardSurface(corner: 14)

                    Text("Beiträge").font(.title3.weight(.semibold))
                        .padding(.trailing, 10)
                        .firstStepBadge(!session.isDone(.article, photos: model.photos))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(articles) { article in
                                NavigationLink(value: article) { ArticleCard(article: article) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Verstehen")
            .navigationDestination(for: Article.self) { article in
                ArticleView(article: article).onAppear {
                    session.markFirstStep(.article)
                    session.notifications.markRead(article)
                }
            }
            .navigationDestination(for: ExerciseDefinition.self) { ExerciseHistoryView(exercise: $0) }
            .sheet(item: $askedQuestion) { asked in AskView(question: asked.text).environment(session) }
            .sheet(item: $editing) { SessionMuscleEditor(muscle: $0).environment(session).environment(workout) }
            .task { await session.articles.refreshIfNeeded() }
            .onAppear(perform: openRequestedArticle)
            .onChange(of: model.articlePreview) { _, _ in openRequestedArticle() }
            #if DEBUG
            .onAppear {
                if let muscle = model.bodyMapPreview?.muscle { selected = DetailMuscle(rawValue: muscle) }
                if model.bodyMapPreview?.edit == true { editing = selected?.group }
            }
            #endif
        }
    }

    /// From a notification tap (or a debug preview): open that article.
    private func openRequestedArticle() {
        guard let slug = model.articlePreview else { return }
        model.articlePreview = nil
        if let article = session.articles.articles.first(where: { $0.slug == slug }) { path.append(article) }
    }

    /// Personal header: who this map belongs to and how strong they are overall.
    private var mapHeader: some View {
        let profile = workout.strengthProfile
        return HStack(spacing: 10) {
            ProfileAvatar(image: model.photos.image(for: session.user.id), name: session.profile.displayName, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.profile.displayName.map { name in
                    // German genitive: "Alex’ Kraftkarte", "Simons Kraftkarte".
                    let apostrophe = ["s", "x", "z", "ß"].contains { name.lowercased().hasSuffix($0) }
                    return apostrophe ? "\(name)’ Kraftkarte" : "\(name)s Kraftkarte"
                } ?? "Deine Kraftkarte").font(.headline)
                Text("\(profile.level.displayName) · \(StrengthMap.percentOfLimit(index: profile.strengthIndex).rounded().formatted()) % der Grenze")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var articles: [Article] {
        guard let group = selected?.group else { return session.articles.articles }
        let matching = session.articles.articles(for: group)
        return matching + session.articles.articles.filter { !matching.contains($0) }
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else { return }
        askedQuestion = AskedQuestion(text: text)
    }
}

/// "Fokus": key exercises with personal estimates and my numbers for the muscle.
struct MuscleFocusCard: View {
    let muscle: MuscleGroup
    let stats: WeekStats
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let region = Self.region(for: muscle)
        let index = workout.strengthProfile.regionIndex(region)
        let keyExercises = RecommendationEngine.rankExercises(for: .muscle(muscle), library: workout.catalog.all,
                                                             usage: workout.usage, diversify: false).prefix(3)
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("Fokus")
                    Text(muscle.displayName).font(.title2.weight(.bold))
                }
                Spacer()
                Image(systemName: muscle.symbolName).font(.title).foregroundStyle(Theme.accent)
            }
            Label(RecoveryStatus(lastTrained: stats.lastTrained[muscle]).label, systemImage: "battery.75percent")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.positive)
            HStack {
                StatTile(value: "\(stats.sets(for: muscle))", label: "Sätze (7 Tage)")
                StatTile(value: stats.lastTrained[muscle].map { DateText.relativeDay($0) } ?? "–", label: "Zuletzt")
                StatTile(value: StrengthLevel(index: index).displayName, label: "Niveau \(region.displayName)")
            }
            Divider()
            Text("Key-Übungen").font(.subheadline.weight(.semibold))
            ForEach(Array(keyExercises)) { exercise in
                NavigationLink(value: exercise) {
                    HStack {
                        Text(exercise.title).font(.subheadline)
                        Spacer()
                        Text(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))
                            .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Startwerte aus deinem Training oder deinem Kraftprofil – immer eine Schätzung.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static func region(for muscle: MuscleGroup) -> StrengthRegion {
        switch muscle {
        case .chest, .shoulders, .triceps: .push
        case .back, .biceps: .pull
        case .quads, .hamstrings, .glutes, .calves: .legs
        case .core: .core
        }
    }
}



struct ArticleCard: View {
    let article: Article

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArticleHeaderArt(category: article.category, height: 84)
            Text(article.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
            Text(article.takeaway ?? article.summary).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text("\(article.readingMinutes) min Lesezeit").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(width: 230, height: 250, alignment: .topLeading)
        .cardSurface()
        .accessibilityElement(children: .combine)
    }
}

struct ArticleView: View {
    let article: Article

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ArticleHeaderArt(category: article.category, height: 170)
                Text(article.title).font(.largeTitle.bold()).tracking(-0.5)
                Text("\(article.readingMinutes) min Lesezeit").font(.caption).foregroundStyle(.tertiary)
                MarkdownBody(blocks: article.blocks)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Renders the article blocks: takeaway box, headings, lists, **bold** inline and diagrams.
struct MarkdownBody: View {
    let blocks: [ArticleBlock]

    init(blocks: [ArticleBlock]) { self.blocks = blocks }
    init(text: String) { self.blocks = ArticleBlock.parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .takeaway(let text):
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lightbulb.fill").foregroundStyle(Theme.accent)
                        Text(inline(text)).font(.headline)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Kurz gesagt: \(text)")
                case .heading(let text):
                    Text(inline(text)).font(.title3.weight(.semibold)).padding(.top, 6)
                case .paragraph(let text):
                    Text(inline(text))
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Theme.accent)
                        Text(inline(text))
                    }
                case .numbered(let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(number).").foregroundStyle(Theme.accent).monospacedDigit()
                        Text(inline(text))
                    }
                case .visual(let visual):
                    ArticleVisualView(visual: visual).padding(.vertical, 4)
                }
            }
        }
        .font(.body)
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}

/// Search popup: matching articles + a short AI answer (if available).
struct AskView: View {
    let question: String
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var answer: ExplainAnswer?
    @State private var message: String?
    @State private var isLoading = false

    var body: some View {
        let matches = session.articles.search(question)
        NavigationStack {
            List {
                Section {
                    Text(question).font(.headline)
                }
                Section {
                    if isLoading {
                        HStack { ProgressView(); Text("Denkt nach …").foregroundStyle(.secondary) }
                    } else if let answer {
                        Text(answer.answer)
                        ForEach(answer.related, id: \.self) { title in
                            if let article = session.articles.articles.first(where: { $0.title == title }) {
                                NavigationLink(value: article) { Label(article.title, systemImage: "book") }
                            }
                        }
                    } else if let message {
                        Text(message).foregroundStyle(.secondary)
                    }
                } header: {
                    Label("KI-Antwort", systemImage: "sparkles")
                } footer: {
                    Text("Kurze Erklärung von Gemini – keine medizinische Beratung.")
                }
                Section("Passende Beiträge") {
                    if matches.isEmpty { Text("Kein passender Beitrag gefunden.").foregroundStyle(.secondary) }
                    ForEach(matches) { article in
                        NavigationLink(value: article) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(article.title)
                                Text(article.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .themedList()
            .navigationTitle("Vorschläge")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Article.self) { ArticleView(article: $0) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        guard session.gemini.isAvailable else {
            message = "Die KI-Antwort gibt es mit einem Konto. Die passenden Beiträge findest du unten."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            answer = try await session.gemini.explain(question, articleTitles: session.articles.articles.map(\.title))
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Die KI ist gerade nicht verfügbar."
        }
    }
}
