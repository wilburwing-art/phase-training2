// ExercisePickerSheet.swift — searchable picker over coach.db exercises.
//
// Build 76 reorganization: primary filter is a horizontal-scrolling chip
// strip of muscle buckets (Chest / Back / Shoulders / ...) which matches
// how lifters mentally locate exercises. Modality, difficulty, environment,
// compound/iso, and movement category (Push/Pull/Legs/Core/Conditioning)
// are demoted to an "All filters" button that opens ExerciseFilterSheet.
//
// Used by:
//  - DayWorkoutPreviewSheet (swap an exercise → opens with the source
//    exercise's primary muscle bucket pre-selected via initialBucket)
//  - CustomRoutineEditSheet (add an exercise to a custom routine)
//  - LibraryScreen Exercises segment (when wired)

import SwiftUI

struct ExercisePickerSheet: View {
    let title: String
    /// Pre-apply a filter set when the sheet opens. Used by the
    /// swap-from-preview flow to narrow the picker to "similar exercises"
    /// (same muscle bucket + same movement category as the source), saving
    /// the user from re-finding "ok I'm swapping a horizontal-press chest
    /// move, show me alternatives." Defaults to empty (no pre-filter), which
    /// is what the Add-exercise + custom-routine-edit flows want.
    var initialFilters: ExerciseFilters = .init()
    /// What a pick means here, for the A3 explore log. Required so every
    /// caller states it rather than inheriting a wrong default.
    let conversion: ExploreConversionKind
    /// Merge the user's custom exercises into the results. UnmatchedNamesSheet
    /// turns it off: a pick there lands in import_name_map, and a custom
    /// exercise's negative id resolves to no catalog row, so the matched sets
    /// leave the Unmatched list while History keeps showing the raw import name.
    var includesCustomExercises: Bool = true
    let onPick: (Exercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var memoryStore: MemoryStore
    @State private var query: String = ""
    @State private var filters = ExerciseFilters()
    @State private var detailExercise: Exercise? = nil
    @State private var recorder = ExploreRecorder(surface: .exercisePicker)
    @State private var showingFilterSheet = false
    @State private var creatingName: CreateRequest? = nil
    /// Cached catalog query results — refreshed on appear and whenever a
    /// query input (search / filters) changes, instead of re-running
    /// listExercises on every render. Same caching pattern as
    /// LibraryScreen's stockRoutines/exerciseCount.
    @State private var results: [Exercise] = []
    /// True when `results` came from the full catalog because the typed query
    /// found nothing under the current filters — see ExerciseSearch.run. The
    /// banner tells the user, so results outside the visible filter chips
    /// don't look like a bug.
    @State private var broadenedPastFilters = false
    /// Past picker picks per exercise id from the explore log (90-day
    /// retention), read once per sheet. Weights the empty-box browse order.
    @State private var conversionCounts: [Int: Int] = [:]

    private struct CreateRequest: Identifiable {
        let name: String
        var id: String { name }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func pick(_ ex: Exercise) {
        recorder.converted(conversion, itemKind: .exercise, id: String(ex.id), name: ex.name)
        onPick(ex)
        dismiss()
    }

    private func createButton(_ label: String) -> some View {
        Button {
            creatingName = CreateRequest(name: trimmedQuery)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .scaledSystemFont(14, weight: .medium)
                Text(label)
                    .styled(.body)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.accent)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.lineStrong, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("picker-create-custom")
    }

    private func reloadResults() {
        let outcome = ExerciseSearch.run(
            query: query,
            filters: filters,
            userSportSlugs: memoryStore.memory.sports.map(\.slug),
            userDB: includesCustomExercises ? ExerciseLookupCache.shared.userDB : nil
        )
        results = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ExerciseSearch.preferenceOrdered(outcome.exercises,
                                               affinities: memoryStore.memory.exerciseAffinities,
                                               conversions: conversionCounts)
            : outcome.exercises
        broadenedPastFilters = outcome.broadenedPastFilters
        recorder.query(query, results: results.count, tier: outcome.tier?.rawValue,
                       broadened: outcome.broadenedPastFilters)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                VStack(spacing: 0) {
                    searchBar
                    muscleBucketChips
                    filterBar
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            if results.isEmpty {
                                Text(emptyStateMessage)
                                    .font(.monoXS)
                                    .foregroundStyle(Color.ink3)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 40)
                                if includesCustomExercises {
                                    createButton(trimmedQuery.isEmpty
                                                 ? "Create a custom exercise"
                                                 : "Create \u{201C}\(trimmedQuery)\u{201D}")
                                        .padding(.top, 8)
                                }
                            } else {
                                if broadenedPastFilters { broadenedBanner }
                                ForEach(results) { ex in row(ex) }
                                if includesCustomExercises,
                                   let offer = CustomExerciseOffer.trailingRowQuery(query: query, results: results) {
                                    createButton("Can\u{2019}t find it? Create \u{201C}\(offer)\u{201D}")
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.accent)
                }
            }
            .sheet(item: $detailExercise, onDismiss: reloadResults) { ex in
                ExerciseDetailSheet(exercise: ex)
            }
            .sheet(item: $creatingName) { req in
                CustomExerciseCreateSheet(initialName: req.name, initialBucket: filters.bucket) { ex in
                    pick(ex)
                }
            }
            .sheet(isPresented: $showingFilterSheet) {
                ExerciseFilterSheet(filters: $filters)
            }
        }
        .presentationBackground(Color.bg)
        .onAppear {
            filters = initialFilters
            conversionCounts = ExerciseSearch.pickerConversionCounts(
                UserDatabase.defaultStore().listExploreSessions())
            reloadResults()
        }
        .onChange(of: query) { _, _ in reloadResults() }
        .onChange(of: filters) { _, _ in reloadResults() }
        .onDisappear { recorder.flush() }
    }

