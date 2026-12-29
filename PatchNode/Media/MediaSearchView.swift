import SwiftUI
import PatchNodeCore
import MediaKit

/// One search for everything: films and series through Seerr, music through
/// Aurral. A result opens its page, where it can be requested.
struct MediaSearchView: View {
    /// A result and the service to request it from.
    struct Found: Hashable, Identifiable {
        let serviceID: UUID
        let serviceName: String
        let result: MediaSearchResult
        var id: String { "\(serviceID.uuidString)|\(result.id)" }
    }

    private struct Failure: Identifiable {
        let id: UUID
        let text: String
    }

    private enum Phase {
        case idle, searching, done
    }

    @Environment(MediaStore.self) private var store
    @State private var text = ""
    @State private var phase = Phase.idle
    @State private var found: [Found] = []
    @State private var failures: [Failure] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var isPresented = true

    var body: some View {
        List {
            ForEach(failures) { failure in
                Label(failure.text, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            ForEach(MediaSearchResult.Kind.allCases, id: \.self) { kind in
                let items = found.filter { $0.result.kind == kind }
                if !items.isEmpty {
                    Section(kind.sectionTitle) {
                        ForEach(items) { item in
                            NavigationLink(value: item) { MediaResultRow(result: item.result) }
                        }
                    }
                }
            }
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle("Search and request")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Found.self) { MediaRequestView(found: $0) }
        .searchable(text: $text, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Film, series, artist or album"))
        .onSubmit(of: .search) { search() }
        .onChange(of: text) { _, new in
            if new.isEmpty { reset() }
        }
        .tabBarClearance()
        .overlay {
            switch phase {
            case .searching where found.isEmpty:
                ProgressView("Searching…")
            case .done where found.isEmpty && failures.isEmpty:
                ContentUnavailableView.search(text: text)
            case .idle:
                ContentUnavailableView {
                    Label("One search for everything", systemImage: "magnifyingglass")
                } description: {
                    Text(verbatim: scopeText)
                }
            default:
                EmptyView()
            }
        }
        .onDisappear {
            // Opening a result keeps the list; an unfinished search stops with
            // what it already found.
            guard phase == .searching else { return }
            searchTask?.cancel()
            searchTask = nil
            phase = found.isEmpty && failures.isEmpty ? .idle : .done
        }
    }

    /// What this search covers, and what is missing for the rest.
    private var scopeText: String {
        let hasSeerr = !store.services(of: .seerr).isEmpty
        let hasAurral = !store.services(of: .aurral).isEmpty
        return switch (hasSeerr, hasAurral) {
        case (true, true): String(localized: "Films and series with Seerr, music with Aurral.")
        case (true, false): String(localized: "Films and series with Seerr. Add Aurral in Settings to search music too.")
        default: String(localized: "Music with Aurral. Add Seerr in Settings to search films and series too.")
        }
    }

    private func reset() {
        searchTask?.cancel()
        searchTask = nil
        found = []
        failures = []
        phase = .idle
    }

    private func search() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        reset()
        phase = .searching
        let services = store.services(of: .seerr) + store.services(of: .aurral)
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        searchTask = Task {
            // Each service shows its results as soon as they arrive.
            await withTaskGroup(of: Void.self) { group in
                for service in services {
                    group.addTask { await ask(service, query: query, language: language) }
                }
            }
            if !Task.isCancelled { phase = .done }
        }
    }

    private func ask(_ target: ServiceDescriptor, query: String, language: String) async {
        guard let (service, credential) = await store.credentials(for: target.id) else {
            guard !Task.isCancelled else { return }
            failures.append(Failure(id: target.id, text: "\(target.name): \(String(localized: "The service is unavailable or paused; nothing was sent."))"))
            return
        }
        let http = store.httpClient(for: service, maxAttempts: 1)
        do {
            let results = try await service.kind == .seerr
                ? SeerrClient(baseURL: service.url, apiKey: credential, httpClient: http).search(query, language: language)
                : AurralClient(baseURL: service.url, apiKey: credential, httpClient: http).search(query)
            guard !Task.isCancelled else { return }
            found += results.map { Found(serviceID: service.id, serviceName: service.name, result: $0) }.uniqued(by: \.id)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            let state = ServiceLoadState(error: error)
            store.reportRejectedToken(for: service.id, state: state)
            failures.append(Failure(id: service.id, text: "\(service.name): \(state.message ?? "")"))
        }
    }
}

private struct MediaResultRow: View {
    let result: MediaSearchResult

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: result.title).font(.headline)
                HStack(spacing: 6) {
                    if let year = result.year { Text(verbatim: String(year)) }
                    if let subtitle = result.subtitle { Text(verbatim: subtitle).lineLimit(1) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if let availability = result.availability.title {
                    Text(verbatim: availability)
                        .font(.caption.bold())
                        .foregroundStyle(result.availability.color)
                }
            }
        } icon: {
            Image(systemName: result.kind.systemImage)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One search result, to be requested after a confirmation.
struct MediaRequestView: View {
    let found: MediaSearchView.Found
    @Environment(MediaStore.self) private var store
    @State private var isRequested = false

    var body: some View {
        let result = found.result
        List {
            Section {
                MediaResultRow(result: result)
                if let overview = result.overview {
                    Text(verbatim: overview)
                }
            }
            if result.canRequest {
                ActionsSection(
                    options: isRequested ? [] : [ActionOption(id: "request", title: requestTitle, systemImage: "plus.circle.fill", isForced: false)],
                    targetKey: "media-request|\(found.id)",
                    targetDescription: "“\([result.title, result.subtitle].compactMap { $0 }.joined(separator: " · "))”",
                    serviceName: found.serviceName
                ) { _ in
                    guard let request = result.request else {
                        return .failed(String(localized: "This target can't be acted on."))
                    }
                    let outcome = await store.request(request, from: found.serviceID)
                    if case .succeeded = outcome { isRequested = true }
                    return outcome
                }
            } else if result.request == nil {
                Section {
                    Text("This service gives too little information to request it.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .readableWidth(ReadableWidth.data)
        .navigationTitle(Text(verbatim: result.title))
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
    }

    private var requestTitle: String {
        switch found.result.kind {
        case .series: String(localized: "Request every season")
        case .movie, .album, .track: String(localized: "Request")
        }
    }
}
