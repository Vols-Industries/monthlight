import SwiftUI

struct FitnessScreen: View {
    @State private var data = FitnessData.read()
    @State private var refreshing = false
    @State private var status = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    FitnessPanel(data: data, expanded: true)
                    Button { Task { await connect() } } label: {
                        Label("Connect Apple Health", systemImage: "heart.text.clipboard")
                            .frame(maxWidth: .infinity).padding(8)
                    }.buttonStyle(.borderedProminent).disabled(refreshing)
                    Text("Allow access to activity, steps, walking/running distance, workouts and heart rate. Missing or unshared data appears as —. Health data stays on your iPhone.").font(.footnote).foregroundStyle(.secondary)
                    Link("Privacy policy", destination: AppLinks.privacy).font(.footnote)
                    Text("Add the widget: hold your Home Screen → Edit → Add Widget → Monthlight → Fitness dashboard.").font(.footnote).foregroundStyle(.secondary)
                    if refreshing { ProgressView("Updating Health data…") }
                    if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                }.padding(20)
            }.background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle("Fitness dashboard").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }.disabled(refreshing) }
                }
                .task { await refresh() }
                .refreshable { await refresh() }
                .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
        }
    }
    private func connect() async {
        guard !refreshing else { return }; refreshing = true
        defer { refreshing = false }
        do { try await FitnessStore.shared.connect(); data = FitnessData.read(); status = "" }
        catch { status = "Health data could not refresh. Unlock your iPhone and check Health permissions." }
    }
    private func refresh() async {
        guard !refreshing else { return }; refreshing = true
        defer { refreshing = false }
        do { try await FitnessStore.shared.refresh(); data = FitnessData.read(); status = "" }
        catch { status = "Could not update Health data. Showing the last available snapshot." }
    }
}
