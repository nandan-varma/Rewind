import SwiftUI

struct SearchResultsView: View {
    let screenshots: [Screenshot]
    @Binding var selected: Screenshot?
    var isFirstLaunch: Bool = false

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 290), spacing: 10)]

    var body: some View {
        if screenshots.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(screenshots) { ss in
                        ScreenshotCard(screenshot: ss, isSelected: selected?.id == ss.id)
                            .onTapGesture { selected = ss }
                            .contextMenu { contextMenu(for: ss) }
                    }
                }
                .padding(14)
            }
            .onAppear {
                AppIconCache.shared.prefetch(bundleIDs: screenshots.map(\.bundleID))
            }
            .onChange(of: screenshots) {
                AppIconCache.shared.prefetch(bundleIDs: screenshots.map(\.bundleID))
            }
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            if isFirstLaunch {
                firstLaunchState
            } else {
                noResultsState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(48)
    }

    private var firstLaunchState: some View {
        VStack(spacing: 16) {
            Image(systemName: "eye.circle")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)
            Text("Rewind is watching")
                .font(.title3.weight(.semibold))
            Text("Your screen history will appear here as captures are taken.\nRewind checks for changes every few seconds.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var noResultsState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("No results")
                .font(.headline)
            Text("Try a different search term, a broader date range, or clear the app filter.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func contextMenu(for ss: Screenshot) -> some View {
        Button("Open") { selected = ss }
        Divider()
        Button("Copy Extracted Text") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ss.ocrText, forType: .string)
        }
        .disabled(ss.ocrText.isEmpty)
        Button("Copy Image") { copyImage(at: ss.imagePath) }
        Button("Reveal in Finder") {
            NSWorkspace.shared.selectFile(ss.imagePath, inFileViewerRootedAtPath: "")
        }
        if let url = ss.browserURL {
            Divider()
            Button("Copy URL") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url, forType: .string)
            }
        }
        Divider()
        Button("Delete", role: .destructive) {
            Task {
                await Database.shared.delete(id: ss.id)
                SearchEngine.shared.refresh()
            }
        }
    }

    private func copyImage(at path: String) {
        guard let img = NSImage(contentsOfFile: path) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
    }
}

// MARK: - Screenshot Card

struct ScreenshotCard: View {
    let screenshot: Screenshot
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
            infoBar
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(selectionOverlay)
        .shadow(
            color: .black.opacity(isHovered || isSelected ? 0.14 : 0.07),
            radius: isHovered || isSelected ? 8 : 3,
            x: 0, y: isHovered ? 3 : 1
        )
        .animation(.easeInOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var cardBackground: some ShapeStyle {
        Color(nsColor: isHovered ? .selectedControlColor : .controlBackgroundColor)
            .opacity(isHovered ? 0.3 : 1)
    }

    private var selectionOverlay: some View {
        RoundedRectangle(cornerRadius: 10)
            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
    }

    // MARK: Thumbnail

    private var thumbnail: some View {
        AsyncImage(url: URL(fileURLWithPath: screenshot.thumbnailPath)) { phase in
            switch phase {
            case .success(let img):
                img.resizable()
                    .aspectRatio(contentMode: .fill)
            case .failure:
                placeholder.overlay(
                    Image(systemName: "photo.slash")
                        .foregroundStyle(.tertiary)
                )
            default:
                placeholder.overlay(ProgressView().scaleEffect(0.55))
            }
        }
        .aspectRatio(16 / 10, contentMode: .fill)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var placeholder: some View {
        Rectangle().fill(Color.secondary.opacity(0.1))
    }

    // MARK: Info Bar

    private var infoBar: some View {
        HStack(spacing: 6) {
            appIconView
            VStack(alignment: .leading, spacing: 1) {
                Text(screenshot.activeApp.isEmpty ? "Unknown" : screenshot.activeApp)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if !screenshot.windowTitle.isEmpty {
                    Text(screenshot.windowTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text(relativeTime)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private var appIconView: some View {
        Group {
            if let icon = AppIconCache.shared.icon(for: screenshot.bundleID) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .none
        return f
    }()

    private var relativeTime: String {
        let cal = Calendar.current
        let ts = screenshot.timestamp
        if cal.isDateInToday(ts) { return Self.timeFormatter.string(from: ts) }
        if cal.isDateInYesterday(ts) { return "Yesterday" }
        return Self.dateFormatter.string(from: ts)
    }
}
