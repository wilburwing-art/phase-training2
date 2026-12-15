// OnboardingFlow.swift — coordinator for the first-launch onboarding flow
// (see OnboardingStep for the current step list).
//
// Holds a draft TrainingMemory in @State; the user can move forward/backward
// freely. Only the final step commits via MemoryStore.completeOnboarding(),
// which flips the gate in PhaseTrainingApp's fullScreenCover.
//
// Also exports the shared chrome (OnboardingScaffold + OnboardingChip +
// OnboardingPickRow + OnboardingButton) used by every step screen so each
// step is just title + subtitle + a content block.

import HealthKit
import SwiftUI

// MARK: - Steps

/// The irreducible gate. Everything else the app needs is defaulted and
/// corrected in place from Profile — see docs/PLAN-onboarding-as-tutorial.md.
///
/// What earns a step here:
///   - sports + sportSeasons: `WeeklyShape.resolve(primarySport:season:)` cannot
///     run without them, and the season engine is gated on plannable sports.
///     There is no defensible default for "what do you train for".
///   - the training focus rides on the sportSeasons step with no step of its own:
///     sport performance is pre-selected, so a user who leaves it pays no tap,
///     and the rep bands are right from the first plan for one who doesn't.
///   - coachConsent: an Apple Guideline 5.1.2(i) gate, not a personalization
///     question. Defaulting consent is not an option.
///
/// What used to be here and is not: availability, equipment, experience, about
/// and constraints, all of which were duplicate implementations of a Profile
/// editor the user could already reach; and planPreview, which asked the user to
/// "Accept" a plan they had no basis to judge and which was not even the plan
/// they'd get (it generated via bare `Planner.generate`, while `finish()`
/// commits `planStore.generate(from:)` and then LLM-refines it). The plan
/// reveal now happens on the Week tab, where it is the real committed plan and
/// every assumption behind it is tappable.
enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case sports
    case sportSeasons       // per-sport season picker
    /// Apple Health read access, asked here since 2026-09-18. It used to be
    /// opt-in behind Profile > Health & Imports > Sync, which a new install
    /// never found, so readiness and activity detection ran on nothing.
    /// Left out of `sequence` where HealthKit is unavailable (iPad).
    case health
    /// Apple Guideline 5.1.2(i) consent gate for the AI Coach. Defaults to ON
    /// with explicit accept-via-Continue. If skipped on a fresh install the
    /// coach bubble never appears, which is the bug this step closes.
    case coachConsent

    /// The steps this build and device actually show, in order.
    ///
    /// Health is dropped where HealthKit is unavailable (iPad). Coach consent
    /// is dropped when the build carries no gateway token (every beta build):
    /// asking for consent to a coach that cannot send records a yes for
    /// nothing and leaves the tester looking for a feature that is absent.
    static func sequence(healthAvailable: Bool, coachAvailable: Bool) -> [OnboardingStep] {
        allCases.filter { step in
            switch step {
            case .health: return healthAvailable
            case .coachConsent: return coachAvailable
            default: return true
            }
        }
    }

    /// `sequence` for the running build.
    static let active: [OnboardingStep] = sequence(
        healthAvailable: HKHealthStore.isHealthDataAvailable(),
        coachAvailable: CoachEntitlement.coachAvailable)

    /// Numbered position shown to the user ("Step X of Y"). Welcome is step 1.
    var humanIndex: Int { (Self.active.firstIndex(of: self) ?? rawValue) + 1 }
    /// Denominator for "Step X of Y".
    static var total: Int { active.count }

    func next(in steps: [OnboardingStep] = OnboardingStep.active) -> OnboardingStep? {
        guard let i = steps.firstIndex(of: self), i + 1 < steps.count else { return nil }
        return steps[i + 1]
    }
    func prev(in steps: [OnboardingStep] = OnboardingStep.active) -> OnboardingStep? {
        guard let i = steps.firstIndex(of: self), i > 0 else { return nil }
        return steps[i - 1]
    }
}

// MARK: - Coordinator

