import SwiftUI
import PatchNodeCore
import MediaKit

/// Screens opened from the Media screen.
enum MediaRoute: Hashable {
    case search
    case calendar
    case download(MediaDownload)
}

/// Films, series and music: what is stuck, the downloads, and the way to the
/// search and the calendar.
struct MediaView: View {
    @Environment(MediaStore.self) private var store
    @AppStorage(RefreshSettings.key) private var refreshInterval = RefreshSettings.defaultInterval

    var body: some View {
        let inventory = store.inventory
        List {
            ServiceErrorsSection(services: store.services, states: store.states, pauses: store.pauses)
            shortcuts
            if store.hasLoadedOnce {
                MediaProblemsSection(inventory: inventory)
                downloads(inventory)
                music(inventory)
            }
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle("Media")
        .navigationDestination(for: MediaRoute.self) { route in
            switch route {
            case .search: MediaSearchView()
            case .calendar: MediaCalendarView()
            case .download(let download): MediaDownloadView(initial: download)
            }
        }
        .tabBarClearance()
        .overlay {
            if !store.hasLoadedOnce && store.isRefreshing {
                ProgressView("Loading…")
            }
        }
        .refreshable { await store.refresh(force: true) }
        .polling(every: refreshInterval) { await store.refresh(ifOlderThan: max(refreshInterval - 5, 5)) }
    }

    @ViewBuilder
    private var shortcuts: some View {
        if store.canSearch || store.hasCalendar {
            Section {
                if store.canSearch {
                    NavigationLink(value: MediaRoute.search) {
                        Label("Search and request", systemImage: "magnifyingglass")
                    }
                }
                if store.hasCalendar {
                    NavigationLink(value: MediaRoute.calendar) {
                        Label("Upcoming releases", systemImage: "calendar")
                    }
                }
            } footer: {
                if store.inventory.pendingRequests > 0 {
                    Text("\(store.inventory.pendingRequests) requests waiting for approval in Seerr")
                }
            }
        }
    }

    @ViewBuilder
    private func downloads(_ inventory: MediaInventory) -> some View {
        Section {
            if inventory.downloads.isEmpty {
                Text("No download in progress.")
                    .foregroundStyle(.secondary)
            }
            ForEach(inventory.downloads) { download in
                NavigationLink(value: MediaRoute.download(download)) {
                    MediaDownloadRow(download: download)
                }
            }
        } header: {
            HStack {
                Text("Downloads")
                Spacer()
                if inventory.downloadSpeed > 0 {
                    Text(verbatim: Format.rate(inventory.downloadSpeed)).monospacedDigit()
                }
            }
        } footer: {
            if inventory.unlistedDownloads > 0 {
                Text("\(inventory.unlistedDownloads) more in the queue")
            }
        }
    }

    @ViewBuilder
    private func music(_ inventory: MediaInventory) -> some View {
        if !inventory.music.isEmpty {
            Section {
                ForEach(inventory.music) { group in
                    LabeledContent {
                        Text("\(group.remaining) tracks left").monospacedDigit()
                    } label: {
                        Text(verbatim: group.title)
                        if let subtitle = group.subtitle {
                            Text(verbatim: subtitle)
                        }
                    }
                }
            } header: {
                Text("Music being looked for")
            } footer: {
                if inventory.isMusicPaused {
                    Text("Aurral's downloads are paused.")
                } else if inventory.musicTotal > inventory.music.count {
                    Text("\(inventory.musicTotal - inventory.music.count) more in Aurral")
                }
            }
        }
    }
}

/// « Ça bloque »: everything that keeps films, series or music from arriving.
struct MediaProblemsSection: View {
    let inventory: MediaInventory

    var body: some View {
        Section("What's stuck") {
            if inventory.problems.isEmpty {
                Label("Nothing is stuck.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            ForEach(inventory.problems) { problem in
                if let download = problem.download(in: inventory) {
                    NavigationLink(value: MediaRoute.download(download)) { row(problem) }
                } else {
                    row(problem)
                }
            }
        }
    }

    private func row(_ problem: MediaProblem) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: problem.title).font(.headline)
                Text(verbatim: problem.explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(verbatim: problem.serviceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: problem.systemImage)
                .foregroundStyle(problem.level == .critical ? Color.red : Color.orange)
        }
    }
}

