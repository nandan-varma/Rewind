import SwiftUI

struct ContentView: View {
    @State private var engine = SearchEngine.shared
    @State private var capture = CaptureEngine.shared
    @State private var query = ""
    @State private var selectedApp: String? = nil
    @State private var selectedScreenshot: Screenshot? = nil
    @State private var showSettings = false
    @State private var viewMode: ViewMode = .grid
    @State private var availableApps: [(name: String, bundleID: String)] = []

    enum ViewMode { case grid, timeline }

    var body: some View {
        Group {
            if !capture.hasPermission {
                PermissionView(engine: capture)
            } else {
                mainView
            }
        }
        .task {
            await capture.checkPermission()
            if capture.hasPermission {
                capture.startCapture()
                engine.loadRecent()
                availableApps = await Database.shared.distinctApps()
            }
        }
        .sheet(item: $selectedScreenshot) { ss in
            ScreenshotDetailView(screenshot: ss)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onChange(of: capture.captureCount) {
            if query.isEmpty { engine.loadRecent() }
            Task { availableApps = await Database.shared.distinctApps() }
        }
    }

    // MARK: - Main Layout

    private var mainView: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            filterBar
            Divider()
            content
            Divider()
            statusBar
        }
        .frame(minWidth: 800, minHeight: 500)
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Search your screen history…", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .onSubmit { runSearch() }
                .onChange(of: query) { runSearch() }

            if !query.isEmpty {
                Button(action: { query = ""; engine.loadRecent() }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if engine.isSearching {
                ProgressView().scaleEffect(0.6)
            }

            Divider().frame(height: 20)

            Picker("", selection: $viewMode) {
                Image(systemName: "square.grid.2x2").tag(ViewMode.grid)
                Image(systemName: "rectangle.grid.1x2").tag(ViewMode.timeline)
            }
            .pickerStyle(.segmented)
            .frame(width: 70)

            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Filter Bar

    @ViewBuilder
    private var filterBar: some View {
        if !availableApps.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterChip("All Apps", isSelected: selectedApp == nil) {
                        selectedApp = nil
                        runSearch()
                    }
                    ForEach(availableApps, id: \.bundleID) { app in
                        filterChip(app.name, isSelected: selectedApp == app.name) {
                            selectedApp = app.name == selectedApp ? nil : app.name
                            runSearch()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    private func filterChip(_ label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.12))
                .foregroundStyle(isSelected ? .white : .primary)
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch viewMode {
        case .grid:
            SearchResultsView(screenshots: engine.results, selected: $selectedScreenshot)
        case .timeline:
            TimelineView(selected: $selectedScreenshot, screenshots: engine.results)
        }
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack {
            capturePill
            Spacer()
            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var capturePill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(capture.isCapturing ? Color.green : Color.red)
                .frame(width: 7, height: 7)
            Text(capture.isCapturing ? "Capturing" : "Paused")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let last = capture.lastCaptureTime {
                Text("· \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var statusText: String {
        let count = engine.results.count
        if query.isEmpty {
            return "\(count) recent screenshot\(count == 1 ? "" : "s")"
        } else {
            return "\(count) result\(count == 1 ? "" : "s")"
        }
    }

    // MARK: - Search

    private func runSearch() {
        let filter = SearchFilter(app: selectedApp)
        engine.search(query: query, filter: filter)
    }
}

// MARK: - Permission View

struct PermissionView: View {
    let engine: CaptureEngine

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "eye.circle")
                .font(.system(size: 64))
                .foregroundStyle(.tint)

            VStack(spacing: 8) {
                Text("Screen Recording Permission")
                    .font(.title2.weight(.semibold))
                Text("Rewind needs permission to capture your screen.\nAll processing happens entirely on your device.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button("Grant Permission") {
                Task { await engine.requestPermission() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button("Open System Settings") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
                )
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(60)
    }
}
