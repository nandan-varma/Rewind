import SwiftUI

struct ContentView: View {
    @State private var engine = SearchEngine.shared
    @State private var capture = CaptureEngine.shared
    @State private var query = ""
    @State private var selectedApp: String? = nil
    @State private var dateFilter: DateRangeFilter = .all
    @State private var selectedScreenshot: Screenshot? = nil
    @State private var showSettings = false
    @State private var viewMode: ViewMode = .timeline
    @State private var availableApps: [(name: String, bundleID: String)] = []
    @State private var hasHistory: Bool? = nil
    @FocusState private var searchFocused: Bool

    enum ViewMode { case grid, timeline }

    var body: some View {
        Group {
            if !capture.hasPermission {
                PermissionView(engine: capture)
                    .frame(minWidth: 500, minHeight: 400)
            } else {
                mainView
            }
        }
        .task {
            await capture.checkPermission()
            if capture.hasPermission {
                capture.startCapture()
                engine.refresh()
                availableApps = await Database.shared.distinctApps()
            }
            let count = await Database.shared.totalCount()
            hasHistory = count > 0
        }
        .sheet(item: $selectedScreenshot) { ss in
            ScreenshotDetailView(
                screenshot: ss,
                allScreenshots: engine.results,
                onSelect: { selectedScreenshot = $0 }
            )
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .onDisappear { engine.refresh() }
        }
        .onChange(of: capture.captureCount) {
            engine.refresh()
            hasHistory = true
            Task { availableApps = await Database.shared.distinctApps() }
        }
        .onKeyPress(.escape) {
            if selectedScreenshot != nil { selectedScreenshot = nil; return .handled }
            if !query.isEmpty { clearSearch(); return .handled }
            return .ignored
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettings)) { _ in
            showSettings = true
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
        .frame(minWidth: 860, minHeight: 520)
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(searchFocused ? .primary : .tertiary)
                .animation(.easeInOut(duration: 0.15), value: searchFocused)

            TextField("Search your screen history…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onSubmit { runSearch() }
                .onChange(of: query) { runSearch() }

            if engine.isSearching {
                ProgressView().scaleEffect(0.55).frame(width: 16)
            } else if !query.isEmpty {
                Button(action: clearSearch) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
            }

            Divider().frame(height: 18)

            Picker("", selection: $viewMode) {
                Image(systemName: "square.grid.2x2").tag(ViewMode.grid)
                Image(systemName: "list.bullet.rectangle").tag(ViewMode.timeline)
            }
            .pickerStyle(.segmented)
            .frame(width: 72)

            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape")
                    .symbolVariant(showSettings ? .fill : .none)
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        HStack(spacing: 0) {
            // App filters
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    appChip("All", id: nil)
                    ForEach(availableApps, id: \.bundleID) { app in
                        appChip(app.name, id: app.name)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }

            Divider().frame(height: 24)

            // Date filters
            HStack(spacing: 4) {
                ForEach(DateRangeFilter.allCases, id: \.self) { df in
                    dateChip(df)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    private func appChip(_ label: String, id: String?) -> some View {
        let selected = selectedApp == id
        return Button(action: {
            selectedApp = selected ? nil : id
            runSearch()
        }) {
            Text(label)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14))
                .foregroundStyle(selected ? .white : .primary)
                .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func dateChip(_ filter: DateRangeFilter) -> some View {
        let selected = dateFilter == filter
        return Button(action: {
            dateFilter = filter
            runSearch()
        }) {
            Text(filter.rawValue)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14))
                .foregroundStyle(selected ? .white : .primary)
                .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if engine.isImageSearchMode {
                imageSimilarityBanner
                Divider()
            }
            switch viewMode {
            case .grid:
                SearchResultsView(
                    screenshots: engine.results,
                    selected: $selectedScreenshot,
                    isFirstLaunch: hasHistory == false
                )
            case .timeline:
                TimelineView(selected: $selectedScreenshot, screenshots: engine.results)
            }
        }
    }

    private var imageSimilarityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle.magnifyingglass")
                .foregroundStyle(.tint)
                .font(.caption)
            Text("Showing visually similar screenshots")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clear") {
                engine.clearSearch()
                engine.refresh()
            }
            .font(.caption)
            .buttonStyle(.link)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.07))
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack(spacing: 10) {
            CapturePill(capture: capture)
            Spacer()
            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var statusText: String {
        let count = engine.results.count
        if engine.isImageSearchMode {
            return "\(count) similar capture\(count == 1 ? "" : "s")"
        }
        if query.isEmpty && dateFilter == .all && selectedApp == nil {
            return count == 0 ? "No captures yet" : "\(count) capture\(count == 1 ? "" : "s")"
        }
        return count == 0 ? "Nothing found" : "\(count) match\(count == 1 ? "" : "es")"
    }

    // MARK: - Actions

    private func runSearch() {
        engine.search(query: query, appFilter: selectedApp, dateFilter: dateFilter)
    }

    private func clearSearch() {
        query = ""
        selectedApp = nil
        dateFilter = .all
        engine.clearSearch()
        engine.refresh()
    }
}

// MARK: - Capture Status Pill

struct CapturePill: View {
    let capture: CaptureEngine
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                if capture.isCapturing {
                    Circle()
                        .stroke(dotColor.opacity(0.45), lineWidth: 6)
                        .frame(width: 7, height: 7)
                        .scaleEffect(pulse ? 2.4 : 1.0)
                        .opacity(pulse ? 0 : 1)
                        .animation(
                            .easeOut(duration: 1.6).repeatForever(autoreverses: false),
                            value: pulse
                        )
                }
            }
            .onAppear { pulse = capture.isCapturing }
            .onChange(of: capture.isCapturing) { pulse = capture.isCapturing }

            Text(statusLabel)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let last = capture.lastCaptureTime {
                Text("·")
                    .foregroundStyle(.tertiary)
                    .font(.caption)
                Text(last.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private var dotColor: Color {
        if PrivacyManager.shared.isPaused { return .orange }
        return capture.isCapturing ? .green : .red
    }

    private var statusLabel: String {
        if PrivacyManager.shared.isPaused { return "Paused" }
        return capture.isCapturing ? "Capturing" : "Stopped"
    }
}

// MARK: - Permission View

struct PermissionView: View {
    let engine: CaptureEngine
    @State private var isRequesting = false

    var body: some View {
        VStack(spacing: 28) {
            Image(systemName: "eye.circle")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 10) {
                Text("Screen Recording Permission")
                    .font(.title2.weight(.semibold))
                Text("Rewind needs permission to record your screen.\nAll capture, OCR, and search happens entirely on your device —\nnothing is ever sent to a server.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button(action: {
                    isRequesting = true
                    Task {
                        await engine.requestPermission()
                        isRequesting = false
                    }
                }) {
                    HStack {
                        if isRequesting { ProgressView().scaleEffect(0.7) }
                        Text(isRequesting ? "Requesting…" : "Grant Permission")
                    }
                    .frame(minWidth: 180)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isRequesting)

                Button("Open System Settings") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
                    )
                }
                .buttonStyle(.link)
                .font(.callout)
            }

            VStack(alignment: .leading, spacing: 8) {
                privacyBullet(icon: "lock.shield", text: "All data stays on your Mac")
                privacyBullet(icon: "eye.slash", text: "Excluded apps and private windows are never captured")
                privacyBullet(icon: "trash", text: "Delete any screenshot or time range instantly")
            }
            .padding(.top, 4)
        }
        .padding(56)
    }

    private func privacyBullet(icon: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.tint)
                .frame(width: 18)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
