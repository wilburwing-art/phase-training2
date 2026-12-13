// OverrideTodaySheet.swift — "I want to do something other than the
// coach's plan for today."
//
// Three routes:
//   1. Freestyle: an empty session filled from the picker (start-now mode
//      only; Today's "Train anyway" on rest and event days lands here).
//   2. Pick one of the user's saved CustomRoutines (created via the coach
//      request flow, or migrated from earlier free-form custom workouts).
//   3. Ask the coach to build a fresh workout (CoachRequestScreen).
//
// Replaces the previous RoutineLibraryFlow entry point on Today + Week —
// users no longer browse the bundled routine library. The library still
// powers the planner under the hood; it's just hidden from the user.
//
// `onStartSession` fires when a workout actually begins — caller is
// responsible for dismissing whatever wrapped this sheet (Today's main
// view, or the Week day-edit sheet).

import SwiftUI

struct OverrideTodaySheet: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var customStore: CustomRoutineStore
    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var memoryStore: MemoryStore
    @Environment(\.dismiss) private var dismiss

    /// Called after a session is created from a picked or generated workout.
    /// Only fires in start-now mode (targetDate == nil).
    let onStartSession: () -> Void

    /// Build 105: when set, picking a custom routine writes a per-date
    /// override into PlanStore + dismisses (no session is started). The
    /// next plan regen post-processes the override so the day's
    /// generatedWorkout reflects the saved routine. When nil (Today tab
    /// entry point), retains the original "start session now" behavior.
    var targetDate: Date? = nil

    @State private var showingCoachRequest = false
    /// A3 explore log. No search box here: records opens and switches.
    @State private var recorder = ExploreRecorder(surface: .overrideToday)
    @State private var editingRoutine: CustomRoutine? = nil
    /// Saved workout waiting on the "Delete workout?" alert. nil = no alert.
    @State private var pendingDelete: CustomRoutine? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // Start-now mode only: scheduling a future date has
                        // no empty-session equivalent.
                        if targetDate == nil {
                            freestyleRow
                        }
                        Button(action: { showingCoachRequest = true }) {
                            HStack(spacing: 12) {
                                Image(systemName: "sparkles")
                                    .scaledSystemFont(16, weight: .medium, within: 24)
                                    .foregroundStyle(Color.accentInk)
                                    .frame(width: 24, alignment: .center)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Build a workout")
                                        .styled(.displayS)
                                        .foregroundStyle(Color.accentInk)
                                    Text("Tell the coach the focus + duration")
                                        .styled(.body)
                                        .foregroundStyle(Color.accentInk.opacity(0.7))
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .scaledSystemFont(12, weight: .medium)
                                    .foregroundStyle(Color.accentInk.opacity(0.7))
                            }
                            .padding(14)
                            .background(Color.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("override-build-workout")

                        if !customStore.routines.isEmpty {
                            sectionHeader("YOUR WORKOUTS")
                            VStack(spacing: 8) {
                                ForEach(PatternEngine.rankedSavedRoutines(
                                    customStore.routines,
                                    decisions: memoryStore.memory.suggestionDecisions)) { custom in
                                    customRow(custom)
                                }
                            }
                        } else {
                            Text("Saved workouts will show up here once you build one.")
                                .font(.monoXS)
                                .foregroundStyle(Color.ink3)
                                .padding(.top, 6)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Override today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingCoachRequest) {
            CoachRequestScreen(onSaved: { custom, startNow in
                customStore.save(custom)
                showingCoachRequest = false
                if startNow {
                    startSession(with: custom)
                }
            })
        }
        .sheet(item: $editingRoutine) { routine in
            CustomRoutineEditSheet(routine: routine)
        }
        // Same wording as the Delete button inside CustomRoutineEditSheet.
        .alert("Delete workout?",
               isPresented: Binding(get: { pendingDelete != nil },
                                    set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { custom in
            Button("Delete", role: .destructive) {
                customStore.delete(custom)
            }
            Button("Keep", role: .cancel) {}
        } message: { custom in
            Text("This removes \"\(custom.name.isEmpty ? "Untitled workout" : custom.name)\" permanently.")
        }
        .onChange(of: editingRoutine) { _, routine in
            if let routine { recorder.opened(.customRoutine, id: routine.id, name: routine.name) }
        }
        .onDisappear { recorder.flush() }
    }

    // MARK: - Freestyle row

    /// An empty session the user fills from the picker. On rest and event
    /// days this is the only way to Freestyle, since Today hides its pill
    /// there in favor of "Train anyway".
    private var freestyleRow: some View {
        Button {
            sessionStore.saveActive(sessionStore.createFreestyleSession())
            dismiss()
            onStartSession()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.and.pencil")
                    .scaledSystemFont(16, weight: .medium, within: 24)
                    .foregroundStyle(Color.accent)
                    .frame(width: 24, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Freestyle")
                        .styled(.displayS)
                        .foregroundStyle(Color.ink)
                    Text("Build it as you go")
                        .styled(.body)
                        .foregroundStyle(Color.ink2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(12, weight: .medium)
                    .foregroundStyle(Color.ink3)
            }
            .padding(14)
            .background(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.lineStrong, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("override-freestyle")
    }

    // MARK: - Custom row

    private func customRow(_ custom: CustomRoutine) -> some View {
        HStack(spacing: 8) {
            Button {
                if let targetDate {
                    scheduleOverride(custom: custom, for: targetDate)
                } else {
                    startSession(with: custom)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .scaledSystemFont(16, weight: .medium, within: 24)
                        .foregroundStyle(Color.accent)
                        .frame(width: 24, alignment: .center)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(custom.name.isEmpty ? "Untitled workout" : custom.name)
                            .styled(.displayS)
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                        Text(subtitle(for: custom))
                            .styled(.body)
                            .foregroundStyle(Color.ink3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .scaledSystemFont(12, weight: .medium)
                        .foregroundStyle(Color.ink3)
                }
                .padding(14)
                .background(Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.lineStrong, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    editingRoutine = custom
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    pendingDelete = custom
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .accessibilityAction(named: "Delete workout") { pendingDelete = custom }

            Button {
                editingRoutine = custom
            } label: {
                Image(systemName: "pencil")
                    .scaledSystemFont(14, weight: .medium, within: 36)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 36, height: 36)
                    .background(Color.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.lineStrong, lineWidth: 0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(custom.name.isEmpty ? "untitled workout" : custom.name)")
        }
    }

    private func subtitle(for c: CustomRoutine) -> String {
        let count = c.exercises.count
        let movements = count == 1 ? "1 movement" : "\(count) movements"
        return movements
    }

    private func sectionHeader(_ s: String) -> some View {
        Text(s)
            .styled(.micro)
            .foregroundStyle(Color.ink3)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 6)
    }

    // MARK: - Session start

    /// Bridge the picked custom routine into the active-session runtime and
    /// fire the start callback so the host surface can dismiss itself.
    private func startSession(with custom: CustomRoutine) {
        recorder.converted(.switchToday, itemKind: .customRoutine, id: custom.id, name: custom.name)
        let template = custom.toWorkoutTemplate()
        sessionStore.saveActive(sessionStore.createSession(from: template))
        dismiss()
        onStartSession()
    }

    /// Build 105: schedule the custom routine for `date` instead of starting
    /// a session. `PlanStore.scheduleSavedWorkout` writes
    /// overrides.customRoutineByDate and regenerates the plan, which then post-processes
    /// the override into the day's generatedWorkout. The Week tab + Today
    /// (on the day-of) both pick up the new workout via standard plan re-
    /// render — no special wiring needed at the host surface.
    private func scheduleOverride(custom: CustomRoutine, for date: Date) {
        recorder.converted(.switchToday, itemKind: .customRoutine, id: custom.id, name: custom.name)
        planStore.scheduleSavedWorkout(custom.id, on: date, memory: memoryStore.memory)
        dismiss()
    }
}

// MARK: - Preview

#Preview {
    let suite = "OverrideTodaySheet.preview"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let session = SessionStore(defaults: defaults)
    let custom = CustomRoutineStore(defaults: defaults)
    let memory = MemoryStore(defaults: defaults)
    memory.update { m in
        m.sessionMinutes = 60
        m.liftDaysPerWeek = 3
    }
    return Text("host")
        .sheet(isPresented: .constant(true)) {
            OverrideTodaySheet(onStartSession: {})
                .environmentObject(session)
                .environmentObject(custom)
                .environmentObject(memory)
        }
}
