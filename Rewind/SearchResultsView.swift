import SwiftUI

struct SearchResultsView: View {
    let screenshots: [Screenshot]
    @Binding var selected: Screenshot?

    private let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 12)
    ]

    var body: some View {
        if screenshots.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(screenshots) { ss in
                        ScreenshotCard(screenshot: ss, isSelected: selected?.id == ss.id)
                            .onTapGesture { selected = ss }
                            .contextMenu { contextMenu(for: ss) }
                    }
                }
                .padding(16)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No results")
                .font(.headline)
            Text("Try a different search term or adjust your filters.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    @ViewBuilder
    private func contextMenu(for ss: Screenshot) -> some View {
        Button("Open Full Image") { selected = ss }
        Divider()
        Button("Copy OCR Text") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ss.ocrText, forType: .string)
        }
        .disabled(ss.ocrText.isEmpty)
        if let url = ss.browserURL {
            Button("Copy URL") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url, forType: .string)
            }
        }
        Divider()
        Button("Delete", role: .destructive) {
            Task { await Database.shared.delete(id: ss.id) }
        }
    }
}

struct ScreenshotCard: View {
    let screenshot: Screenshot
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
            info
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
    }

    private var thumbnail: some View {
        AsyncImage(url: URL(fileURLWithPath: screenshot.thumbnailPath)) { phase in
            switch phase {
            case .success(let img):
                img.resizable()
                    .aspectRatio(16 / 10, contentMode: .fill)
                    .clipped()
            case .failure:
                placeholderRect
                    .overlay(Image(systemName: "photo.slash").foregroundStyle(.tertiary))
            default:
                placeholderRect.overlay(ProgressView().scaleEffect(0.6))
            }
        }
        .aspectRatio(16 / 10, contentMode: .fill)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var placeholderRect: some View {
        Rectangle().fill(Color.secondary.opacity(0.12))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                appIcon
                Text(screenshot.activeApp)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text(timeLabel)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if !screenshot.windowTitle.isEmpty {
                Text(screenshot.windowTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var appIcon: some View {
        Group {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: screenshot.bundleID).first,
               let icon = app.icon {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: 14, height: 14)
    }

    private var timeLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(screenshot.timestamp) {
            return screenshot.timestamp.formatted(date: .omitted, time: .shortened)
        } else if cal.isDateInYesterday(screenshot.timestamp) {
            return "Yesterday"
        } else {
            return screenshot.timestamp.formatted(date: .abbreviated, time: .omitted)
        }
    }
}

