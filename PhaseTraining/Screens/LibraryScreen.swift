// LibraryScreen.swift — browse the bundled coach.db catalog.
//
// Two segments:
//   - Exercises: 7-tile LazyVGrid landing (LibraryTile cases). Tap a tile to
//     push LibraryMuscleScreen, which owns search + secondary filters scoped
//     to that muscle group.
//   - Workouts:  custom routines strip at top, then category tile grids that
//                drill into WorkoutCategoryScreen — BY SPORT (tiles built at
//                runtime from routine_sports/sport_categories) and BY GOAL
//                (WorkoutGoalTile over routines.goal, with a catch-all
//                Mobility & Recovery tile). Search results stay flat across
//                both sources.
//
// Reads CoachDatabase.listExercises / listRoutines / goalCounts. Pure read
// view — picking a row opens a detail sheet; no mutations.

import SwiftUI

struct LibraryScreen: View {
    enum Segment: String, CaseIterable, Hashable {
        case exercises, routines  // raw value kept as "routines" to avoid a UserDefaults / state migration; UI label is "Workouts".

        var label: String {
            switch self {
            case .exercises: return String(localized: "Exercises", comment: "Library tab")
            case .routines:  return String(localized: "Workouts", comment: "Library tab")
            }
        }
    }

    @EnvironmentObject private var customStore: CustomRoutineStore
    @EnvironmentObject private var memoryStore: MemoryStore
    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var tabSelection: TabSelectionStore

    @State private var segment: Segment = .exercises
    @State private var query: String = ""
    @State private var detailExercise: Exercise? = nil
    @State private var editingRoutine: CustomRoutine? = nil
    @State private var sportTiles: [WorkoutSportTile] = []
    @State private var detailWorkoutScope: WorkoutCategoryScreen.Scope? = nil
    /// Set by the edit sheet's "Start workout" button (via onStartNow); the
    /// sheet dismisses itself and we run the start in `.sheet(onDismiss:)` so
    /// the in-progress-session alert isn't racing the sheet's dismissal.
    @State private var pendingStart: CustomRoutine? = nil
    /// A start request deferred behind the "you have a workout in progress"
    /// confirmation. nil = no pending confirmation.
    @State private var trampleTarget: CustomRoutine? = nil
    @State private var showTrampleConfirm = false
    /// Bundled stock workouts from coach.db (`routines` table). Loaded once
    /// on appear and cached — `listRoutines()` is heavier than the audit
    /// expects when fired on every render. Tap a row → read-only preview.
    @State private var stockRoutines: [BundledRoutineRow] = []
    @State private var previewingStock: BundledRoutineRow? = nil
    /// A3 explore log for this tab visit (ExploreSession.swift).
    @State private var recorder = ExploreRecorder(surface: .library)
    /// Unfiltered catalog exercise count for the eyebrow trailing slot.
    /// Cached once on appear like `stockRoutines` — the count is a full
    /// 551-row catalog query and the bundled catalog never changes
    /// mid-session.
    @State private var exerciseCount: Int = 0

