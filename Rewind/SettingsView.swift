import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    private let privacy = PrivacyManager.shared

    @State private var newURLPattern = ""
    @State private var newBundleID = ""
    @State private var showDeleteRangeSheet = false
    @State private var deleteStart = Calendar.current.startOfDay(for: .now)
    @State private var deleteEnd = Date.now

    var body: some View {
        NavigationStack {
            Form {
                captureSection
                excludedAppsSection
                excludedURLsSection
                storageSection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(width: 540, height: 560)
    }

    // MARK: - Sections

    private var captureSection: some View {
        Section("Capture") {
            Toggle("Pause capture", isOn: Binding(
                get: { privacy.isPaused },
                set: { privacy.isPaused = $0 }
            ))
            Toggle("Exclude private browsing windows", isOn: Binding(
                get: { privacy.excludePrivateBrowsing },
                set: { privacy.excludePrivateBrowsing = $0 }
            ))
        }
    }

    private var excludedAppsSection: some View {
        Section {
            ForEach(Array(privacy.excludedBundleIDs).sorted(), id: \.self) { bid in
                HStack {
                    appIconView(bundleID: bid)
                    Text(bid)
                        .font(.caption.monospaced())
                    Spacer()
                    Button(action: { privacy.removeExcludedApp(bundleID: bid) }) {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                TextField("Bundle ID (e.g. com.apple.Mail)", text: $newBundleID)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    let trimmed = newBundleID.trimmingCharacters(in: .whitespaces)
                    privacy.addExcludedApp(bundleID: trimmed)
                    newBundleID = ""
                }
                .disabled(newBundleID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Excluded Apps")
        } footer: {
            Text("Screenshots will never be taken when these apps are in focus.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var excludedURLsSection: some View {
        Section {
            ForEach(privacy.excludedURLPatterns, id: \.self) { pattern in
                HStack {
                    Text(pattern)
                    Spacer()
                    Button(action: {
                        privacy.excludedURLPatterns.removeAll { $0 == pattern }
                    }) {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                TextField("URL pattern (e.g. bank, login)", text: $newURLPattern)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    let trimmed = newURLPattern.trimmingCharacters(in: .whitespaces)
                    privacy.addExcludedURL(pattern: trimmed)
                    newURLPattern = ""
                }
                .disabled(newURLPattern.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Excluded URL Patterns")
        } footer: {
            Text("URLs containing any of these patterns won't be captured.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var storageSection: some View {
        Section("Storage") {
            HStack {
                Text("Delete history range")
                Spacer()
                Button("Select…") { showDeleteRangeSheet = true }
                    .buttonStyle(.link)
            }

            Button("Open Storage Folder") {
                Task {
                    let dir = await Database.shared.screenshotsDir()
                    NSWorkspace.shared.open(dir)
                }
            }
        }
        .sheet(isPresented: $showDeleteRangeSheet) {
            deleteRangeSheet
        }
    }

    private var deleteRangeSheet: some View {
        VStack(spacing: 20) {
            Text("Delete History Range")
                .font(.headline)
            Form {
                DatePicker("From", selection: $deleteStart)
                DatePicker("To", selection: $deleteEnd)
            }
            HStack {
                Button("Cancel") { showDeleteRangeSheet = false }
                Spacer()
                Button("Delete", role: .destructive) {
                    Task {
                        await Database.shared.deleteRange(start: deleteStart, end: deleteEnd)
                    }
                    showDeleteRangeSheet = false
                }
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private func appIconView(bundleID: String) -> some View {
        Group {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: 20, height: 20)
    }
}
