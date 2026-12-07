import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            case _ where !model.hasAcceptedPrivacy:
                WelcomeView()
                    .transition(.opacity)
            case .signedOut:
                if model.hasCompletedOnboarding || model.wantsSignIn {
                    LoginView()
                } else {
                    QuickOnboardingFlow()
                }
            case .signedIn(let session):
                MainTabView()
                    .environment(session)
                    .environment(session.workout)
                    .id(session.user.id)
            }
        }
        .fontDesign(.rounded)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: model.hasCompletedOnboarding)
        .animation(Theme.Motion.step, value: model.hasAcceptedPrivacy)
    }
}

/// Heute · Plan · Verstehen · Fortschritt – as in the UI sketch.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            HomeView()
                .tabItem { Label("Heute", systemImage: "sun.max.fill") }
                .tag(AppTab.home)
            PlanView()
                .tabItem { Label("Plan", systemImage: "calendar") }
                .tag(AppTab.plan)
                .badge(session.isDone(.workout, photos: model.photos) ? nil : Text("!"))
            UnderstandView()
                .tabItem { Label("Verstehen", systemImage: "figure.arms.open") }
                .tag(AppTab.understand)
                .badge(session.isDone(.bodyMap, photos: model.photos) && session.isDone(.article, photos: model.photos) ? nil : Text("!"))
            ProgressTabView()
                .tabItem { Label("Fortschritt", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)
        }
        .sheet(isPresented: $model.isStartWorkoutPresented) {
            StartWorkoutView { focus in
                workout.startWorkout(focus: focus)
                model.isStartWorkoutPresented = false
                model.isWorkoutPresented = true
            }
        }
        .sheet(isPresented: $model.isProfilePresented) {
            ProfileView().environment(session).environment(workout)
        }
        .sheet(item: $model.startPermission) { step in
            StartPermissionSheet(step: step) { model.answerStartPermission($0) }
        }
        .sheet(isPresented: $model.isCheckInPresented) {
            DailyCheckInView().environment(session)
        }
        .sheet(isPresented: $model.isActivityCalendarPresented) {
            StreakCalendarView().environment(session)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            model.promptCheckInIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.promptCheckInIfNeeded() }
        }
        .sheet(isPresented: $model.isWeekProgressPresented) {
            WeekProgressView().environment(session).environment(workout)
        }
        .sheet(isPresented: $model.isEntryPresented) {
            TrainingEntryView().environment(session).environment(workout)
        }
        .fullScreenCover(item: $model.sportSession) { planned in
            SportSessionView(planned: planned).environment(session).environment(workout)
        }
        .onChange(of: model.selectedTab) { _, tab in model.showIntroIfNeeded(for: tab) }
        .sheet(item: $model.tabIntro) { intro in
            TabIntroView(intro: intro) { model.finishIntro() }
        }
        .fullScreenCover(isPresented: $model.isOnboardingReplayPresented) {
            OnboardingFlow(mode: .update(session.profile, session.plans.currentPlan()))
                .environment(session)
        }
    }
}