struct OnboardingFlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store: MemoryStore
    @EnvironmentObject private var planStore: PlanStore
    @State private var step: OnboardingStep = .welcome
    @State private var draft = TrainingMemory()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            content
                .id(step) // forces transition each step
                .transition(Motion.transition(.opacity.combined(with: .move(edge: .trailing)), reduced: Motion.isReduced(reduceMotion)))
        }
        .onAppear(perform: restoreOrStartFresh)
        // Persist on every step change and whenever the app leaves the
        // foreground, so a background-jettison mid-questionnaire doesn't cost
        // the user everything they typed.
        //
        // Step-change rather than draft-change because TrainingMemory isn't
        // Equatable (it holds dictionaries keyed by Sport), so .onChange can't
        // observe it — and a per-keystroke encode of the whole memory blob
        // would be the same write-amplification problem T2-1 just fixed.
        // scenePhase covers the case the step boundary misses: typing on a step
        // and getting jettisoned before advancing.
        .onChange(of: step) { _, newStep in persistDraft(draft, step: newStep) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { persistDraft(draft, step: step) }
        }
    }

    // MARK: - Resume (T2-12)
    //
    // The flow used to hard-code "we always start fresh", so a user
    // backgrounded-and-jettisoned on step 9 — after entering sports, seasons,
    // availability, equipment, experience, age, height, weight, free-text
    // dislikes and injuries — came back to Welcome with all of it gone. For a
    // mandatory fullScreenCover with no skip and no exit, that is a real
    // abandonment cliff.
    //
    // Both keys are `pt_`-prefixed, so MemoryStore.wipeAllUserData (and
    // --ui-test-reset, which routes through it) clears them for free.

    private static let draftKey = "pt_onboarding_draft"
    private static let stepKey  = "pt_onboarding_step"

    private func restoreOrStartFresh() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.draftKey),
           let saved = try? JSONDecoder().decode(TrainingMemory.self, from: data),
           // Never resume INTO the questionnaire from Welcome: a user who only
           // saw the splash has nothing worth restoring, and jumping them past
           // it would be disorienting.
           let savedStep = resumeStep(rawValue: defaults.integer(forKey: Self.stepKey)),
           savedStep != .welcome {
            draft = saved
            step = savedStep
            return
        }
        draft = store.memory
    }

    /// Resolve a persisted step rawValue, clamping anything past the end of the
    /// current step list to the last step.
    ///
    /// Removing a step shifts every rawValue after it down by one, so a draft
    /// saved by an older build can name a step this build no longer has. A bare
    /// `OnboardingStep(rawValue:)` returns nil there, which drops the whole
    /// saved draft on the floor — the exact abandonment cliff the resume
    /// support exists to close, and worst for the users furthest along.
    private func resumeStep(rawValue: Int) -> OnboardingStep? {
        if let exact = OnboardingStep(rawValue: rawValue) {
            // A draft saved on a step this build hides (coach consent saved by
            // a coach build, resumed in a beta build) resumes on the last step
            // shown, so `advance()` can still finish.
            return OnboardingStep.active.contains(exact) ? exact : OnboardingStep.active.last
        }
        guard rawValue > 0 else { return nil }
        return OnboardingStep.active.last
    }

    private func persistDraft(_ value: TrainingMemory, step: OnboardingStep) {
        let defaults = UserDefaults.standard
        guard step != .welcome else { return }
        if let data = PersistenceLog.attempt("OnboardingFlow encode", .app, { try JSONEncoder().encode(value) }) {
            defaults.set(data, forKey: Self.draftKey)
            defaults.set(step.rawValue, forKey: Self.stepKey)
        }
    }

    private func clearPersistedDraft() {
        UserDefaults.standard.removeObject(forKey: Self.draftKey)
        UserDefaults.standard.removeObject(forKey: Self.stepKey)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            OnboardingWelcomeScreen(onStart: { advance() })
        case .sports:
            OnboardingSportsScreen(draft: $draft, onNext: { advance() }, onBack: { back() })
        case .sportSeasons:
            OnboardingSportSeasonsScreen(draft: $draft, onNext: { advance() }, onBack: { back() })
        case .health:
            OnboardingHealthScreen(onNext: { advance() }, onBack: { back() })
        case .coachConsent:
            OnboardingCoachConsentScreen(onNext: finish, onBack: { back() })
        }
    }

    /// Advance one step, or finish when the current step is the last one this
    /// build shows. Which step is last depends on the build: coach consent
    /// when the coach is present, Health (or seasons on iPad) when it is not.
    private func advance() {
        guard let next = step.next() else { finish(); return }
        withMotion(.easeInOut(duration: 0.22), .fade) { step = next }
    }

    private func back() {
        guard let prev = step.prev() else { return }
        withMotion(.easeInOut(duration: 0.18), .fade) { step = prev }
    }

    private func finish() {
        // The gate asks sport + season, both picked by hand, so they're stated
        // by definition. The goal is offered on the seasons step too, but is
        // stated only if the user tapped one (the row calls markStated).
        // Everything else is left unstated on purpose: that is what puts an
        // assumption chip on the Week tab instead of pretending the default
        // was a choice.
        store.memory = draft
        store.completeOnboarding()
        clearPersistedDraft()
        // Generate + persist the plan against the just-committed memory so the
        // Today + Week tabs have something live the moment the cover dismisses.
        // This is now the FIRST time the user sees a plan — there is no preview
        // step ahead of it, and no second generation to diverge from.
        planStore.generate(from: store.memory)
    }
}

// MARK: - Shared scaffold
//
// Every step (after Welcome) reuses this layout: top progress bar + back chevron,
// big title + subtitle, scrollable content slot, sticky Next/Continue button.

