// WeeklyCheckInFlow.swift — Phase 12 retention loop coordinator
// (see WeeklyCheckInStep for the current step list).
//
// Captures a Draft, mutates TrainingMemory on accept, runs Planner with
// previousFeedback to regenerate the plan for the upcoming week, presents
// the regenerated plan, commits to PlanStore on Accept.
//
// Reuses the onboarding chrome (OnboardingScaffold + buttons) so the visual
// language matches.

import SwiftUI

// MARK: - Draft

struct WeeklyCheckInDraft {
    // Intent
    var intentText: String = ""
    var intentTags: Set<String> = []

    // Constraints (drop into WeekOverrides on accept; rolling forward 7 days)
    var unavailableDays: Set<Weekday> = []

    // Events for the upcoming week (races, sport sessions, hard climbs). The
    // planner uses these to anchor specific days + apply pre-event taper and
    // post-event recovery. Hydrated from planStore.overrides.events on first
    // appear so the user sees / can edit any pre-existing events.
    var events: [WeekEvent] = []

    // Feedback (becomes a WeeklyCheckIn record in memory.weeklyCheckIns;
    // FeedbackEntries from the CompleteScreen during the week stay where they are)
    var lastWeekRating: String? = nil        // "too_easy" | "right" | "too_hard"
    var worked: String = ""
    var didntWork: String = ""

    /// Flips to true after the first .onAppear so we don't re-overwrite
    /// user edits when the flow body re-renders.
    var hydrated: Bool = false

    /// Tags shown on the Intent step.
    static let intentChips: [(String, String)] = [
        ("more_volume",  String(localized: "More volume", comment: "Weekly check-in intent")),
        ("less_volume",  String(localized: "Less volume", comment: "Weekly check-in intent")),
        ("deload",       String(localized: "Deload", comment: "Weekly check-in intent")),
        ("more_sport",   String(localized: "More sport", comment: "Weekly check-in intent")),
        ("more_mobility",String(localized: "More mobility", comment: "Weekly check-in intent")),
        ("travel",       String(localized: "Travel week", comment: "Weekly check-in intent")),
    ]

    /// Map the Intent chips onto the `WeekTone` the planner actually honors
    /// (`Planner.applyWeekTone`, Planner.swift:184-190).
    ///
    /// These chips were labelled "TONE" and wired to nothing: picking Deload
    /// produced a byte-identical plan, while WeekScreen's separate WeekToneChip
    /// was the control that really worked. Two competing tone controls, and the
    /// one inside the check-in was the inert one.
    ///
    /// Precedence is deliberate — a user who taps both "Deload" and "More
    /// volume" gets the conservative reading.
    var derivedWeekTone: WeekTone? {
        if intentTags.contains("deload") || intentTags.contains("less_volume") { return .recovery }
        if intentTags.contains("travel") { return .busy }
        if intentTags.contains("more_volume") { return .build }
        // T2-1: fall back to last week's rating. CheckInFeedbackScreen BLOCKS
        // Continue on this field (nextEnabled: lastWeekRating != nil), so the
        // user is forced to answer — and it reached only memory.weeklyCheckIns,
        // which nothing reads. Required input with no effect is worse than no
        // input. An explicit intent chip still wins; this only speaks when the
        // user expressed no intent.
        switch lastWeekRating {
        case "too_hard": return .recovery
        case "too_easy": return .build
        default:         return nil   // "right", or unanswered
        }
    }
}

// MARK: - Steps

enum WeeklyCheckInStep: Int, CaseIterable {
    /// Build 122 — reviewing the week that just ended, before planning the
    /// next one. Conditional: shown only when a miss is pending, and skipped
    /// entirely otherwise, so it sits OUTSIDE the counted flow like .preview.
    case missed = 0
    /// A4 — suggestions from repeated behavior (PatternEngine). Conditional
    /// and uncounted, like .missed: shown only when there is something to ask.
    case patterns
    case intent
    case constraints
    case events
    case feedback
    case preview

