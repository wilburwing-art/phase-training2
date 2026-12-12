// SportDaysSheet.swift — every logged sport day, with edit and delete.
//
// Opened from Profile > Plan > Sport days. Before this the only way to
// touch a SportLogEntry was the Today sheet, and only for today's entry, so
// a wrong Health detection (TodayScreen.resolveDetectedActivity writes one
// for a past day) stayed in goal cards and the ski season card for good.
// Edit reuses SportLogSheet; delete asks first, as every other log does.

import SwiftUI

struct SportDaysSheet: View {
    @EnvironmentObject private var sportLogStore: SportLogStore
    @Environment(\.dismiss) private var dismiss

    @State private var editing: SportLogEntry?
    @State private var pendingDelete: SportLogEntry?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if sortedEntries.isEmpty {
                            emptyCard
                        } else {
                            listCard
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Sport days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.accent)
                        .accessibilityIdentifier("sport-days-done")
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Color.bg)
        .confirmationDialog(
            "Delete this sport day?",
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { entry in
            Button("Delete", role: .destructive) {
                sportLogStore.delete(id: entry.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
                .accessibilityIdentifier("sport-days-cancel")
        } message: { entry in
            Text("This removes the \(entry.sport.name) session on \(Self.dateFormatter.string(from: entry.date)) from goals and season totals. It can't be recovered.")
        }
        .sheet(item: $editing) { entry in
            SportLogSheet(date: entry.date, sport: entry.sport, existing: entry) { _, mins, intensity, note in
                var fixed = entry
                fixed.durationMinutes = mins
                fixed.intensity = intensity
                fixed.note = note
                sportLogStore.update(fixed)
            }
        }
    }

    // MARK: - Cards

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("LOGGED")
            VStack(spacing: 0) {
                ForEach(Array(sortedEntries.enumerated()), id: \.element.id) { idx, entry in
                    row(entry)
                    if idx < sortedEntries.count - 1 {
                        Rectangle()
                            .fill(Color.lineSoft)
                            .frame(height: 0.5)
                    }
                }
            }
        }
        .cardSurface()
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("LOGGED")
            Text("No sport days logged yet. Log one from Today on a sport day.")
                .font(.scaled("Inter-Regular", size: 13))
                .foregroundStyle(Color.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private func row(_ entry: SportLogEntry) -> some View {
        HStack(spacing: 10) {
            Button { editing = entry } label: {
                HStack(spacing: 10) {
                    Text(Self.dateFormatter.string(from: entry.date).uppercased())
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                        .frame(width: 84, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.sport.name)
                            .styled(.body)
                            .foregroundStyle(Color.ink)
                        Text("\(entry.durationMinutes) min · \(entry.intensity.label)")
                            .font(.monoXS)
                            .foregroundStyle(Color.ink3)
                        if let note = entry.note, !note.isEmpty {
                            Text(note)
                                .font(.monoXS)
                                .foregroundStyle(Color.ink3)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edit this sport day")
            .accessibilityAction(named: "Delete") { pendingDelete = entry }
            .accessibilityIdentifier("sport-days-row-\(entry.id.uuidString)")

            Button(role: .destructive) { pendingDelete = entry } label: {
                Image(systemName: "trash")
                    .scaledSystemFont(12, within: 44)
                    .foregroundStyle(Color.ink3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Delete \(entry.sport.name) on \(Self.dateFormatter.string(from: entry.date))")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sport-days-delete-\(entry.id.uuidString)")
        }
        .padding(.vertical, 8)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .styled(.micro)
            .foregroundStyle(Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Derived

    /// Newest day first; same-day entries by when they were logged.
    private var sortedEntries: [SportLogEntry] {
        sportLogStore.entries.sorted {
            $0.date != $1.date ? $0.date > $1.date : $0.loggedAt > $1.loggedAt
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d"
        return f
    }()
}

#Preview {
    let defaults = UserDefaults(suiteName: "SportDaysSheetPreview")!
    return SportDaysSheet()
        .environmentObject(SportLogStore(defaults: defaults))
}
