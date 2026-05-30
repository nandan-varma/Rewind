import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    private let privacy = PrivacyManager.shared

    @State private var newURLPattern = ""
    @State private var newBundleID = ""
    @State private var showDeleteRangeSheet = false
    @State private var showDeleteAllConfirm = false
    @State private var deleteStart = Calendar.current.startOfDay(for: .now)
    @State private var deleteEnd = Date.now
    @State private var stats: StorageStats? = nil

    // Local copies for live editing of numeric settings
    @State private var captureInterval: Double = PrivacyManager.shared.captureInterval
    @State private var jpegQuality: Double = PrivacyManager.shared.jpegQuality
    @State private var retentionDays: Int = PrivacyManager.shared.retentionDays

    var body: some View {
        NavigationStack {
            Form {
                generalSection
                captureSection
                privacySection
                excludedAppsSection
                excludedURLsSection
                storageSection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        privacy.captureInterval = captureInterval
                        privacy.jpegQuality = jpegQuality
                        privacy.retentionDays = retentionDays
                        privacy.saveAll()
                        dismiss()
                    }
                }
            }
        }
        .frame(width: 580, height: 680)
        .task { stats = await Database.shared.storageStats() }
        .alert("Delete All History", isPresented: $showDeleteAllConfirm) {
            Button("Delete Everything", role: .destructive) {
                Task {
                    await Database.shared.deleteAll()
                    stats = await Database.shared.storageStats()
                    SearchEngine.shared.clearSearch()
                    SearchEngine.shared.refresh()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All \(stats?.screenshotCount ?? 0) screenshots and their extracted text will be permanently deleted. This cannot be undone.")
        }
    }

    // MARK: - General Section

    private var generalSection: some View {
        Section("General") {
            Toggle("Launch at login", isOn: launchAtLoginBinding)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { enable in
                do {
                    if enable { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                } catch {}
            }
        )
    }

    // MARK: - Capture Section

    private var captureSection: some View {
        Section {
            HStack {
                Text("Capture interval")
                Spacer()
                Picker("", selection: $captureInterval) {
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                }
                .labelsHidden()
                .frame(width: 130)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Image quality")
                    Text(qualityLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Slider(value: $jpegQuality, in: 0.5...1.0, step: 0.05)
                    .frame(width: 160)
            }
        } header: {
            Text("Capture")
        } footer: {
            Text("Lower image quality reduces storage usage. Changes take effect on the next capture.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var qualityLabel: String {
        switch jpegQuality {
        case 0.5..<0.7: return "Low (\(Int(jpegQuality * 100))%)"
        case 0.7..<0.9: return "Medium (\(Int(jpegQuality * 100))%)"
        default: return "High (\(Int(jpegQuality * 100))%)"
        }
    }

    // MARK: - Privacy Section

    private var privacySection: some View {
        Section("Privacy") {
            Toggle("Exclude private browsing windows", isOn: Binding(
                get: { privacy.excludePrivateBrowsing },
                set: { privacy.excludePrivateBrowsing = $0; privacy.saveAll() }
            ))
        }
    }

    // MARK: - Excluded Apps

    private var excludedAppsSection: some View {
        Section {
            ForEach(Array(privacy.excludedBundleIDs).sorted(), id: \.self) { bid in
                HStack(spacing: 10) {
                    appIconView(bundleID: bid).frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(appName(for: bid))
                            .font(.body)
                        Text(bid)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(action: { privacy.removeExcludedApp(bundleID: bid) }) {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }

            HStack {
                TextField("Add bundle ID (e.g. com.apple.Mail)", text: $newBundleID)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addApp() }
                Button("Add", action: addApp)
                    .disabled(newBundleID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Excluded Apps")
        } footer: {
            Text("Rewind will never capture your screen when any of these apps are in focus.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Excluded URLs

    private var excludedURLsSection: some View {
        Section {
            ForEach(privacy.excludedURLPatterns, id: \.self) { pattern in
                HStack {
                    Image(systemName: "link.badge.plus").foregroundStyle(.secondary)
                        .frame(width: 18)
                    Text(pattern)
                    Spacer()
                    Button(action: { privacy.excludedURLPatterns.removeAll { $0 == pattern }; privacy.saveAll() }) {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                TextField("Add URL pattern (e.g. bank.com, /login)", text: $newURLPattern)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addURL() }
                Button("Add", action: addURL)
                    .disabled(newURLPattern.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Excluded URL Patterns")
        } footer: {
            Text("Browser captures are skipped when the URL contains any of these patterns. Partial matches work (e.g. \"login\" blocks any URL with \"login\").")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section("Storage") {
            if let s = stats {
                LabeledContent("Screenshots captured") {
                    Text("\(s.screenshotCount)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                LabeledContent("Disk usage") {
                    Text(s.formattedSize)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }
            }

            HStack {
                Text("Keep history for")
                Spacer()
                Picker("", selection: $retentionDays) {
                    Text("Forever").tag(0)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("6 months").tag(180)
                    Text("1 year").tag(365)
                }
                .labelsHidden()
                .frame(width: 130)
            }

            Button("Open Storage Folder") {
                Task {
                    let dir = await Database.shared.screenshotsDir()
                    NSWorkspace.shared.open(dir)
                }
            }

            HStack {
                Text("Delete a date range")
                Spacer()
                Button("Choose Range…") { showDeleteRangeSheet = true }
                    .buttonStyle(.link)
            }

            Button("Delete All History…", role: .destructive) {
                showDeleteAllConfirm = true
            }
            .foregroundStyle(.red)
        }
        .sheet(isPresented: $showDeleteRangeSheet) {
            DeleteRangeSheet(onDelete: {
                Task { stats = await Database.shared.storageStats() }
            })
        }
    }

    // MARK: - Helpers

    private func addApp() {
        let trimmed = newBundleID.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        privacy.addExcludedApp(bundleID: trimmed)
        newBundleID = ""
    }

    private func addURL() {
        let trimmed = newURLPattern.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        privacy.addExcludedURL(pattern: trimmed)
        newURLPattern = ""
    }

    private func appName(for bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?
            .deletingPathExtension()
            .lastPathComponent ?? bundleID
    }

    private func appIconView(bundleID: String) -> some View {
        Group {
            if let icon = AppIconCache.shared.icon(for: bundleID) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
    }
}

// MARK: - Delete Range Sheet

struct DeleteRangeSheet: View {
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start = Calendar.current.date(byAdding: .day, value: -7, to: .now)!
    @State private var end = Date.now
    @State private var isDeleting = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Delete History Range")
                .font(.headline)

            Form {
                DatePicker("From", selection: $start, displayedComponents: [.date, .hourAndMinute])
                DatePicker("To", selection: $end, displayedComponents: [.date, .hourAndMinute])
            }
            .frame(height: 90)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.escape)
                Spacer()
                Button("Delete", role: .destructive) {
                    isDeleting = true
                    Task {
                        await Database.shared.deleteRange(start: start, end: end)
                        SearchEngine.shared.refresh()
                        onDelete()
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(isDeleting)
            }
        }
        .padding(24)
        .frame(width: 380)
    }
}
