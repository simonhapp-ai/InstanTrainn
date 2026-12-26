import SwiftUI
import InstanTrainKit

/// Profile (top-right on Home): photo, numbers, program, personal data, strength, settings.
/// Built from the design system: cards, 3D keys, coloured icon tiles.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false
    @State private var isEditingPhoto = false
    @State private var deleteError: String?
    @State private var previewPage: String?

    var body: some View {
        let _ = session.store.revision
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    numbers
                    NavigationLink { GoalEditView() } label: { programCard }
                        .buttonStyle(.plain)
                    menu("Du") {
                        ProfileMenuRow(symbol: "person.text.rectangle.fill", color: Theme.accent, title: "Persönliche Daten") { PersonalDataView() }
                        ProfileMenuRow(symbol: "bolt.heart.fill", color: Theme.negative, title: "Kraft & Ausdauer",
                                       value: workout.strengthProfile.level.displayName) { StrengthProfileView() }
                        ProfileMenuRow(symbol: "questionmark.circle.fill", color: Theme.gold, title: "Woher kommen deine Werte?") { StrengthOriginView() }
                        ProfileMenuRow(symbol: "hourglass", color: Theme.positive, title: "Bio-Age-Rechner") { BioAgeView() }
                        Button {
                            dismiss()
                            model.isOnboardingReplayPresented = true
                        } label: {
                            ProfileMenuLabel(symbol: "arrow.counterclockwise", color: Theme.training, title: "Fragen neu beantworten")
                        }
                        .buttonStyle(.plain)
                    }
                    menu("App") {
                        ProfileMenuRow(symbol: "gearshape.fill", color: Color.gray, title: "Einstellungen") { SettingsListView() }
                        ProfileMenuRow(symbol: "hand.raised.fill", color: Theme.training, title: "Datenschutz",
                                       value: "Version \(PrivacyPolicy.version)") { PrivacyPolicyView() }
                        ProfileMenuRow(symbol: "building.columns.fill", color: Color.gray, title: "Impressum") { ImpressumView() }
                    }
                    account
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Profil")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            #if DEBUG
            .navigationDestination(isPresented: Binding(get: { previewPage != nil }, set: { if !$0 { previewPage = nil } })) {
                switch previewPage {
                case "goal": GoalEditView()
                case "personal": PersonalDataView()
                default: SettingsListView()
                }
            }
            .onAppear {
                if let page = model.profilePreviewPage { model.profilePreviewPage = nil; previewPage = page }
            }
            #endif
            .sheet(isPresented: $isEditingPhoto) {
                NavigationStack {
                    ScrollView {
                        ProfilePhotoPicker(userId: session.user.id, name: session.profile.displayName).padding()
                    }
                    .background(Theme.background)
                    .navigationTitle("Profilfoto")
                    .navigationBarTitleDisplayMode(.inline)
                    .doneButton()
                }
            }
            .confirmationDialog("Konto löschen?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Konto und alle Daten löschen", role: .destructive) {
                    Task {
                        do { try await model.deleteAccount() } catch { deleteError = error.localizedDescription }
                    }
                }
            } message: {
                Text("Alle Trainings, Pläne, Check-ins und Gewichtsdaten werden dauerhaft gelöscht – auf diesem Gerät und in der Cloud. Das lässt sich nicht rückgängig machen.")
            }
        }
    }

    // MARK: Header

    private var header: some View {
        let profile = session.profile
        return VStack(spacing: 10) {
            Button { isEditingPhoto = true } label: {
                ProfileAvatar(image: model.photos.image(for: session.user.id), name: profile.displayName, size: 104)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Theme.accent, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.cardBackground, lineWidth: 3))
                            .offset(x: 4, y: 4)
                    }
                    .firstStepBadge(!session.isDone(.photo, photos: model.photos))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profilfoto ändern")
            Text(profile.displayName ?? "Dein Profil").font(.title2.weight(.heavy))
            Text(session.user.isLocalOnly ? "Lokales Profil – Daten bleiben auf diesem Gerät" : (session.user.email ?? "Mit Konto"))
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                pill(profile.goalPhase.displayName, symbol: "flag.fill")
                if let experience = profile.experience { pill(experience.quickName, symbol: "chart.bar.fill") }
                if !session.user.isLocalOnly { pill("Sync an", symbol: "icloud.fill") }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .cardSurface()
    }

    private func pill(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.heavy))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.accentSoft, in: Capsule())
    }

    private var numbers: some View {
        let workouts = session.workoutRepository.completedWorkouts().count
        let streak = session.dailyStreak().count
        return HStack(spacing: 10) {
            number("\(workouts)", workouts == 1 ? "Training" : "Trainings", symbol: "dumbbell.fill", color: Theme.training)
            number("\(streak)", streak == 1 ? "Tag Streak" : "Tage Streak", symbol: "flame.fill", color: Theme.accent)
            number(workout.strengthProfile.level.displayName, "Kraftlevel", symbol: "bolt.fill", color: Theme.gold)
        }
    }

    private func number(_ value: String, _ label: String, symbol: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(color)
            Text(value).font(.headline.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .cardSurface(corner: 16)
        .accessibilityElement(children: .combine)
    }

    // MARK: Program

    private var programCard: some View {
        let profile = session.profile
        return HStack(spacing: 14) {
            Image(systemName: "target").font(.title2.weight(.bold)).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                SectionLabel("Aktuelles Programm")
                Text("Ziel: \(profile.goalPhase.displayName)").font(.headline)
                Text([profile.goalPhaseStartedAt.map { "Seit \(DateText.day($0))" },
                      profile.goalEndDate.map { "bis \(DateText.day($0))" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let plan = session.plans.currentPlan() {
                    Text("\(plan.name) · \(plan.days.count)× pro Woche").font(.caption.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .cardSurface(highlighted: true)
        .contentShape(Rectangle())
    }

    // MARK: Menu + account

    private func menu<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title).padding(.leading, 4)
            VStack(spacing: 0) { rows() }
                .padding(.vertical, 4)
                .cardSurface()
        }
    }

    private var account: some View {
        VStack(spacing: 12) {
            Button {
                Task { await model.signOut() }
            } label: {
                Label("Abmelden", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .buttonStyle(.chunky(.neutral, size: .large))
            Button("Konto löschen", role: .destructive) { isConfirmingDelete = true }
                .font(.subheadline.weight(.semibold))
            if let deleteError { Text(deleteError).font(.footnote).foregroundStyle(.secondary) }
            Text("\(model.configuration.appName) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.top, 4)
    }
}

/// One menu row: coloured icon tile, title, optional value, chevron.
struct ProfileMenuLabel: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Spacer(minLength: 4)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Image(systemName: "chevron.right").font(.caption.weight(.heavy)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct ProfileMenuRow<Destination: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink { destination() } label: {
            ProfileMenuLabel(symbol: symbol, color: color, title: title, value: value)
        }
        .buttonStyle(.plain)
    }
}

/// Goal phase, program end, desired weight and nutrition targets.
struct GoalEditView: View {
    @Environment(SessionServices.self) private var session

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CardSection("Programm") {
                    PhaseSlider(phase: Binding(
                        get: { session.profile.goalPhase },
                        set: { phase in session.updateProfile { $0.goalPhase = phase; $0.goalPhaseStartedAt = .now } }
                    ))
                    CardRow(title: "Bis", showsDivider: false) {
                        DatePicker("Bis", selection: Binding(
                            get: { session.profile.goalEndDate ?? Calendar.current.date(byAdding: .weekOfYear, value: 12, to: .now)! },
                            set: { date in session.updateProfile { $0.goalEndDate = date } }
                        ), in: Date.now..., displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, DateText.locale)
                    }
                }

                SportsSection()

                CardSection("Körpergewicht") {
                    CardRow(title: "Jetzt") {
                        Text(session.latestBodyWeight.map(session.weightDisplay.bodyWeight) ?? "–").foregroundStyle(.secondary)
                    }
                    DecimalWeightField(label: "Wunschgewicht", kilograms: session.profile.targetWeightKg,
                                       unit: session.profile.units) { kg in
                        session.updateProfile { $0.targetWeightKg = kg }
                    }
                    Text("Dein Körpergewicht hilft bei realistischen Startgewichten für Körpergewichtsübungen.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

            }
            .padding()
        }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Programm anpassen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Body weight with decimals ("75,5"), kept in kilograms. Typing isn't reformatted mid-way.
struct DecimalWeightField: View {
    let label: String
    let kilograms: Double?
    let unit: WeightUnit
    let onChange: (Double?) -> Void
    @State private var text = ""
    @State private var didLoad = false

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 100)
                .accessibilityLabel(label)
                .onChange(of: text) { _, value in
                    let kg = Double(value.replacingOccurrences(of: ",", with: ".")).map(unit.toKilograms)
                    if value.isEmpty { onChange(nil) } else if let kg, (30...300).contains(kg) { onChange(kg) }
                }
            Text(unit.symbol).foregroundStyle(.secondary)
        }
        .font(.body.weight(.semibold))
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            text = kilograms.map { unit.fromKilograms($0).formatted(.number.precision(.fractionLength(0...1)).locale(DateText.locale)) } ?? ""
        }
    }
}

struct PersonalDataView: View {
    @Environment(SessionServices.self) private var session
    @State private var isLoggingWeight = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CardSection("Über dich") {
                    TextField("Name", text: Binding(
                        get: { session.profile.displayName ?? "" },
                        set: { value in session.updateProfile { $0.displayName = value.isEmpty ? nil : value } }
                    ))
                    .font(.title3.weight(.heavy))
                    .padding(12)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    TileChoice(options: Sex.allCases, title: \.displayName, selection: Binding(
                        get: { session.profile.sex }, set: { value in session.updateProfile { $0.sex = value } }))
                    IntegerField(label: "Geburtsjahr", unit: "", value: session.profile.birthYear, range: 1920...2015) { value in
                        session.updateProfile { $0.birthYear = value }
                    }
                    IntegerField(label: "Größe", unit: "cm", value: session.profile.heightCm.map { Int($0) }, range: 120...230) { value in
                        session.updateProfile { $0.heightCm = value.map(Double.init) }
                    }
                    Text("Geschlecht, Gewicht und Erfahrung helfen, Startgewichte realistisch zu schätzen.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                CardSection("Erfahrung") {
                    TileChoice(options: ExperienceLevel.allCases, title: \.displayName, selection: Binding(
                        get: { session.profile.experience }, set: { value in session.updateProfile { $0.experience = value } }))
                }
                CardSection("Körpergewicht") {
                    if let weight = session.latestBodyWeight {
                        CardRow(title: "Aktuell") { Text(session.weightDisplay.bodyWeight(weight)).foregroundStyle(.secondary) }
                    }
                    Button { isLoggingWeight = true } label: { Label("Gewicht eintragen", systemImage: "scalemass.fill") }
                        .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                }
                CardSection("Einschränkungen") {
                    FlowLayout {
                        ForEach(Injury.allCases) { injury in
                            let selected = session.profile.injuries?.contains(injury) ?? false
                            ChoiceChip(title: injury.displayName, isSelected: selected) {
                                session.updateProfile { profile in
                                    var list = profile.injuries ?? []
                                    if selected { list.removeAll { $0 == injury } } else { list.append(injury) }
                                    profile.injuries = list
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Persönliche Daten")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isLoggingWeight) { LogBodyWeightView().presentationDetents([.height(280)]) }
    }
}

struct IntegerField: View {
    let label: String
    let unit: String
    let value: Int?
    var range: ClosedRange<Int> = 1...20_000
    let onChange: (Int?) -> Void

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: Binding(
                get: { value.map { String($0) } ?? "" },
                set: { text in
                    let number = Int(text.filter(\.isNumber))
                    onChange(number.flatMap { range.contains($0) ? $0 : nil })
                }
            ))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .font(.body.weight(.heavy))
            .monospacedDigit()
            .frame(maxWidth: 100)
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SettingsListView: View {
    @Environment(SessionServices.self) private var session
    @State private var notificationSettings: NotificationSettings?
    @AppStorage(LiveActivityController.enabledKey) private var liveActivityEnabled = false
    /// Same key as `ExerciseChangeFlow.photoConsentKey` (false until the user allows it).
    @AppStorage(ExerciseChangeFlow.photoConsentKey) private var aiMachinePhotos = false
    @State private var healthMessage: String?
    @State private var notificationMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                CardSection("Einheiten") {
                    SegmentTiles(options: WeightUnit.allCases, title: \.symbol, selection: Binding(
                        get: { session.profile.units }, set: { unit in session.updateProfile { $0.units = unit } }))
                }

                CardSection("Apple Health") {
                    if session.health.isAvailable {
                        Button {
                            Task {
                                do {
                                    try await session.health.requestAuthorization()
                                    session.analytics.track(.healthkitConnected)
                                    healthMessage = "Schritte und Schlaf erscheinen jetzt auf Home."
                                } catch {
                                    healthMessage = "Apple Health konnte nicht verbunden werden."
                                }
                            }
                        } label: {
                            Label(session.health.hasRequestedAuthorization ? "Apple Health verbunden" : "Apple Health verbinden",
                                  systemImage: "heart.fill")
                        }
                        .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                    } else {
                        Text("Apple Health ist auf diesem Gerät nicht verfügbar.").foregroundStyle(.secondary)
                    }
                    if let healthMessage { Text(healthMessage).font(.footnote).foregroundStyle(.secondary) }
                    Text("Gelesen werden nur Schritte und Schlaf. Die Daten bleiben auf deinem Gerät und werden nie für Werbung oder Analysen genutzt. Den Zugriff änderst du jederzeit in der Health-App.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                CardSection("Maschinenfotos") {
                    CardRow(title: "KI darf Fotos ansehen", showsDivider: false) {
                        Toggle("KI darf Maschinenfotos ansehen", isOn: $aiMachinePhotos)
                            .labelsHidden()
                            .tint(Theme.accent)
                    }
                    Text("Nur wenn das Schild nicht reicht: Das Foto geht verkleinert und mit unkenntlichen Gesichtern an Google Gemini und wird nicht gespeichert. Aus: Erkannt wird nur auf deinem Gerät, an die KI geht höchstens der gelesene Text.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                CardSection("Sperrbildschirm") {
                    CardRow(title: "Live-Aktivität im Training", showsDivider: false) {
                        Toggle("Live-Aktivität im Training", isOn: $liveActivityEnabled).labelsHidden().tint(Theme.accent)
                    }
                    Text("Sätze abhaken, Gewichte ändern und die Pause sehen – direkt auf dem Sperrbildschirm, nur während eines Trainings.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                CardSection("Benachrichtigungen") {
                    CardRow(title: "Benachrichtigungen", showsDivider: notificationSettings != nil) {
                        Toggle("Benachrichtigungen", isOn: Binding(
                            get: { notificationSettings != nil },
                            set: { on in Task { await setNotifications(on) } }
                        ))
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    if let settings = notificationSettings {
                        ForEach(NotificationKind.allCases) { kind in
                            CardRow(title: kind.displayName, subtitle: kind.detail, showsDivider: true) {
                                Toggle(kind.displayName, isOn: Binding(
                                    get: { settings.enabled.contains(kind) },
                                    set: { on in update { if on { $0.enabled.insert(kind) } else { $0.enabled.remove(kind) } } }
                                ))
                                .labelsHidden()
                                .tint(Theme.accent)
                            }
                        }
                        CardRow(title: "Check-in um \(settings.morningHour):00 Uhr", showsDivider: true) {
                            Stepper("Check-in-Uhrzeit", value: Binding(get: { settings.morningHour }, set: { hour in update { $0.morningHour = hour } }),
                                    in: 6...11).labelsHidden()
                        }
                        CardRow(title: "Training um \(settings.trainingHour):00 Uhr", showsDivider: false) {
                            Stepper("Trainings-Uhrzeit", value: Binding(get: { settings.trainingHour }, set: { hour in update { $0.trainingHour = hour } }),
                                    in: 12...20).labelsHidden()
                        }
                    }
                    Text(notificationMessage ?? "Höchstens zwei am Tag, nie nachts. Erledigtes wird nicht erinnert – hast du schon trainiert oder eingecheckt, kommt nichts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                CardSection("Synchronisierung") {
                    SyncStatusLabel(status: session.sync.status)
                    if !session.user.isLocalOnly {
                        Button { Task { await session.sync.syncNow() } } label: {
                            Label("Jetzt synchronisieren", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Einstellungen")
        .onAppear { notificationSettings = session.notifications.settings }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func setNotifications(_ on: Bool) async {
        if on {
            let granted = await session.notifications.enable()
            notificationSettings = session.notifications.settings
            notificationMessage = granted ? nil : "Mitteilungen sind für InstanTrain in den iOS-Einstellungen ausgeschaltet."
        } else {
            session.notifications.disableAll()
            notificationSettings = nil
        }
        session.rescheduleNotifications()
    }

    private func update(_ change: (inout NotificationSettings) -> Void) {
        guard var settings = notificationSettings else { return }
        change(&settings)
        notificationSettings = settings
        session.notifications.settings = settings
        session.rescheduleNotifications()
    }
}

/// What the user trains – the same list the plan setup asks first. A change can rebuild the plan
/// right away, so profile and plan never disagree.
struct SportsSection: View {
    @Environment(SessionServices.self) private var session

    var body: some View {
        let _ = session.store.revision
        let sports = session.profile.disciplines ?? [.strength]
        let plan = session.plans.currentPlan()
        CardSection("Was du trainierst") {
            SportPicker(sports: Binding(
                get: { sports },
                set: { new in session.updateProfile { $0.disciplines = new.isEmpty ? nil : new } }
            ))
            if let plan, plan.sports != sports, !sports.isEmpty {
                Text("Dein Plan trainiert noch \(plan.sports.map(\.displayName).joined(separator: " + ")).")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { session.rebuildPlan(plan, sports: sports) } label: {
                    Label("Plan mit diesen Sportarten neu bauen", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.chunky(.training, size: .compact, fullWidth: true))
            }
        }
    }
}