struct OnboardingScaffold<Content: View>: View {
    let step: OnboardingStep
    let title: String
    let subtitle: String?
    let nextLabel: String
    let nextEnabled: Bool
    let onNext: () -> Void
    let onBack: (() -> Void)?
    @ViewBuilder let content: () -> Content

    init(
        step: OnboardingStep,
        title: String,
        subtitle: String? = nil,
        nextLabel: String = "Continue",
        nextEnabled: Bool = true,
        onNext: @escaping () -> Void,
        onBack: (() -> Void)?,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.step = step
        self.title = title
        self.subtitle = subtitle
        self.nextLabel = nextLabel
        self.nextEnabled = nextEnabled
        self.onNext = onNext
        self.onBack = onBack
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

            // Step-specific id so a UI test advancing the flow waits for the
            // actual step it's on — a shared id races across the step
            // transition (both the leaving + entering button exist briefly).
            OnboardingPrimaryButton(label: nextLabel, enabled: nextEnabled, action: onNext,
                                    a11yId: "onboarding-continue-\(step)")
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
                // Opaque band behind the button. `.disabled` dims the button's
                // own background, so without this the scrolled content reads
                // through a disabled Continue (11e 1.31).
                .background(Color.bg.ignoresSafeArea(edges: .bottom))
        }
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
                            .accessibilityLabel("Back")
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 32, height: 32)
                }
                Spacer()
                if step.humanIndex > 0 {
                    Text("STEP \(step.humanIndex) OF \(OnboardingStep.total)")
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                }
                Spacer()
                Color.clear.frame(width: 32, height: 32)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            OnboardingProgressBar(step: step)
                .padding(.horizontal, 20)
        }
    }
}

// MARK: - Progress bar

struct OnboardingProgressBar: View {
    let step: OnboardingStep

    private var fillFraction: CGFloat {
        CGFloat(step.humanIndex) / CGFloat(OnboardingStep.total)
    }

    var body: some View {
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
    }
}

// MARK: - Conditional a11y id
//
// Apply an accessibility identifier ONLY when one is provided. Setting
// `.accessibilityIdentifier("")` on the shared components would stamp an empty
// id on every instance that doesn't opt in — and on iOS 26 a parent identifier
// overrides nested child identity (see LogScreen's note), so an empty parent id
// erases the labels of un-ided chips/rows. This keeps un-ided components clean.
extension View {
    @ViewBuilder
    func accessibilityIdentifier(optional id: String?) -> some View {
        if let id { self.accessibilityIdentifier(id) } else { self }
    }
}

// MARK: - Buttons

struct OnboardingPrimaryButton: View {
    let label: String
    var enabled: Bool = true
    let action: () -> Void
    /// UI-test hook. The shared scaffold passes "onboarding-continue" so the
    /// tap-budget suite can advance every step by one stable id.
    var a11yId: String? = nil

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.scaled("SpaceGrotesk-SemiBold", size: 15))
                Image(systemName: "chevron.right")
                    .scaledSystemFont(14, weight: .semibold)
            }
            .foregroundStyle(enabled ? Color.accentInk : Color.ink3)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(enabled ? Color.accent : Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(optional: a11yId)
    }
}

// MARK: - Chip (single tap)

struct OnboardingChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    var a11yId: String? = nil

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(selected ? Color.accentInk : Color.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(selected ? Color.accent : Color.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 999)
                        .stroke(selected ? Color.clear : Color.lineStrong, lineWidth: 0.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 999))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(optional: a11yId)
    }
}

// MARK: - Pick row (full-width title + subtitle row, used for big single-select choices)

struct OnboardingPickRow: View {
    let title: String
    let subtitle: String?
    let selected: Bool
    var leading: String? = nil      // optional SF Symbol
    let action: () -> Void
    var a11yId: String? = nil

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                if let leading {
                    Image(systemName: leading)
                        .scaledSystemFont(16, weight: .medium, within: 24)
                        .foregroundStyle(selected ? Color.accent : Color.ink2)
                        .frame(width: 24, alignment: .center)
                        .padding(.top, 2)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .styled(.displayS)
                        .foregroundStyle(Color.ink)
                    if let subtitle {
                        Text(subtitle)
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .scaledSystemFont(20)
                    .foregroundStyle(selected ? Color.accent : Color.line)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(selected ? Color.accentWash : Color.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.accentBorder : Color.lineStrong, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(optional: a11yId)
    }
}

// MARK: - Section eyebrow

struct OnboardingSectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .styled(.micro)
            .foregroundStyle(Color.ink3)
    }
}

// MARK: - Preview

#Preview("Flow") {
    OnboardingFlow()
        .environmentObject(MemoryStore(defaults: UserDefaults(suiteName: "Onboarding.preview")!))
        .environmentObject(PlanStore(defaults: UserDefaults(suiteName: "Onboarding.preview.plan")!))
}
