import SwiftUI

struct ScreenshotDetailView: View {
    let screenshot: Screenshot
    let allScreenshots: [Screenshot]
    let onSelect: (Screenshot?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false
    @State private var showSimilar = false

    private var currentIndex: Int? {
        allScreenshots.firstIndex(where: { $0.id == screenshot.id })
    }

    private var previousScreenshot: Screenshot? {
        guard let idx = currentIndex, idx + 1 < allScreenshots.count else { return nil }
        return allScreenshots[idx + 1]
    }

    private var nextScreenshot: Screenshot? {
        guard let idx = currentIndex, idx > 0 else { return nil }
        return allScreenshots[idx - 1]
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    imageView
                    metadataCard
                    if !screenshot.ocrText.isEmpty {
                        ocrCard
                    }
                }
                .padding(20)
            }
        }
        .frame(minWidth: 760, idealWidth: 900, minHeight: 540)
        .alert("Delete Screenshot", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                let goTo = previousScreenshot ?? nextScreenshot
                Task {
                    await Database.shared.delete(id: screenshot.id)
                    SearchEngine.shared.refresh()
                }
                onSelect(goTo)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This screenshot will be permanently removed from your history.")
        }
        .onKeyPress(.leftArrow) {
            if let prev = previousScreenshot { onSelect(prev); return .handled }
            return .ignored
        }
        .onKeyPress(.rightArrow) {
            if let next = nextScreenshot { onSelect(next); return .handled }
            return .ignored
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            // Navigation
            HStack(spacing: 2) {
                navButton(systemImage: "chevron.left", action: { onSelect(previousScreenshot) })
                    .disabled(previousScreenshot == nil)
                navButton(systemImage: "chevron.right", action: { onSelect(nextScreenshot) })
                    .disabled(nextScreenshot == nil)
            }

            Divider().frame(height: 18)

            // Timestamp
            Text(screenshot.timestamp.formatted(date: .abbreviated, time: .standard))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Spacer()

            // Actions
            Button(action: copyImage) {
                Label("Copy Image", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.plain)
            .help("Copy image to clipboard (⌘C)")
            .keyboardShortcut("c", modifiers: .command)

            Button(action: revealInFinder) {
                Label("Reveal", systemImage: "folder")
            }
            .buttonStyle(.plain)
            .help("Reveal in Finder")

            Button(action: {
                SearchEngine.shared.imageSearch(referenceID: screenshot.id)
                dismiss()
            }) {
                Label("Find Similar", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help("Find visually similar screenshots")

            Divider().frame(height: 18)

            Button(action: { showDeleteConfirm = true }) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Delete this screenshot")

            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close (Escape)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func navButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 26, height: 22)
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Image

    private var imageView: some View {
        AsyncImage(url: URL(fileURLWithPath: screenshot.imagePath)) { phase in
            switch phase {
            case .success(let img):
                img.resizable()
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
            case .failure:
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.1))
                    .frame(height: 320)
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "photo.slash").foregroundStyle(.secondary)
                            Text("Image unavailable").font(.caption).foregroundStyle(.secondary)
                        }
                    )
            default:
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
                    .frame(height: 320)
                    .overlay(ProgressView())
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Metadata

    private var metadataCard: some View {
        GroupBox {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                metaRow("App", value: screenshot.activeApp.isEmpty ? "—" : screenshot.activeApp)
                if !screenshot.windowTitle.isEmpty {
                    metaRow("Window", value: screenshot.windowTitle)
                }
                if let tab = screenshot.tabName, !tab.isEmpty {
                    metaRow("Tab", value: tab)
                }
                if let url = screenshot.browserURL, !url.isEmpty {
                    metaRow("URL", value: url)
                }
                metaRow("Captured", value: screenshot.timestamp.formatted(
                    date: .complete, time: .standard
                ))
                metaRow("Display", value: "Display \(screenshot.displayNumber + 1)")
            }
        } label: {
            Label("Details", systemImage: "info.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func metaRow(_ label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - OCR Text

    private var ocrCard: some View {
        GroupBox {
            ScrollView {
                Text(screenshot.ocrText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }
            .frame(maxHeight: 220)
        } label: {
            HStack {
                Label("Extracted Text", systemImage: "text.viewfinder")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(screenshot.ocrText, forType: .string)
                }
                .font(.caption)
                .buttonStyle(.link)
            }
        }
    }

    // MARK: - Actions

    private func copyImage() {
        guard let img = NSImage(contentsOfFile: screenshot.imagePath) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
    }

    private func revealInFinder() {
        NSWorkspace.shared.selectFile(screenshot.imagePath, inFileViewerRootedAtPath: "")
    }
}
