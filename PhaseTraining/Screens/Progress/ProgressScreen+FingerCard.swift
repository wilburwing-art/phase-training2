// ProgressScreen+FingerCard.swift — max-hang finger strength over time.
//
// Shown to a lifter who climbs, or who has logged a test: the latest result
// as a share of body weight, a sparkline across tests, and the way to log one.

import SwiftUI

extension ProgressScreen {

    var fingerStrengthCard: some View {
        let tests = memoryStore.memory.maxHangTests.sorted { $0.date < $1.date }
        return Group {
            if memoryStore.memory.climbs || !tests.isEmpty {
                card(title: "FINGER STRENGTH") {
                    VStack(alignment: .leading, spacing: 10) {
                        if let latest = tests.last {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(latest.percentLabel)
                                    .font(.scaled("JetBrainsMono-SemiBold", size: 18))
                                    .foregroundStyle(Color.ink)
                                    .accessibilityIdentifier("progress-finger-latest")
                                Spacer()
                                Text("\(tests.count) test\(tests.count == 1 ? "" : "s")")
                                    .font(.monoXS)
                                    .foregroundStyle(Color.ink3)
                            }
                            if tests.count >= 2 {
                                let pts = tests.map { $0.ratio * 100 }
                                BodyWeightSpark(points: pts, minValue: pts.min() ?? 0, maxValue: pts.max() ?? 1)
                                    .frame(height: 44)
                                    .accessibilityElement()
                                    .accessibilityLabel("Finger strength trend")
                                    .accessibilityValue(ChartSpeech.seriesValue(
                                        pts, unit: "%", decimals: 0, noun: "test", nounPlural: "tests") ?? "")
                            }
                            Text("Max hang, 20mm edge, 10 seconds.")
                                .font(.monoXS)
                                .foregroundStyle(Color.ink3)
                            testRows(tests.reversed().map { ($0.id, $0.date, $0.percentLabel) },
                                     idPrefix: "progress-finger") { id in
                                pendingMaxHangDelete = tests.first { $0.id == id }
                            }
                        } else {
                            Text("Test a 10-second max hang on a 20mm edge to track finger strength.")
                                .font(.monoXS)
                                .foregroundStyle(Color.ink3)
                        }
                        Button {
                            presentingMaxHangSheet = true
                        } label: {
                            Text("Log a test")
                                .styled(.micro)
                                .foregroundStyle(Color.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("progress-finger-log")
                    }
                }
                .sheet(isPresented: $presentingMaxHangSheet) {
                    MaxHangTestSheet().environmentObject(memoryStore)
                }
                .confirmationDialog(
                    "Delete this test?",
                    isPresented: Binding(get: { pendingMaxHangDelete != nil },
                                         set: { if !$0 { pendingMaxHangDelete = nil } }),
                    presenting: pendingMaxHangDelete
                ) { test in
                    Button("Delete", role: .destructive) {
                        memoryStore.update { $0.removeMaxHangTest(id: test.id) }
                        pendingMaxHangDelete = nil
                    }
                    Button("Cancel", role: .cancel) { pendingMaxHangDelete = nil }
                        .accessibilityIdentifier("progress-finger-cancel")
                } message: { test in
                    Text("This removes the \(Self.testDate(test.date)) max hang. Hangboard loads then come from the test before it. It can't be recovered.")
                }
            }
        }
    }

    static func testDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// One row per logged test, newest first, each with a delete button that
    /// asks first. Shared by the finger-strength and ski-readiness cards.
    func testRows(_ rows: [(id: UUID, date: Date, value: String)],
                  idPrefix: String,
                  onDelete: @escaping (UUID) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.id) { row in
                HStack(spacing: 10) {
                    Text(Self.testDate(row.date).uppercased())
                        .font(.monoXS)
                        .foregroundStyle(Color.ink3)
                    Spacer(minLength: 8)
                    Text(row.value)
                        .font(.monoXS)
                        .foregroundStyle(Color.ink2)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                    Button(role: .destructive) { onDelete(row.id) } label: {
                        Image(systemName: "trash")
                            .scaledSystemFont(12, within: 44)
                            .foregroundStyle(Color.ink3)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Delete the \(Self.testDate(row.date)) test")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(idPrefix)-delete-\(row.id.uuidString)")
                }
            }
        }
    }
}