    /// Search field only appears once the user has accumulated enough custom
    /// routines to make filtering useful.
    private static let routineSearchThreshold = 5

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                VStack(spacing: 0) {
                    TabHeader(
                        eyebrow: "LIBRARY",
                        eyebrowTrailing: libraryEyebrowTrailing,
                        title: "Library",
                        subtitle: "Browse every exercise and workout."
                    )
                    segmentControl
                    // Search is available on BOTH segments now. Gating it to
                    // .routines left the Exercises segment tile-only, so a user
                    // who knew a lift by name had to guess which of 7 muscle
                    // tiles owned it — and 19 catalog rows (Assault Bike,
                    // Jump Rope, Tibialis Raise, Neck Bridge, …) map to none of
                    // the tiles' member slugs and were unreachable entirely.
                    if segment == .exercises || showSearchBar {
                        searchBar
                    }
                    if segment == .routines {
                        createCustomCTA
                    }
                    list
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: LibraryTile.self) { tile in
                LibraryMuscleScreen(tile: tile)
            }
            .navigationDestination(item: $detailWorkoutScope) { scope in
                WorkoutCategoryScreen(scope: scope)
            }
            .sheet(item: $detailExercise) { ex in
                ExerciseDetailSheet(exercise: ex)
            }
            .sheet(item: $editingRoutine, onDismiss: {
                // Run the deferred start after the sheet is fully gone so the
                // in-progress-session alert presents cleanly.
                if let c = pendingStart {
                    pendingStart = nil
                    requestStart(c)
                }
            }) { routine in
                CustomRoutineEditSheet(routine: routine, onStartNow: { pendingStart = $0 })
            }
            .alert("Workout in progress", isPresented: $showTrampleConfirm, presenting: trampleTarget) { target in
                Button("Discard & start", role: .destructive) {
                    sessionStore.clearActive()
                    performStart(target)
                }
                Button("Keep current", role: .cancel) { trampleTarget = nil }
            } message: { _ in
                Text("You have an unfinished workout. Starting a new one discards its logged sets.")
            }
            .sheet(item: $previewingStock) { row in
                BundledRoutinePreviewSheet(row: row)
            }
            .onAppear {
                // Cache the stock routines list once per screen lifetime.
                // The DB query takes a recursive lock; running it on every
                // render of the Workouts segment is unnecessary churn.
                if stockRoutines.isEmpty {
                    stockRoutines = CoachDatabase.shared.listRoutines(listedOnly: true)
                }
                // COUNT(*), not a full 21-column SELECT decoded into 582
                // Exercise structs just to read `.count` off it.
                if exerciseCount == 0 {
                    exerciseCount = CoachDatabase.shared.exerciseCount()
                }
                // Sport tiles for the Workouts segment grid — DB-driven so
                // new coach.db sports surface without a Swift change.
                if sportTiles.isEmpty {
                    sportTiles = CoachDatabase.shared.listRoutineSports().map {
                        WorkoutSportTile(slug: $0.slug, name: $0.name, routineCount: $0.count)
                    }
                }
            }
            .onChange(of: query) { _, _ in recordQuery() }
            .onChange(of: segment) { _, _ in recordQuery() }
            .onDisappear { recorder.flush() }
        }
        .preferredColorScheme(.dark)
    }

    /// Record the query against whichever segment it is filtering. The
    /// exercise segment goes through the tiered search, so the tier is kept;
    /// the workouts segment filters in memory by name.
    private func recordQuery() {
        switch segment {
        case .exercises:
            let r = CoachDatabase.shared.searchExercises(search: query)
            recorder.query(query, results: r.exercises.count, tier: r.tier.rawValue)
        case .routines:
            let customs = customStore.routines.filter { $0.name.localizedCaseInsensitiveContains(query) }
            let stock = stockRoutines.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                    || ($0.description ?? "").localizedCaseInsensitiveContains(query)
            }
            recorder.query(query, results: customs.count + stock.count)
        }
    }

    /// Counts for the eyebrow trailing slot — exercise total comes from the
    /// catalog (cached in `exerciseCount` on appear), workout count comes
    /// from CustomRoutineStore. Format: "<n> EX · <n> WORKOUTS" (UI glossary
    /// uses "Workouts" not "Routines").
    private var libraryEyebrowTrailing: String {
        let routineCount = customStore.routines.count + stockRoutines.count
        return "\(exerciseCount) EX · \(routineCount) WORKOUTS"
    }

    /// Search appears in Workouts once there's enough to filter — the bundled
    /// stock library (~148 rows) already clears the threshold on its own, so
    /// the bar shows from the first launch when stock is loaded.
    private var showSearchBar: Bool {
        (customStore.routines.count + stockRoutines.count) >= Self.routineSearchThreshold
    }

    // MARK: - Create custom CTA (Routines segment only)

    /// Manual-build entry point. Coach-driven generation lives behind the
    /// floating chat bubble (RootTabView overlay), so the Library CTA owns
    /// the "I'll pick exercises myself" flow exclusively. Tap → fresh empty
    /// CustomRoutine + open the edit sheet, where the user can name it and
    /// add exercises from the picker.
    private var createCustomCTA: some View {
        Button {
            editingRoutine = CustomRoutine.makeBlank()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .scaledSystemFont(16, weight: .medium, within: 24)
                    .foregroundStyle(Color.accentInk)
                    .frame(width: 24, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Build a workout")
                        .styled(.displayS)
                        .foregroundStyle(Color.accentInk)
                    Text("Pick exercises yourself")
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
        .accessibilityIdentifier("library-create-custom")
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    // MARK: - Segment control

    private var segmentControl: some View {
        HStack(spacing: 6) {
            ForEach(Segment.allCases, id: \.self) { seg in
                Button {
                    segment = seg
                    query = ""
                } label: {
                    Text(seg.label)
                        .styled(.micro)
                        .foregroundStyle(segment == seg ? Color.accentInk : Color.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(segment == seg ? Color.accent : Color.surface)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(segment == seg ? Color.clear : Color.lineStrong, lineWidth: 0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .scaledSystemFont(14, weight: .medium)
                .foregroundStyle(Color.ink3)
            TextField("", text: $query,
                      prompt: Text("Search \(segment.label.lowercased())").foregroundColor(Color.ink3))
                .styled(.body)
                .foregroundStyle(Color.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .scaledSystemFont(14)
                        .foregroundStyle(Color.ink3)
                        .accessibilityLabel("Clear search")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.lineStrong, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    // MARK: - Tile grid (Exercises segment)

    /// 7-tile landing for the Exercises segment. Each tile is a
    /// `NavigationLink` carrying a `LibraryTile`; the destination
    /// (`LibraryMuscleScreen`) is registered on the enclosing
    /// `NavigationStack` via `.navigationDestination(for: LibraryTile.self)`.
    /// Global exercise search across the whole catalog — the thing the tab
    /// lacked. Backed by the same `listExercises` query ExercisePickerSheet and
    /// LibraryMuscleScreen use, with no muscle filter, so nothing in the
    /// catalog is unreachable by name.
    ///
    /// Deliberately does NOT apply `hideOtherSports`: if the user typed the
    /// name, they want the exercise, not a sport-relevance opinion about it.
    private var exerciseSearchResults: some View {
        ScrollView {
            if searchResults.isEmpty {
                searchEmptyState
            } else {
                VStack(spacing: 8) {
                    ForEach(searchResults) { ex in
                        ExerciseTile(vm: .init(
                            leading: .thumb(exerciseID: ex.id, urlString: ex.thumbnailURL ?? ex.imageURL),
                            title: ex.name,
                            meta: ex.metaLabel(),
                            trailing: .chevron,
                            onTap: {
                                recorder.opened(.exercise, id: String(ex.id), name: ex.name)
                                detailExercise = ex
                            }
                        ))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
        }
    }

    private var searchResults: [Exercise] {
        CoachDatabase.shared.listExercises(
            search: query,
            muscleSlugs: [],
            patternSlugs: [],
            modality: nil,
            difficulty: nil,
            environment: nil,
            compoundOnly: nil,   // nil = no filter; false would mean isolation-only
            userSportSlugs: []
        )
    }

    private var tileGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(LibraryTile.allCases) { tile in
                    NavigationLink(value: tile) {
                        tileFace(tile)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("library-tile-\(tile.rawValue)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
    }

    private func tileFace(_ tile: LibraryTile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MuscleFigure(group: tile.figureBucket, side: tile.figureBucket.naturalSide)
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            Text(tile.label)
                .styled(.displayS)
                .foregroundStyle(Color.ink)
            HStack(spacing: 4) {
                Text("Browse")
                    .styled(.micro)
                    .foregroundStyle(Color.ink3)
                Image(systemName: "chevron.right")
                    .scaledSystemFont(10, weight: .medium)
                    .foregroundStyle(Color.ink3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - List

    @ViewBuilder
    private var list: some View {
        switch segment {
        case .exercises:
            if query.isEmpty {
                tileGrid
            } else {
                exerciseSearchResults
            }

        case .routines:
            let allCustoms = customStore.routines
            let filteredCustoms = query.isEmpty
                ? allCustoms
                : allCustoms.filter { $0.name.localizedCaseInsensitiveContains(query) }
            let filteredStock = query.isEmpty
                ? stockRoutines
                : stockRoutines.filter {
                    $0.name.localizedCaseInsensitiveContains(query)
                        || ($0.description ?? "").localizedCaseInsensitiveContains(query)
                }
            if allCustoms.isEmpty && stockRoutines.isEmpty {
                routinesEmptyState
            } else if query.isEmpty {
                // Tile landing: custom strip at top (always visible — the
                // user's own workouts shouldn't hide behind a category),
                // then by-sport and by-goal grids. Mirrors the Exercises
                // segment's 7-tile design.
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if !filteredCustoms.isEmpty {
                            workoutsSectionHeader("YOUR WORKOUTS")
                            ForEach(filteredCustoms) { c in
                                ExerciseTile(vm: .init(
                                    leading: .icon(systemName: "figure.strengthtraining.traditional"),
                                    title: c.name.isEmpty ? "Untitled workout" : c.name,
                                    meta: customSubtitle(c),
                                    trailing: .iconButton(
                                        systemName: "play.fill",
                                        accessibilityLabel: "Start workout",
                                        onTap: { requestStart(c) }
                                    ),
                                    onTap: {
                                        recorder.opened(.customRoutine, id: c.id, name: c.name)
                                        editingRoutine = c
                                    }
                                ))
                                .accessibilityIdentifier("library-custom-routine-\(c.id)")
                            }
                        }
                        workoutsSectionHeader("BY SPORT")
                            .padding(.top, 12)
                        workoutTileGrid(
                            sportTiles.map { tile in
                                (id: "library-tile-sport-\(tile.slug)",
                                 label: tile.name, symbol: tile.symbol, count: tile.routineCount)
                            },
                            onTap: { detailWorkoutScope = .sport(sportTiles[$0]) }
                        )
                        workoutsSectionHeader("BY GOAL")
                        workoutTileGrid(
                            WorkoutGoalTile.allCases.map { tile in
                                let count = tile == .other
                                    ? CoachDatabase.shared.listRoutines(goals: [], listedOnly: true).count
                                    : CoachDatabase.shared.listRoutines(goals: tile.memberGoals, listedOnly: true).count
                                return (id: "library-tile-goal-\(tile.rawValue)",
                                        label: tile.label, symbol: tile.symbol, count: count)
                            },
                            onTap: { detailWorkoutScope = .goal(WorkoutGoalTile.allCases[$0]) }
                        )
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                }
            } else if filteredCustoms.isEmpty && filteredStock.isEmpty {
                searchEmptyState
            } else {
                // Search results stay a flat list across both sources —
                // categories are for browsing, not finding a known name.
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if !filteredCustoms.isEmpty {
                            workoutsSectionHeader("YOUR WORKOUTS")
                            ForEach(filteredCustoms) { c in
                                ExerciseTile(vm: .init(
                                    leading: .icon(systemName: "figure.strengthtraining.traditional"),
                                    title: c.name.isEmpty ? "Untitled workout" : c.name,
                                    meta: customSubtitle(c),
                                    trailing: .iconButton(
                                        systemName: "play.fill",
                                        accessibilityLabel: "Start workout",
                                        onTap: { requestStart(c) }
                                    ),
                                    onTap: {
                                        recorder.opened(.customRoutine, id: c.id, name: c.name)
                                        editingRoutine = c
                                    }
                                ))
                                .accessibilityIdentifier("library-custom-routine-\(c.id)")
                            }
                        }
                        if !filteredStock.isEmpty {
                            workoutsSectionHeader("BROWSE LIBRARY")
                                .padding(.top, filteredCustoms.isEmpty ? 0 : 12)
                            ForEach(filteredStock) { row in
                                ExerciseTile(vm: .init(
                                    leading: .icon(systemName: "books.vertical.fill"),
                                    title: row.name,
                                    meta: stockSubtitle(row),
                                    trailing: .chevron,
                                    onTap: {
                                        recorder.opened(.routine, id: String(row.id), name: row.name)
                                        previewingStock = row
                                    }
                                ))
                                .accessibilityIdentifier("library-stock-routine-\(row.id)")
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                }
            }
        }
    }

    /// Two-column grid wrapper shared by the sport and goal tile sections.
    /// Items carry (accessibilityID, label, symbol, optional program count)
    /// plus a parallel action closure so the tap target wraps the tile face
    /// in a plain Button.
    private func workoutTileGrid(
        _ items: [(id: String, label: String, symbol: String, count: Int?)],
        onTap: @escaping (Int) -> Void
    ) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                Button { onTap(idx) } label: {
                    workoutTileFace(item.label, symbol: item.symbol, count: item.count)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(item.id)
            }
        }
    }

    @ViewBuilder
    private func workoutTileFace(_ label: String, symbol: String, count: Int?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .scaledSystemFont(22, weight: .regular)
                .foregroundStyle(Color.accent)
            Text(label)
                .styled(.displayS)
                .foregroundStyle(Color.ink)
            HStack(spacing: 4) {
                if let count {
                    Text("\(count) \(count == 1 ? "program" : "programs")")
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                } else {
                    Text("Browse")
                        .styled(.micro)
                        .foregroundStyle(Color.ink3)
                }
                Image(systemName: "chevron.right")
                    .scaledSystemFont(10, weight: .medium)
                    .foregroundStyle(Color.ink3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// Section label between the user's own workouts and the bundled stock
    /// library inside the Workouts segment.
    private func workoutsSectionHeader(_ text: String) -> some View {
        HStack {
            Text(text)
                .styled(.micro)
                .foregroundStyle(Color.ink3)
            Spacer()
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    /// Meta line for a stock routine row — duration / exercise count and any
    /// available difficulty + goal tags. Mirrors the shape of customSubtitle.
    private func stockSubtitle(_ row: BundledRoutineRow) -> String {
        var parts: [String] = []
        if let mins = row.durationMinutes { parts.append("\(mins) min") }
        parts.append("\(row.exerciseCount) ex")
        if let d = row.difficulty, !d.isEmpty { parts.append(d.capitalized) }
        if let g = row.goal, !g.isEmpty { parts.append(g.replacingOccurrences(of: "_", with: " ").capitalized) }
        return parts.joined(separator: " · ")
    }

    /// First-time / no-customs state for the Routines segment. CTA above the
    /// list already prompts to create one — this copy reinforces it.
    private var routinesEmptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .scaledSystemFont(22)
                .foregroundStyle(Color.ink3)
            Text("Saved workouts show up here.")
                .styled(.body)
                .foregroundStyle(Color.ink2)
                .multilineTextAlignment(.center)
            Text("Tap Build a workout to assemble one.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Used by both segments when a search query returns no rows.
    private var searchEmptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .scaledSystemFont(22)
                .foregroundStyle(Color.ink3)
            Text("Nothing matches")
                .styled(.body)
                .foregroundStyle(Color.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func customSubtitle(_ c: CustomRoutine) -> String {
        let count = c.exercises.count
        return count == 1 ? "1 movement" : "\(count) movements"
    }

    // MARK: - Start a saved / built workout as today's session

    /// Entry point for both the row play button and the edit sheet's "Start
    /// workout" action. Guards an in-progress session behind a confirmation so
    /// a stray tap can't discard logged sets.
    private func requestStart(_ custom: CustomRoutine) {
        guard !custom.exercises.isEmpty else { return }
        if sessionStore.active != nil {
            trampleTarget = custom
            showTrampleConfirm = true
        } else {
            performStart(custom)
        }
    }

    /// Bridge the routine into the active-session runtime and jump to the
    /// Today tab, where TodayTab routes a fresh active session to the log.
    private func performStart(_ custom: CustomRoutine) {
        recorder.converted(.startRoutine, itemKind: .customRoutine, id: custom.id, name: custom.name)
        sessionStore.saveActive(sessionStore.createSession(from: custom.toWorkoutTemplate()))
        trampleTarget = nil
        tabSelection.selected = .today
    }

}

// MARK: - Stock routine read-only preview
//
// Opens when the user taps a row in the new "BROWSE LIBRARY" section of the
// Workouts segment. Read-only by intent — the 148 stock routines shipped in
// coach.db are reference material; the user's own copies live in
// CustomRoutineStore. Loads the routine's exercises on appear (one indexed
// query via CoachDatabase). Forking to a custom is a deliberate follow-up.
struct BundledRoutinePreviewSheet: View {
    let row: BundledRoutineRow
    @State private var exercises: [RoutineExercise] = []
    @Environment(\.dismiss) private var dismiss

    private var headerMeta: String {
        var parts: [String] = []
        if let mins = row.durationMinutes { parts.append("\(mins) min") }
        parts.append("\(row.exerciseCount) ex")
        if let d = row.difficulty, !d.isEmpty { parts.append(d.capitalized) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.name)
                                .font(.scaled("SpaceGrotesk-SemiBold", size: 22))
                                .foregroundStyle(Color.ink)
                            Text(headerMeta)
                                .styled(.micro)
                                .foregroundStyle(Color.ink3)
                            if let desc = row.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.scaled("Inter-Regular", size: 14))
                                    .foregroundStyle(Color.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 4)
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("EXERCISES")
                                .styled(.micro)
                                .foregroundStyle(Color.ink3)
                            if exercises.isEmpty {
                                Text("Loading…")
                                    .font(.scaled("Inter-Regular", size: 14))
                                    .foregroundStyle(Color.ink3)
                            } else {
                                ForEach(exercises) { ex in
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Text("\(ex.position + 1)")
                                            .font(.monoXS)
                                            .foregroundStyle(Color.ink3)
                                            .frame(width: 18, alignment: .trailing)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(ex.name)
                                                .font(.scaled("SpaceGrotesk-SemiBold", size: 15))
                                                .foregroundStyle(Color.ink)
                                            if let line = setRepLine(ex) {
                                                Text(line)
                                                    .font(.monoXS)
                                                    .foregroundStyle(Color.ink3)
                                            }
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 12)
                                    .background(Color.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.line, lineWidth: 0.5)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
            .onAppear {
                if exercises.isEmpty {
                    exercises = CoachDatabase.shared.exercises(forRoutineId: row.id)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func setRepLine(_ ex: RoutineExercise) -> String? {
        var parts: [String] = []
        if let s = ex.sets { parts.append("\(s) sets") }
        if let r = ex.reps, !r.isEmpty { parts.append(r) }
        if let rest = ex.rest, !rest.isEmpty { parts.append("rest \(rest)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