    private func showDetail(_ ex: Exercise) {
        recorder.opened(.exercise, id: String(ex.id), name: ex.name)
        detailExercise = ex
    }

    // MARK: - Pieces

    /// Empty list copy. A typed query that found nothing anywhere is a
    /// different problem from filters that are too tight, and saying "these
    /// filters" when the user has none set sends them hunting for a filter to
    /// clear.
    private var emptyStateMessage: String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "No exercises match these filters." }
        return "Nothing in the library matches \u{201C}\(trimmed)\u{201D}."
    }

    private var broadenedBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "magnifyingglass")
                .scaledSystemFont(12, weight: .medium)
                .foregroundStyle(Color.ink3)
            Text("No match under the current filters. Showing results from the whole library.")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("picker-broadened-banner")
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .scaledSystemFont(14, weight: .medium)
                .foregroundStyle(Color.ink3)
            TextField("", text: $query,
                      prompt: Text("Search exercises").foregroundColor(Color.ink3))
                .styled(.body)
                .foregroundStyle(Color.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("picker-search")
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

    private var muscleBucketChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", selected: filters.bucket == nil) { filters.bucket = nil }
                ForEach(MuscleBucket.allCases) { bucket in
                    chip(bucket.label, selected: filters.bucket == bucket) {
                        filters.bucket = (filters.bucket == bucket) ? nil : bucket
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            Button {
                showingFilterSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .scaledSystemFont(12, weight: .medium)
                    Text(filters.secondaryCount > 0 ? "All filters (\(filters.secondaryCount))" : "All filters")
                        .styled(.micro)
                }
                .foregroundStyle(filters.secondaryCount > 0 ? Color.accentInk : Color.ink2)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(filters.secondaryCount > 0 ? Color.accent : Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(filters.secondaryCount > 0 ? Color.clear : Color.lineStrong, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            Spacer()

            Text("\(results.count) \(results.count == 1 ? "exercise" : "exercises")")
                .font(.monoXS)
                .foregroundStyle(Color.ink3)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        SelectableChip(label: label, selected: selected, action: action)
    }

    private func row(_ ex: Exercise) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                pick(ex)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ex.name)
                        .styled(.body)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .accessibilityIdentifier("picker-row-name-\(ex.name)")
                    Text(ex.isCustom ? "Custom" : ex.metaLabel(includeCompound: false))
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.lineStrong, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    showDetail(ex)
                } label: {
                    Label("Show details", systemImage: "info.circle")
                }
            }

            Button {
                showDetail(ex)
            } label: {
                Image(systemName: "info.circle")
                    .scaledSystemFont(16, within: 36)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 36, height: 36)
                    .background(Color.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.lineStrong, lineWidth: 0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show details for \(ex.name)")
        }
    }
}

/// Rounded-rect toggle chip shared by the picker's muscle strip and the
/// custom-exercise sheet.
struct SelectableChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .styled(.micro)
                .foregroundStyle(selected ? Color.accentInk : Color.ink2)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Color.accent : Color.surface)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.clear : Color.lineStrong, lineWidth: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
