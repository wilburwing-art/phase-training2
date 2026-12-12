#if DEBUG
import SwiftUI

/// DEBUG-only list of stored MetricKit reports. Tapping a row shares the raw JSON.
struct DiagnosticReportsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reports: [DiagnosticReport] = []
    @State private var shareURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if reports.isEmpty {
                    Text("No reports yet. iOS delivers them at most once a day.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    List(reports, id: \.url) { report in
                        Button {
                            shareURL = report.url
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(report.date.formatted(date: .abbreviated, time: .shortened))
                                Text(report.kinds.isEmpty ? "unreadable" : report.kinds.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Crash & hang reports")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { reports = DiagnosticPayloadStore.shared.list() }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }
}
#endif
