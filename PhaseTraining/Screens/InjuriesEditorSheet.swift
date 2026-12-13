// InjuriesEditorSheet.swift — injury picker entry point + per-injury metadata.
//
// Build 87: each selected injury is a structured `UserInjury` record with
// optional severity (Mild/Moderate/Severe), side (L/R/Both), and onset date.
// The picker still emits a Set<String> of slugs on commit; this sheet
// reconciles that against the existing UserInjury list so editing metadata
// in place doesn't lose it. Free-text legacy entries in memory.constraints
// (not matching any coach.db slug) continue to render below as removable
// chips so users can clear out stale notes.

import SwiftUI

struct InjuriesEditorSheet: View {
    @EnvironmentObject private var store: MemoryStore
    @Environment(\.dismiss) private var dismiss
    /// injury slug -> contraindicated exercise ids, for the coverage line.
    /// One query on appear over every slug in the catalog; the sheet is small.
    @State private var contraindicatedByInjury: [String: Set<Int>] = [:]
    /// injury slug -> prehab and rehab exercises, loaded with the line above.
    @State private var supportiveByInjury: [String: [InjurySupportExercise]] = [:]
    @State private var presentingInjuryPicker = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("INJURIES")
                            .styled(.micro)
                            .foregroundStyle(Color.ink3)
                        injuriesPicker
                        if !legacyConstraints.isEmpty {
                            Text("OTHER NOTES (LEGACY)")
                                .styled(.micro)
                                .foregroundStyle(Color.ink3)
                                .padding(.top, 6)
                            WrappingFlow(spacing: 8) {
                                ForEach(legacyConstraints, id: \.self) { item in
                                    legacyChip(item)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Injuries")
            .onAppear {
                if contraindicatedByInjury.isEmpty {
                    let slugs = Set(CoachDatabase.shared.listInjuries().map(\.slug))
                    contraindicatedByInjury = CoachDatabase.shared.contraindicatedExerciseIds(bySlug: slugs)
                    supportiveByInjury = CoachDatabase.shared.supportiveExercises(bySlug: slugs)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { ReachPrompts.markInjuriesAnswered() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
            .sheet(isPresented: $presentingInjuryPicker) {
                InjuryPickerSheet(
                    sportSlugs: Set(store.memory.sports.map(\.slug)),
                    initialSelection: selectedSlugs,
                    onCommit: { newSlugs in commitInjuries(newSlugs) }
                )
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.bg)
        .preferredColorScheme(.dark)
    }

    // MARK: - Derived state

    private var selectedSlugs: Set<String> {
        Set(store.memory.userInjuries.map(\.slug))
    }

    /// Free-text constraints that DON'T match any coach.db injury slug —
    /// kept around so the keyword-filter fallback path still works for
    /// notes the user typed before the structured picker existed.
    private var legacyConstraints: [String] {
        let known = Set(CoachDatabase.shared.listInjuries().map(\.slug))
        return store.memory.constraints.filter { !known.contains($0) }
    }

    private func injuryName(forSlug slug: String) -> String {
        CoachDatabase.shared.listInjuries().first(where: { $0.slug == slug })?.name ?? slug
    }

    // MARK: - Picker block

    private var injuriesPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.memory.userInjuries.isEmpty {
                VStack(spacing: 10) {
                    ForEach(store.memory.userInjuries.sorted(by: { $0.slug < $1.slug })) { injury in
                        injuryCard(injury)
                    }
                }
            }
            Button {
                presentingInjuryPicker = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .scaledSystemFont(12, weight: .semibold)
                    Text(store.memory.userInjuries.isEmpty ? "Add injuries" : "Edit injuries")
                        .styled(.body)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .scaledSystemFont(11, weight: .semibold)
                }
                .foregroundStyle(store.memory.userInjuries.isEmpty ? Color.accent : Color.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(store.memory.userInjuries.isEmpty ? Color.accentWash : Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(store.memory.userInjuries.isEmpty ? Color.accentBorder : Color.line, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("profile-add-injury")
            if store.memory.userInjuries.isEmpty && legacyConstraints.isEmpty {
                Text("We'll filter out exercises that aren't safe for the injuries you pick.")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            }
            // The line above is a promise about exercise selection, not about
            // whether you should be training. Both are worth saying, and this
            // is the screen where the second one lands.
            Text("Phase Training isn't medical advice. If something hurts, see a clinician before you train through it.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
    }

    /// Per-injury honesty line: how many exercises this injury removes from
    /// generated workouts, or that it removes none yet. Computed once per
    /// sheet lifetime, not per render (`contraindicatedByInjury`).
    private func injuryCoverageLine(slug: String, recovering: Bool) -> some View {
        let all = contraindicatedByInjury[slug] ?? []
        let served = recovering
            ? DemographicProfile.servedWhileRecovering([slug])[slug] ?? []
            : []
        let n = all.subtracting(served).count
        return HStack(spacing: 6) {
            Image(systemName: n > 0 ? "checkmark.shield" : "exclamationmark.shield")
                .scaledSystemFont(11, weight: .semibold)
                .foregroundStyle(n > 0 ? Color.ok : Color.ink3)
            Text(n > 0
                 ? (n == 1 ? "Filters 1 exercise from your workouts"
                           : "Filters \(n) exercises from your workouts")
                 : "No exercise filter for this injury yet. Your plan won't change; check with a clinician.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Read-only prehab and rehab exercises for this injury, one block per
    /// role. Nothing renders for an injury with no rows (30 of 56 today).
    /// Display only: the generator does not pick from these.
    @ViewBuilder
    private func supportiveList(slug: String) -> some View {
        let rows = supportiveByInjury[slug] ?? []
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(InjurySupportExercise.Role.allCases, id: \.self) { role in
                    let names = rows.filter { $0.role == role }.map(\.name)
                    if !names.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(role.label.uppercased())
                                .styled(.micro)
                                .foregroundStyle(Color.ink3)
                            ForEach(names, id: \.self) { name in
                                Text(name)
                                    .font(.scaled("Inter-Regular", size: 13))
                                    .foregroundStyle(Color.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("injury-\(slug)-\(role.rawValue)")
                    }
                }
            }
        }
    }

    /// Card per active injury — title + remove button + inline severity / side
    /// chip rows + optional onset date row. Each row shows every option as its
    /// own chip (plus "-" for unset); one tap selects, tapping the selected
    /// chip clears. See `metaPicker`.
    private func injuryCard(_ injury: UserInjury) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(injuryName(forSlug: injury.slug))
                    .styled(.body)
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 6)
                Button {
                    removeInjury(slug: injury.slug)
                } label: {
                    Image(systemName: "xmark")
                        .scaledSystemFont(11, weight: .bold)
                        .foregroundStyle(Color.ink3)
                        .padding(6)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(injuryName(forSlug: injury.slug))")
            }
            // T1-5 (safe half). 42 of the 56 injuries a user can declare have
            // no contraindication mapping in coach.db, so declaring one of
            // them filters nothing while the sheet promises "We'll filter out
            // exercises that aren't safe". The mapping table is the one whose
            // errors hurt people and is not auto-filled; what IS safe is
            // saying which case this is, per injury, where the user can see it.
            injuryCoverageLine(slug: injury.slug, recovering: injury.recovering)
            supportiveList(slug: injury.slug)
            recoveringToggle(injury)
            HStack(spacing: 14) {
                metaPicker(title: "Severity",
                           options: InjurySeverity.allCases.map(\.label),
                           selected: injury.severity?.label) { label in
                    setSeverity(slug: injury.slug, label: label)
                }
                metaPicker(title: "Side",
                           options: InjurySide.allCases.map(\.short),
                           selected: injury.side?.short) { short in
                    setSide(slug: injury.slug, short: short)
                }
            }
            HStack(spacing: 8) {
                Text("Onset")
                    .styled(.micro)
                    .foregroundStyle(Color.ink3)
                if let onset = injury.onsetDate {
                    DatePicker("", selection: Binding(
                        get: { onset },
                        set: { setOnset(slug: injury.slug, date: $0) }
                    ), in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                        .tint(Color.accent)
                    Button {
                        setOnset(slug: injury.slug, date: nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .scaledSystemFont(14)
                            .foregroundStyle(Color.ink3)
                            .accessibilityLabel("Clear onset date")
                    }
                    .buttonStyle(.plain)
                } else {
                    Button("Set onset") {
                        setOnset(slug: injury.slug, date: Date())
                    }
                    .styled(.body)
                    .foregroundStyle(Color.accent)
                }
                Spacer()
            }
            Text("Severity, side and onset inform the coach only. They do not change your workouts.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// Owner decision #6: off means acute and every contraindicated exercise
    /// stays out. On lets back the ones also tagged prehab or late rehab for
    /// this injury. Applies to every side recorded for the slug.
    private func recoveringToggle(_ injury: UserInjury) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { injury.recovering },
                set: { setRecovering(slug: injury.slug, on: $0) }
            )) {
                Text("Recovering")
                    .styled(.body)
                    .foregroundStyle(Color.ink)
            }
            .tint(Color.accent)
            .accessibilityIdentifier("injury-\(injury.slug)-recovering")
            Text("Past the acute stage. Prehab and late-rehab exercises for this injury come back into your workouts.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Compact horizontal segmented control. Renders the label, an "Any" chip
    /// for the unset state, and one chip per option. Highlights the selected
    /// chip; tapping the selected chip clears it.
    private func metaPicker(
        title: String,
        options: [String],
        selected: String?,
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            HStack(spacing: 4) {
                chip(label: "-", isSelected: selected == nil) {
                    onSelect(nil)
                }
                ForEach(options, id: \.self) { opt in
                    chip(label: opt, isSelected: selected == opt) {
                        onSelect(selected == opt ? nil : opt)
                    }
                }
            }
        }
    }

    private func chip(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.scaled("Inter-Regular", size: 12))
                .foregroundStyle(isSelected ? Color.accentInk : Color.ink2)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.accent : Color.elevated)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(isSelected ? Color.accent : Color.lineStrong, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Legacy chips (free-text constraints)

    private func legacyChip(_ item: String) -> some View {
        HStack(spacing: 6) {
            Text(item)
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink)
            Button {
                store.update { $0.constraints.removeAll { $0 == item } }
            } label: {
                Image(systemName: "xmark")
                    .scaledSystemFont(9, weight: .bold)
                    .foregroundStyle(Color.ink3)
                    .accessibilityLabel("Remove \(item)")
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 8)
        .background(Color.elevated)
        .overlay(RoundedRectangle(cornerRadius: 999).stroke(Color.lineStrong, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 999))
    }

    // MARK: - Mutation

    /// Diff old vs new slug sets. Adds become bare `UserInjury(slug:)`
    /// entries; removals drop their record (including any severity / side /
    /// onset). Existing entries unaffected so editing metadata in place
    /// survives a round-trip through the picker.
    private func commitInjuries(_ newSlugs: Set<String>) {
        store.update { mem in
            let oldSlugs = Set(mem.userInjuries.map(\.slug))
            let added = newSlugs.subtracting(oldSlugs)
            let removed = oldSlugs.subtracting(newSlugs)
            mem.userInjuries.removeAll { removed.contains($0.slug) }
            for slug in added.sorted() {
                mem.userInjuries.append(UserInjury(slug: slug))
            }
        }
    }

    private func removeInjury(slug: String) {
        store.update { mem in
            mem.userInjuries.removeAll { $0.slug == slug }
        }
    }

    private func setSeverity(slug: String, label: String?) {
        let severity: InjurySeverity? = label.flatMap { l in
            InjurySeverity.allCases.first { $0.label == l }
        }
        store.update { mem in
            guard let idx = mem.userInjuries.firstIndex(where: { $0.slug == slug }) else { return }
            mem.userInjuries[idx].severity = severity
        }
    }

    private func setSide(slug: String, short: String?) {
        let side: InjurySide? = short.flatMap { s in
            InjurySide.allCases.first { $0.short == s }
        }
        store.update { mem in
            guard let idx = mem.userInjuries.firstIndex(where: { $0.slug == slug }) else { return }
            mem.userInjuries[idx].side = side
        }
    }

    private func setRecovering(slug: String, on: Bool) {
        store.update { mem in
            for idx in mem.userInjuries.indices where mem.userInjuries[idx].slug == slug {
                mem.userInjuries[idx].recovering = on
            }
        }
    }

    private func setOnset(slug: String, date: Date?) {
        store.update { mem in
            guard let idx = mem.userInjuries.firstIndex(where: { $0.slug == slug }) else { return }
            mem.userInjuries[idx].onsetDate = date
        }
    }
}
