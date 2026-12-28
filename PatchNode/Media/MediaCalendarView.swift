import SwiftUI
import PatchNodeCore
import MediaKit

/// Releases of the next 30 days from Radarr, Sonarr and Lidarr, day by day.
struct MediaCalendarView: View {
    @Environment(MediaStore.self) private var store
    @AppStorage(RefreshSettings.key) private var refreshInterval = RefreshSettings.defaultInterval

    private struct Day: Identifiable {
        let date: Date
        let releases: [MediaRelease]
        var id: Date { date }
    }

    private var days: [Day] {
        Dictionary(grouping: store.inventory.releases) { Calendar.current.startOfDay(for: $0.date) }
            .map { Day(date: $0.key, releases: $0.value) }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        List {
            ServiceErrorsSection(services: store.services, states: store.states, pauses: store.pauses)
            ForEach(days) { day in
                Section {
                    ForEach(day.releases) { row($0) }
                } header: {
                    Text(day.date, format: .dateTime.weekday(.wide).day().month(.wide))
                }
            }
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle("Upcoming releases")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .overlay {
            if store.hasLoadedOnce && store.inventory.releases.isEmpty {
                ContentUnavailableView("No release in the next 30 days.", systemImage: "calendar")
            }
        }
        .refreshable { await store.refresh(force: true) }
        .polling(every: refreshInterval) { await store.refresh(ifOlderThan: max(refreshInterval - 5, 5)) }
    }

    private func row(_ release: MediaRelease) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: release.title).font(.headline)
                if let detail = release.detail {
                    Text(verbatim: detail).font(.subheadline)
                }
                HStack(spacing: 6) {
                    Text(verbatim: release.kindTitle)
                    if !release.isAllDay {
                        Text(release.date, style: .time).monospacedDigit()
                    }
                    if release.isDownloaded {
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: release.systemImage)
        }
        .accessibilityElement(children: .combine)
    }
}