struct MediaDownloadRow: View {
    let download: MediaDownload

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: download.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if let detail = download.detail {
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if let progress = download.progress {
                ProgressView(value: progress)
                    .tint(download.state.color)
            }
            HStack(spacing: 6) {
                Image(systemName: download.state.systemImage)
                    .foregroundStyle(download.state.color)
                    .accessibilityHidden(true)
                Text(verbatim: status)
                Spacer(minLength: 8)
                Text(verbatim: download.serviceName).lineLimit(1)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Downloading · 42% · 6 MB/s · 12m".
    private var status: String {
        var parts = [download.state.title]
        if let progress = download.progress { parts.append(Format.percent(progress)) }
        if download.state == .downloading {
            if let speed = download.speed, speed > 0 { parts.append(Format.rate(speed)) }
            if let seconds = download.secondsLeft { parts.append(Format.duration(TimeInterval(seconds))) }
        }
        return parts.joined(separator: " · ")
    }
}

/// One download: its state, why it is stuck, and what can be done.
struct MediaDownloadView: View {
    /// As it was when opened: still shown once it left the list.
    let initial: MediaDownload
    @Environment(MediaStore.self) private var store
    @AppStorage(RefreshSettings.key) private var refreshInterval = RefreshSettings.defaultInterval

    private var current: MediaDownload? {
        store.inventory.downloads.first { $0.id == initial.id }
    }

    var body: some View {
        let download = current ?? initial
        List {
            Section {
                MediaDownloadRow(download: download)
                if current == nil {
                    Label("No longer in the list: finished or removed.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Size", value: download.size.map { Format.bytes($0) } ?? "–")
                if download.itemCount > 1 {
                    LabeledContent("Items in this download", value: String(download.itemCount))
                }
            }
            if !download.messages.isEmpty {
                Section("Reported by \(download.serviceName)") {
                    ForEach(download.messages, id: \.self) { Text(verbatim: $0) }
                }
            }
            ActionsSection(
                options: current == nil ? [] : options(download),
                targetKey: "media|\(download.id)",
                targetDescription: "“\([download.title, download.detail].compactMap { $0 }.joined(separator: " · "))”",
                serviceName: download.serviceName
            ) { option in
                guard let action = MediaDownloadAction(rawValue: option.id) else {
                    return .failed(String(localized: "This target can't be acted on."))
                }
                return await store.perform(action, on: download)
            }
            if download.torrent == nil && current != nil {
                Section {
                    Text("Pause and resume need qBittorrent, added as a service, and a torrent it knows.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle(Text(verbatim: download.title))
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .refreshable { await store.refresh(force: true) }
        .polling(every: refreshInterval) { await store.refresh(ifOlderThan: max(refreshInterval - 5, 5)) }
    }

    private func options(_ download: MediaDownload) -> [ActionOption] {
        var options: [ActionOption] = []
        if download.canPause {
            options.append(ActionOption(id: MediaDownloadAction.pause.rawValue, title: String(localized: "Pause"), systemImage: "pause.fill", isForced: false, serviceName: download.torrent?.serviceName))
        }
        if download.canResume {
            options.append(ActionOption(id: MediaDownloadAction.resume.rawValue, title: String(localized: "Resume"), systemImage: "play.fill", isForced: false, serviceName: download.torrent?.serviceName))
        }
        if download.queueEntry != nil {
            options.append(ActionOption(
                id: MediaDownloadAction.blocklist.rawValue, title: String(localized: "Look for another release"),
                systemImage: "arrow.triangle.2.circlepath", isForced: true,
                warning: download.itemCount > 1
                    ? String(localized: "This release is removed with its files, for its \(download.itemCount) items, and never taken again; another one is searched if the service is set up to.")
                    : String(localized: "This release is removed with its files and never taken again; another one is searched if the service is set up to.")
            ))
        } else if download.torrent != nil {
            options.append(ActionOption(
                id: MediaDownloadAction.removeOnly.rawValue, title: String(localized: "Remove, keep the files"), systemImage: "minus.circle", isForced: false
            ))
        }
        if download.queueEntry != nil || download.torrent != nil {
            options.append(ActionOption(
                id: MediaDownloadAction.delete.rawValue, title: String(localized: "Delete"), systemImage: "trash", isForced: true,
                warning: download.itemCount > 1
                    ? String(localized: "The download and its files are deleted, for its \(download.itemCount) items.")
                    : String(localized: "The download and its files are deleted.")
            ))
        }
        return options
    }
}

struct MediaCard: View {
    let store: MediaStore

    var body: some View {
        let inventory = store.inventory
        DashboardCardShell(
            title: Text("Media"),
            systemImage: "play.rectangle.on.rectangle",
            level: store.level,
            hasLoadedOnce: store.hasLoadedOnce,
            failures: store.failures(),
            lastUpdated: store.lastUpdated
        ) {
            if inventory.downloadSpeed > 0 {
                Text("\(inventory.downloads.count) downloads · \(Format.rate(inventory.downloadSpeed))")
                    .monospacedDigit()
            } else {
                Text("\(inventory.downloads.count) downloads")
            }
            ForEach(inventory.problems.prefix(3)) { problem in
                Label {
                    Text(verbatim: problem.title).lineLimit(1)
                } icon: {
                    Image(systemName: problem.systemImage)
                }
                .foregroundStyle(problem.level == .critical ? Color.red : Color.orange)
            }
            if let next = inventory.releases.first(where: { !$0.isDownloaded }) {
                Label {
                    Text(verbatim: "\(next.title) · \(next.date.formatted(.dateTime.weekday().day().month()))").lineLimit(1)
                } icon: {
                    Image(systemName: "calendar")
                }
            }
        }
    }
}
