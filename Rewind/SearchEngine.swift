import Foundation
import Observation

enum DateRangeFilter: String, CaseIterable, Sendable {
    case all = "All Time"
    case today = "Today"
    case yesterday = "Yesterday"
    case week = "This Week"
    case month = "This Month"

    var dateRange: (start: Date, end: Date)? {
        let cal = Calendar.current
        let now = Date()
        switch self {
        case .all: return nil
        case .today:
            return (cal.startOfDay(for: now), now)
        case .yesterday:
            let start = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
            let end = cal.startOfDay(for: now)
            return (start, end)
        case .week:
            return (cal.date(byAdding: .day, value: -7, to: now)!, now)
        case .month:
            return (cal.date(byAdding: .month, value: -1, to: now)!, now)
        }
    }
}

@Observable
@MainActor
class SearchEngine {
    static let shared = SearchEngine()

    var results: [Screenshot] = []
    var isSearching = false
    var isImageSearchMode = false
    var query = ""
    var appFilter: String? = nil
    var dateFilter: DateRangeFilter = .all

    private var searchTask: Task<Void, Never>?

    // MARK: - Public API

    func search(query: String, appFilter: String? = nil, dateFilter: DateRangeFilter = .all) {
        isImageSearchMode = false
        self.query = query
        self.appFilter = appFilter
        self.dateFilter = dateFilter
        scheduleSearch()
    }

    func refresh() {
        scheduleSearch(debounce: false)
    }

    func clearSearch() {
        searchTask?.cancel()
        isImageSearchMode = false
        query = ""
        appFilter = nil
        dateFilter = .all
        results = []
    }

    func imageSearch(referenceID: UUID) {
        Task {
            guard let fpData = await Database.shared.featurePrint(for: referenceID) else { return }
            isSearching = true
            isImageSearchMode = true
            let all = await Database.shared.recent(limit: 1000)

            var scored: [(Screenshot, Float)] = []
            for ss in all {
                guard ss.id != referenceID,
                      let otherFP = await Database.shared.featurePrint(for: ss.id),
                      let dist = ImageEmbeddingEngine.distance(from: fpData, to: otherFP)
                else { continue }
                scored.append((ss, dist))
            }

            results = scored.sorted { $0.1 < $1.1 }.prefix(50).map(\.0)
            isSearching = false
        }
    }

    // MARK: - Private

    private func scheduleSearch(debounce: Bool = true) {
        searchTask?.cancel()
        searchTask = Task {
            if debounce {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else { return }
            await performSearch()
        }
    }

    private func performSearch() async {
        isSearching = true
        let q = query
        let range = dateFilter.dateRange
        let filter = SearchFilter(
            app: appFilter,
            startDate: range?.start,
            endDate: range?.end
        )
        let found = await Database.shared.search(query: q, filter: filter, limit: 120)
        guard !Task.isCancelled else { return }
        results = found
        isSearching = false
    }
}
