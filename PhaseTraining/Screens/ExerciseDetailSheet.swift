// ExerciseDetailSheet.swift — read-only detail view for a single Exercise.
//
// Surfaces every field on `Exercise` that the rest of the app currently
// discards: description, instructions, cues, default sets/reps/rest,
// regression / progression text, and the compound / unilateral flags. Plus
// "Your strength" from the lifter's own history (`HistoryProfile`).
//
// Reachable from SubstituteExerciseSheet, CoachRequestScreen preview rows,
// LibraryScreen, and CustomRoutineEditSheet. Pure UI + DB reads — no
// mutations leave this view.
//
// The "Difficulty chain" section walks adjacent exercises by movement
// pattern + difficulty tier (CoachDatabase.adjacentByDifficulty). The chain
// is rendered as NavigationLinks so users can keep stepping easier/harder
// and back without losing place.

import SwiftUI

struct ExerciseDetailSheet: View {
    let exercise: Exercise
    /// Why the plan has this movement, when it was opened from a generated row.
    var reason: SlotReason? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ExerciseDetailContent(exercise: exercise, reason: reason)
            }
            .navigationTitle("Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
        }
        .presentationBackground(Color.bg)
    }
}

/// Inner content view — extracted so chain-navigation NavigationLinks can
/// push a new copy of the same UI without nesting NavigationStacks.
private struct ExerciseDetailContent: View {
    let exercise: Exercise
    /// Nil on pages pushed from this one: the reason is about the plan's row.
    var reason: SlotReason? = nil

    /// Pre-curated substitutes from `exercise_substitutions`, loaded once
    /// per pushed instance. Ranked by similarity score. The DB query takes
    /// a recursive lock; per-render evaluation would be wasted churn.
    @State private var substitutes: [ExerciseSubstitute] = []

    /// Adjacent easier/harder peers by movement pattern + difficulty tier
    /// (CoachDatabase.adjacentByDifficulty). Cached once per pushed instance
    /// for the same reason as `substitutes` — see comment above.
    @State private var adjacency: (easier: Exercise?, harder: Exercise?) = (nil, nil)

    /// `(slug, role, label)` muscle relations feeding the muscle chip row.
    /// Cached once per pushed instance alongside `substitutes` and
    /// `adjacency` — see comment above.
    @State private var muscles: [(slug: String, role: String, label: String)] = []
    /// "More like this" (on-device embeddings). Empty until computed, and stays
    /// empty when the system has no embedding asset, which hides the section.
    @State private var similar: [Exercise] = []
    /// Catalog coaching text (faults, injury notes, variations); nil hides
    /// those sections, which is the case for custom exercises.
    @State private var catalogNotes: ExerciseCatalogNotes?
    @EnvironmentObject private var memoryStore: MemoryStore
    @EnvironmentObject private var sessionStore: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false

    /// What the lifter's own history says about this exercise; nil hides the
    /// section (no loaded history yet, or bodyweight only).
    private var strength: ExerciseStrengthSummary? {
        let history = sessionStore.historyProfile
        return history.profile(forExerciseNamed: exercise.name).flatMap {
            ExerciseStrengthSummary(profile: $0, defaultReps: exercise.defaultReps,
                                    usesImperial: memoryStore.memory.usesImperial, now: Date(),
                                    detraining: history.detraining)
        }
    }

