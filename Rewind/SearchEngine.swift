import Foundation
import Observation

@Observable
@MainActor
class SearchEngine {
    static let shared = SearchEngine()

    var results: [Screenshot] = []
    var isSearching = false
    var query = ""
    var filter = SearchFilter()

    private var searchTask: Task<Void, Never>?

    func search(query: String, filter: SearchFilter? = nil) {
        self.query = query
        self.filter = filter ?? SearchFilter()
        scheduleSearch()
    }

    func clearSearch() {
        searchTask?.cancel()
        query = ""
        filter = SearchFilter()
        results = []
    }

    func loadRecent(limit: Int = 100) {
        Task {
            isSearching = true
            let recent = await Database.shared.recent(limit: limit)
            results = recent
            isSearching = false
        }
    }

    func imageSearch(referenceID: UUID) async {
        guard let fpData = await Database.shared.featurePrint(for: referenceID) else { return }

        isSearching = true
        let all = await Database.shared.recent(limit: 1000)

        var scored: [(Screenshot, Float)] = []
        for ss in all {
            guard ss.id != referenceID,
                  let otherFP = await Database.shared.featurePrint(for: ss.id),
                  let dist = ImageEmbeddingEngine.distance(from: fpData, to: otherFP)
            else { continue }
            scored.append((ss, dist))
        }

        results = scored
            .sorted { $0.1 < $1.1 }
            .prefix(50)
            .map(\.0)
        isSearching = false
    }

    // MARK: - Private

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await performSearch()
        }
    }

    private func performSearch() async {
        isSearching = true
        let q = query
        let f = filter
        let found = await Database.shared.search(query: q, filter: f, limit: 80)
        guard !Task.isCancelled else { return }
        results = found
        isSearching = false
    }
}
