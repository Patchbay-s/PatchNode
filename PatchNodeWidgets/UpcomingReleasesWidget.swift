import WidgetKit
import SwiftUI
import PatchNodeCore

/// Coming films, episodes and albums (home screen only).
struct UpcomingReleasesWidget: Widget {
    let kind = "PatchNodeUpcomingReleases"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            UpcomingReleasesView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Upcoming releases")
        .description("Coming films, episodes and albums from Radarr, Sonarr and Lidarr.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct UpcomingReleasesView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    private var maxRows: Int {
        switch family {
        case .systemSmall: 3
        case .systemLarge: 9
        default: 4
        }
    }

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 5) {
                Label("Upcoming releases", systemImage: "calendar")
                    .font(.caption.bold())
                    .lineLimit(1)
                    .widgetAccentable()
                if let upcoming = snapshot.upcoming {
                    // The file may be from yesterday: what is past is left out.
                    let today = Calendar.current.startOfDay(for: entry.date)
                    let coming = upcoming.filter { $0.date >= today }
                    if coming.isEmpty {
                        Text("No release in the next 30 days.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(coming.prefix(maxRows)) { release in
                        UpcomingReleaseRow(release: release, isSmall: family == .systemSmall)
                    }
                } else {
                    Text("Add Radarr, Sonarr or Lidarr in PatchNode.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                DataAgeFooter(entry: entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            NoDataView()
        }
    }
}

private struct UpcomingReleaseRow: View {
    let release: SharedSnapshot.UpcomingRelease
    let isSmall: Bool

    var body: some View {
        if isSmall {
            VStack(alignment: .leading, spacing: 0) {
                title
                date
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                title
                if let detail = release.detail {
                    Text(verbatim: detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive()
                }
                Spacer(minLength: 4)
                date
            }
        }
    }

    private var title: some View {
        Text(verbatim: release.title)
            .font(.caption)
            .lineLimit(1)
            .layoutPriority(1)
            .privacySensitive()
    }

    private var date: some View {
        Text(release.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var symbol: String {
        switch release.kind {
        case .movie: "film"
        case .episode: "tv"
        case .album: "music.note"
        }
    }
}