    /// Post-questionnaire preview step — hide the counter. (Onboarding had the
    /// same treatment for its own plan-preview step, before that step was cut.)
    var humanIndex: Int {
        switch self {
        case .missed, .patterns, .preview: return 0
        // 1-based from .intent, so the conditional pre-steps ahead of it
        // never shift the visible count.
        default: return rawValue - WeeklyCheckInStep.intent.rawValue + 1
        }
    }
    /// Excludes the three uncounted steps (.missed, .patterns, .preview).
    static var total: Int { WeeklyCheckInStep.allCases.count - 3 }

    func next() -> WeeklyCheckInStep? { WeeklyCheckInStep(rawValue: rawValue + 1) }
    func prev() -> WeeklyCheckInStep? { WeeklyCheckInStep(rawValue: rawValue - 1) }
}

// MARK: - Coordinator

struct WeeklyCheckInFlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var memoryStore: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var sportLogStore: SportLogStore

    let onDismiss: () -> Void

    @State private var step: WeeklyCheckInStep = .intent
    @State private var draft = WeeklyCheckInDraft()
    @State private var previewPlan: WeekPlan?
    /// 3b: per-day likelihood for the preview, computed with the plan.
    @State private var previewLikelihoods: [SessionLikelihood] = []
    /// Computed once on entry so accepting one card does not reshuffle the rest.
    @State private var suggestions: [Suggestion] = []
    /// One-time offer to turn on the Sunday reminder, shown after the first
    /// accepted check-in.
    @State private var showReminderOffer = false

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            content
                .id(step)
                .transition(Motion.transition(.opacity.combined(with: .move(edge: .trailing)), reduced: Motion.isReduced(reduceMotion)))
        }
        .onAppear(perform: hydrateFromOverrides)
        .alert("Get a weekly reminder?", isPresented: $showReminderOffer) {
            Button("Turn on") {
                Task {
                    _ = await WeeklyReminderScheduler.enable()
                    onDismiss()
                }
            }
            Button("Not now", role: .cancel) { onDismiss() }
        } message: {
            Text("A Sunday evening nudge to plan next week.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .missed:
            CheckInMissedScreen(
                onNext: advance,
                onClose: onDismiss
            )
        case .patterns:
            CheckInPatternsScreen(
                suggestions: $suggestions,
                onNext: advance,
                onBack: planStore.checkInMisses().isEmpty ? nil : back,
                onClose: onDismiss
            )
        case .intent:
            CheckInIntentScreen(
                draft: $draft,
                onNext: advance,
                onClose: onDismiss
            )
        case .constraints:
            CheckInConstraintsScreen(
                draft: $draft,
                onNext: advance,
                onBack: back,
                onClose: onDismiss
            )
        case .events:
            CheckInEventsScreen(
                draft: $draft,
                // NEXT week's days, matching what this flow actually plans.
                // Was `planStore.overrides.weekStart` — the CURRENT week — so
                // the day chips offered dates already in the past.
                weekStart: Self.nextWeekStart(),
                onNext: advance,
                onBack: back,
                onClose: onDismiss
            )
        case .feedback:
            CheckInFeedbackScreen(
                draft: $draft,
                onNext: { regenerateAndAdvance() },
                onBack: back,
                onClose: onDismiss
            )
        case .preview:
            CheckInPreviewScreen(
                plan: previewPlan,
                likelihoods: previewLikelihoods,
                onAccept: accept,
                onBack: back,
                onClose: onDismiss
            )
        }
    }

    /// Seed the draft with whatever the user has already entered on the Week
    /// tab so they see + can edit it rather than starting blank.
    private func hydrateFromOverrides() {
        guard !draft.hydrated else { return }
        draft.hydrated = true
        // The missed step is a pre-step: enter on it when the finished week
        // left something unresolved, otherwise begin at .intent as before.
        suggestions = planStore.currentSuggestions()
        if !planStore.checkInMisses().isEmpty { step = .missed }
        else if !suggestions.isEmpty { step = .patterns }
        draft.unavailableDays = planStore.overrides.unavailableDays
        draft.events = planStore.overrides.events
    }

    private func advance() {
        guard var next = step.next() else { return }
        if next == .missed { next = next.next() ?? next }
        if next == .patterns, suggestions.isEmpty { next = next.next() ?? next }
        withMotion(.easeInOut(duration: 0.22), .fade) { step = next }
    }

    private func back() {
        guard var prev = step.prev() else { return }
        // Backing out of .intent lands on the pre-steps, which may be empty
        // once the user has resolved everything. Skip an empty one, and stay
        // put rather than showing a step with nothing on it.
        if prev == .patterns, suggestions.isEmpty { prev = prev.prev() ?? prev }
        if prev == .missed, planStore.checkInMisses().isEmpty { return }
        if prev == .patterns, suggestions.isEmpty { return }
        withMotion(.easeInOut(duration: 0.18), .fade) { step = prev }
    }

    private func regenerateAndAdvance() {
        // PURE: build a candidate plan from the draft WITHOUT mutating memory or
        // overrides. All commits happen in accept() so that navigating Back from
        // the preview (or abandoning the flow) never double-stamps the check-in
        // or leaves a half-applied state. We generate against a LOCAL copy of
        // overrides merged with the draft's unavailable-days + events.
        // NEXT week, not this one. Every string in this flow says so — the
        // title, "days you can't train next week", the Today pill "PLAN NEXT
        // WEEK" — and the reminder fires Sunday 6 PM. Planner.generate defaults
        // `today:` to now and anchors on `today.startOfTrainingWeek()`, so
        // omitting it regenerated the week that was about to end, six of whose
        // seven days were already in the past.
        var candidateOverrides = WeekOverrides(weekStart: Self.nextWeekStart())
        candidateOverrides.unavailableDays = draft.unavailableDays
        candidateOverrides.events = draft.events
        candidateOverrides.weekTone = draft.derivedWeekTone
        previewPlan = Self.makePreviewPlan(memory: memoryStore.memory, overrides: candidateOverrides,
                                           planStore: planStore, sportLogs: sportLogStore.entries)
        previewLikelihoods = previewPlan.map {
            SessionLikelihoodEngine.week(plan: $0, events: draft.events,
                                         history: planStore.sessionLikelihoodHistory(), now: Date())
        } ?? []
        advance()
    }

    /// Next week's plan from `overrides` (stamped for next week), without
    /// touching any store.
    static func makePreviewPlan(memory: TrainingMemory, overrides: WeekOverrides, planStore: PlanStore,
                            sportLogs: [SportLogEntry], now: Date = Date()) -> WeekPlan {
        // Without context the readiness lift-day floor defaults to neutral,
        // so the check-in regen ignored detrained-state capping that every
        // PlanStore regen path applies. The context carries next week's arc
        // (program quality 1.8), so the preview lightens the week the
        // planner will.
        let next = planStore.makeNextWeekGeneratorContext(memory: memory, nextTone: overrides.weekTone,
                                                          today: now)
        let plan = Planner.generate(
            memory: memory,
            overrides: overrides,
            routines: CoachDatabase.shared.listRoutines(),
            previousFeedback: Array(memory.feedback.suffix(20)),
            recentSportLogs: sportLogs,
            recentSessions: planStore.sessionStore?.savedSessions ?? [],
            today: nextWeekStart(now: now),
            context: next.context,
            deloadWeek: next.deloadWeek
        )
        // Program quality 1.12: an opted-in lifter's projected deload is a
        // test week, as `PlanStore.generate` serves it. Its other post-passes
        // (saved workouts, missed-lift moves, session details) read entries
        // keyed to dates in `overrides` and this week's miss log, and a fresh
        // next-week `overrides` holds none.
        guard next.testWeek else { return plan }
        return planStore.applyTestWeek(to: plan, overrides: overrides, memory: memory,
                                       context: next.context, today: now)
    }

    /// Monday of the week after the current training week.
    static func nextWeekStart(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let thisWeek = now.startOfTrainingWeek(calendar: calendar)
        return calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeek) ?? thisWeek
    }

    private func accept() {
        guard let plan = previewPlan else { onDismiss(); return }
        let weekStart = Self.nextWeekStart()
        let offerReminder = ReachPrompts.shouldOfferReminder(
            priorCheckInCount: memoryStore.memory.weeklyCheckIns.count,
            reminderEnabled: WeeklyReminderScheduler.isEnabled)
        // Commit everything together, exactly once, on accept, all stamped for
        // NEXT week. Writing the draft into `planStore.overrides` (this week's)
        // silently discarded it: PlanStore resets overrides whose weekStart
        // isn't the current training week on both init and reload, so a
        // check-in done Sunday evening evaporated by Monday morning.
        memoryStore.update { mem in
            mem.weeklyCheckIns.append(
                WeeklyCheckIn(
                    weekStart: weekStart,
                    intent: composedIntent,
                    lastWeekRating: draft.lastWeekRating,
                    notes: composedNotes
                )
            )
            mem.weeklyCheckIns = WeeklyCheckIn.prune(mem.weeklyCheckIns)
        }
        var nextOverrides = WeekOverrides(weekStart: weekStart)
        nextOverrides.unavailableDays = draft.unavailableDays
        nextOverrides.events = draft.events
        // Same tone the preview was generated against, so what the user
        // accepted is what gets stored.
        nextOverrides.weekTone = draft.derivedWeekTone
        planStore.stagePlan(plan, overrides: nextOverrides)
        if offerReminder {
            ReachPrompts.markReminderOffered()
            showReminderOffer = true
        } else {
            onDismiss()
        }
    }

    private var composedIntent: String? {
        let tags = WeeklyCheckInDraft.intentChips
            .filter { draft.intentTags.contains($0.0) }
            .map { $0.1 }
        let parts = [tags.joined(separator: ", "), draft.intentText]
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var composedNotes: String? {
        let parts = [
            draft.worked.isEmpty   ? nil : "worked: \(draft.worked)",
            draft.didntWork.isEmpty ? nil : "didn't: \(draft.didntWork)"
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Shared scaffold (mirrors OnboardingScaffold but with a Close affordance)

struct CheckInScaffold<Content: View>: View {
    let step: WeeklyCheckInStep
    let title: String
    let subtitle: String?
    let nextLabel: String
    let nextEnabled: Bool
    let onNext: () -> Void
    let onBack: (() -> Void)?
    let onClose: (() -> Void)?
    @ViewBuilder let content: () -> Content

    init(
        step: WeeklyCheckInStep,
        title: String,
        subtitle: String? = nil,
        nextLabel: String = "Continue",
        nextEnabled: Bool = true,
        onNext: @escaping () -> Void,
        onBack: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.step = step
        self.title = title
        self.subtitle = subtitle
        self.nextLabel = nextLabel
        self.nextEnabled = nextEnabled
        self.onNext = onNext
        self.onBack = onBack
        self.onClose = onClose
        self.content = content
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title)
                                .styled(.displayL)
                                .foregroundStyle(Color.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if let subtitle {
                                Text(subtitle)
                                    .styled(.body)
                                    .foregroundStyle(Color.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        content()
                        Spacer().frame(height: 140)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            OnboardingPrimaryButton(label: nextLabel, enabled: nextEnabled, action: onNext,
                                    a11yId: "checkin-continue-\(step)")
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
                // Opaque band behind the button. `.disabled` dims the button's
                // own background, so without this the scrolled content reads
                // through a disabled Continue (11e 1.31).
                .background(Color.bg.ignoresSafeArea(edges: .bottom))
        }
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .scaledSystemFont(16, weight: .semibold, within: 32)
                            .foregroundStyle(Color.ink2)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("checkin-back")
                } else {
                    Color.clear.frame(width: 32, height: 32)
                }
                Spacer()
                if step.humanIndex > 0 {
                    Text("CHECK-IN \(step.humanIndex) OF \(WeeklyCheckInStep.total)")
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                }
                Spacer()
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .scaledSystemFont(14, weight: .semibold, within: 32)
                            .foregroundStyle(Color.ink2)
                            .frame(width: 32, height: 32)
                            // On the Image, not the Button: an SF Symbol
                            // supplies its own identifier ("xmark") and it
                            // wins over one set on the enclosing Button.
                            .accessibilityIdentifier("checkin-close")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                } else {
                    Color.clear.frame(width: 32, height: 32)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.line)
                        .frame(height: 2)
                    Rectangle()
                        .fill(Color.accent)
                        .frame(width: geo.size.width * fillFraction, height: 2)
                        .motion(.easeInOut(duration: 0.25), .movement, value: step)
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 20)
        }
    }

    private var fillFraction: CGFloat {
        step == .preview
            ? 1.0
            : CGFloat(step.humanIndex) / CGFloat(WeeklyCheckInStep.total)
    }
}