    var body: some View {
        let adj = adjacency
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                metaBadges
                if let reason {
                    section(title: "Why this exercise") {
                        Text(reason.text)
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                    }
                    .accessibilityIdentifier("detail-slot-reason")
                }
                heroImage
                muscleChips
                if let strength {
                    section(title: "Your strength") {
                        ExerciseStrengthView(summary: strength)
                    }
                }
                if let desc = exercise.description, !desc.isEmpty {
                    section(title: exercise.isCustom ? "Notes" : "Overview") {
                        Text(desc)
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                    }
                }
                if let inst = exercise.instructions, !inst.isEmpty {
                    section(title: "How to") {
                        Text(inst)
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                    }
                }
                if !exercise.cues.isEmpty {
                    section(title: "Cues") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(exercise.cues, id: \.self) { cue in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("·")
                                        .font(.monoS)
                                        .foregroundStyle(Color.ink3)
                                    Text(cue)
                                        .styled(.body)
                                        .foregroundStyle(Color.ink2)
                                }
                            }
                        }
                    }
                }
                if let notes = catalogNotes, !notes.commonCompensations.isEmpty {
                    section(title: "Common faults") {
                        bulletList(notes.commonCompensations)
                    }
                    .accessibilityIdentifier("detail-common-faults")
                }
                if let injury = catalogNotes?.injuryPreventionNotes {
                    section(title: "Injury prevention") {
                        Text(injury)
                            .styled(.body)
                            .foregroundStyle(Color.ink2)
                    }
                    .accessibilityIdentifier("detail-injury-prevention")
                }
                if hasDefaults {
                    section(title: "Defaults") {
                        defaultsGrid
                    }
                }
                if let notes = catalogNotes, !notes.labeledRows.isEmpty {
                    section(title: "Variations and notes") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(notes.labeledRows, id: \.label) { row in
                                labeledNote(row.label, row.text)
                            }
                        }
                    }
                    .accessibilityIdentifier("detail-variations")
                }
                watchDemoButton
                if hasFreeTextChain {
                    section(title: "Coach notes") {
                        freeTextChainRows
                    }
                }
                if !substitutes.isEmpty {
                    section(title: "Swaps") {
                        VStack(spacing: 8) {
                            ForEach(substitutes) { sub in
                                substituteLink(sub)
                            }
                        }
                    }
                }
                if !similar.isEmpty {
                    section(title: "More like this") {
                        VStack(spacing: 8) {
                            ForEach(similar) { ex in
                                similarLink(ex)
                            }
                        }
                    }
                }
                if adj.easier != nil || adj.harder != nil {
                    section(title: "Difficulty chain") {
                        VStack(spacing: 8) {
                            if let e = adj.easier {
                                chainLink(direction: .easier, peer: e)
                            }
                            if let h = adj.harder {
                                chainLink(direction: .harder, peer: h)
                            }
                        }
                    }
                }
                if exercise.isCustom { deleteButton }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 32)
        }
        .onAppear {
            if substitutes.isEmpty {
                substitutes = CoachDatabase.shared.substitutes(forExerciseId: exercise.id)
            }
            if adjacency.easier == nil && adjacency.harder == nil {
                adjacency = CoachDatabase.shared.adjacentByDifficulty(forExerciseId: exercise.id)
            }
            if muscles.isEmpty {
                muscles = CoachDatabase.shared.musclesForExercise(exercise.id)
            }
            if catalogNotes == nil && !exercise.isCustom {
                catalogNotes = CoachDatabase.shared.catalogNotes(forExerciseId: exercise.id)
            }
        }
        .confirmationDialog("Delete \(exercise.name)?", isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete exercise", role: .destructive) {
                ExerciseLookupCache.shared.userDB?.deleteUserExercise(id: Int64(-exercise.id))
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sessions you have logged with it stay in History.")
        }
        .task(id: exercise.id) {
            guard !exercise.isCustom else { return }
            let target = exercise
            let allowed = DemographicProfile.from(memoryStore.memory).allowedEquipmentSlugs
            let found = await Task.detached(priority: .utility) { () -> [Exercise] in
                guard let index = ExerciseEmbeddings.shared() else { return [] }
                return index.similar(to: target, allowedEquipment: allowed)
            }.value
            similar = found
        }
    }

    private func similarLink(_ peer: Exercise) -> some View {
        NavigationLink {
            ExerciseDetailContent(exercise: peer)
                .navigationTitle("Exercise")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .scaledSystemFont(12, weight: .medium, within: 18)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peer.name)
                        .styled(.body)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                    Text(peer.difficultyLabel)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(11, weight: .semibold)
                    .foregroundStyle(Color.ink3)
            }
            .padding(12)
            .background(Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("detail-similar-\(peer.id)")
    }

    // MARK: - Muscles

    /// What the exercise works, as chips under the hero. Replaced the
    /// front/back anatomy silhouettes on 2026-09-17: the line-art hero
    /// already carries the accent on the primary group, so the diagram was
    /// the same fact in a third palette, and the 154 exercises still on
    /// photos get their muscle information from the same row. Primary
    /// chips take the accent to match the hero; secondary chips are plain.
    /// Stabilisers are left out, keeping the 2026-05-25 call that accessory
    /// groups were noise on this page. Hidden when no muscle rows exist.
    @ViewBuilder
    private var muscleChips: some View {
        let rows = muscles
            .filter { $0.role == "primary" || $0.role == "secondary" }
            .sorted { a, b in
                if a.role != b.role { return a.role == "primary" }
                return a.label < b.label
            }
        if !rows.isEmpty {
            section(title: "Muscles") {
                WrappingFlow(spacing: 6) {
                    ForEach(rows, id: \.slug) { row in
                        if row.role == "primary" {
                            primaryChip(row.label)
                        } else {
                            badge(row.label)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Muscles: " + rows.map {
                    $0.role == "primary" ? "\($0.label) (primary)" : $0.label
                }.joined(separator: ", "))
            }
        }
    }

    private func primaryChip(_ label: String) -> some View {
        Text(label)
            .styled(.micro)
            .foregroundStyle(Color.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentWash)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.accentDim, lineWidth: 0.5))
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(exercise.name)
                .styled(.displayM)
                .foregroundStyle(Color.ink)
            Text(metaLine)
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
    }

    private var metaLine: String {
        if exercise.isCustom { return "Custom exercise" }
        var parts: [String] = []
        if exercise.modalityLabel != "-" { parts.append(exercise.modalityLabel) }
        if exercise.difficultyLabel != "-" { parts.append(exercise.difficultyLabel) }
        if let env = exercise.environment, !env.isEmpty {
            parts.append(env.replacingOccurrences(of: "_", with: " ").capitalized)
        }
        return parts.joined(separator: " · ")
    }

    private var metaBadges: some View {
        WrappingFlow(spacing: 6) {
            if exercise.isCompound { badge("Compound") }
            if exercise.isUnilateral { badge("Unilateral") }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Text("Delete exercise")
                .styled(.body)
                .foregroundStyle(Color.danger)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("custom-exercise-delete")
    }

    @ViewBuilder
    private var watchDemoButton: some View {
        if let urlString = exercise.videoURL, let url = URL(string: urlString) {
            VStack(alignment: .leading, spacing: 6) {
                Link(destination: url) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.rectangle.fill")
                            .scaledSystemFont(14, weight: .semibold)
                        Text("Watch demo")
                            .font(.scaled("SpaceGrotesk-SemiBold", size: 14))
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .scaledSystemFont(12, weight: .medium)
                    }
                    .foregroundStyle(Color.accentInk)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if let attr = exercise.sourceVideoAttribution, !attr.isEmpty {
                    Text(attr)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
            }
        }
    }

    @ViewBuilder
    private var heroImage: some View {
        // Bundle first, network second — the offline-first order ExerciseThumbnail
        // already uses for the same exercise id. The hero used to read only
        // `imageURL`, so tapping a Library row whose 48pt thumbnail had rendered
        // instantly from the bundle showed a spinner and then "Image unavailable"
        // when offline, for the 438 exercises whose image ships inside the app.
        let store = BundledExerciseImage.shared
        if let heroStart = store.heroImage(forID: exercise.id) {
            // Generated line art at hero size (720px), start and end frames
            // crossfading in one figure, on the surface colour: the same
            // drawing the thumbnail showed, larger and slower. The mannequin
            // hero that used to sit here, a grey render on its own white
            // ground, was retired 2026-09-16.
            LineArtHero(start: heroStart, end: store.heroEndImage(forID: exercise.id))
        } else if let bundled = store.image(forID: exercise.id) {
            if store.isTransparent(forID: exercise.id) {
                // Thumbnail-size line art only (no hero export yet): same view.
                LineArtHero(start: bundled, end: store.endImage(forID: exercise.id))
            } else {
                Image(uiImage: bundled)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: ScreenScale.scaled(200))
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        } else if let urlString = exercise.imageURL, let url = URL(string: urlString) {
            VStack(alignment: .leading, spacing: 6) {
                CachedAsyncImage(
                    url: url,
                    loaded: { image in
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                    },
                    placeholder: {
                        ZStack {
                            Color.elevated
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(Color.ink3)
                        }
                    },
                    failure: {
                        ZStack {
                            Color.elevated
                            VStack(spacing: 6) {
                                Image(systemName: "photo")
                                    .scaledSystemFont(22)
                                    .foregroundStyle(Color.ink3)
                                Text("Image unavailable")
                                    .font(.monoXS)
                                    .foregroundStyle(Color.ink3)
                            }
                        }
                    }
                )
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
                Text("Image: free-exercise-db")
                    .font(.monoXS)
                    .foregroundStyle(Color.ink3)
            }
        }
    }

    private func badge(_ label: String) -> some View {
        Text(label)
            .styled(.micro)
            .foregroundStyle(Color.ink3)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            content()
        }
    }

    private func bulletList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("·")
                        .font(.monoS)
                        .foregroundStyle(Color.ink3)
                        .accessibilityHidden(true)
                    Text(item.prefix(1).uppercased() + item.dropFirst())
                        .styled(.body)
                        .foregroundStyle(Color.ink2)
                }
            }
        }
    }

    private func labeledNote(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            Text(text)
                .styled(.body)
                .foregroundStyle(Color.ink2)
        }
        .accessibilityElement(children: .combine)
    }

    private var hasDefaults: Bool {
        exercise.defaultSets != nil
            || (exercise.defaultReps?.isEmpty == false)
            || (exercise.defaultRest?.isEmpty == false)
            || (exercise.defaultDuration?.isEmpty == false)
    }

    private var defaultsGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let s = exercise.defaultSets { defaultRow("Sets", "\(s)") }
            if let r = exercise.defaultReps, !r.isEmpty { defaultRow("Reps", r) }
            if let rest = exercise.defaultRest, !rest.isEmpty { defaultRow("Rest", rest) }
            if let d = exercise.defaultDuration, !d.isEmpty { defaultRow("Duration", d) }
        }
    }

    private func defaultRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            Spacer()
            Text(value)
                .font(.monoS)
                .foregroundStyle(Color.ink)
        }
    }

    private var hasFreeTextChain: Bool {
        (exercise.regression?.isEmpty == false) || (exercise.progression?.isEmpty == false)
    }

    private var freeTextChainRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reg = exercise.regression, !reg.isEmpty {
                freeTextRow(arrow: "arrow.down", label: "Easier", value: reg)
            }
            if let prog = exercise.progression, !prog.isEmpty {
                freeTextRow(arrow: "arrow.up", label: "Harder", value: prog)
            }
        }
    }

    private func freeTextRow(arrow: String, label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: arrow)
                .scaledSystemFont(11, weight: .medium)
                .foregroundStyle(Color.ink3)
            Text(label.uppercased())
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            Spacer(minLength: 6)
            Text(value)
                .styled(.body)
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.trailing)
        }
    }

    private enum ChainDirection {
        case easier, harder
        var symbol: String { self == .easier ? "arrow.down" : "arrow.up" }
        var label: String { self == .easier ? String(localized: "EASIER", comment: "Substitute difficulty") : String(localized: "HARDER", comment: "Substitute difficulty") }
    }

    /// Mirrors `chainLink`'s NavigationLink-into-the-same-content pattern so
    /// substitutes are tappable and step into a fresh `ExerciseDetailContent`
    /// — same as the difficulty chain, no nested NavigationStack.
    private func substituteLink(_ sub: ExerciseSubstitute) -> some View {
        NavigationLink {
            ExerciseDetailContent(exercise: sub.exercise)
                .navigationTitle("Exercise")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.triangle.swap")
                    .scaledSystemFont(12, weight: .medium, within: 18)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(sub.exercise.name)
                            .styled(.body)
                            .foregroundStyle(Color.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text("\(sub.matchPercent)%")
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                    }
                    if !sub.contextLabels.isEmpty {
                        WrappingFlow(spacing: 4) {
                            ForEach(sub.contextLabels, id: \.self) { label in
                                Text(label)
                                    .font(.monoXS)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.bg)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(Color.line, lineWidth: 0.5)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(Color.ink3)
                            }
                        }
                    }
                    if let notes = sub.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Image(systemName: "chevron.right")
                    .scaledSystemFont(12, weight: .medium)
                    .foregroundStyle(Color.ink3)
                    .padding(.top, 2)
            }
            .padding(14)
            .background(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exercise-substitute-\(sub.exercise.id)")
    }

    private func chainLink(direction: ChainDirection, peer: Exercise) -> some View {
        NavigationLink {
            ExerciseDetailContent(exercise: peer)
                .navigationTitle("Exercise")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: direction.symbol)
                    .scaledSystemFont(12, weight: .medium, within: 18)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(direction.label)
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                    Text(peer.name)
                        .styled(.body)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                    Text(peer.difficultyLabel)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(12, weight: .medium)
                    .foregroundStyle(Color.ink3)
            }
            .padding(14)
            .background(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
