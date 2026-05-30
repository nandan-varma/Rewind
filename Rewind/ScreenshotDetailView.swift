import SwiftUI

struct ScreenshotDetailView: View {
    let screenshot: Screenshot
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false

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
        .frame(minWidth: 700, minHeight: 500)
        .alert("Delete Screenshot", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                Task { await Database.shared.delete(id: screenshot.id) }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This screenshot will be permanently deleted.")
        }
    }

    private var toolbar: some View {
        HStack {
            Button(action: { dismiss() }) {
                Label("Close", systemImage: "xmark")
            }
            .buttonStyle(.plain)

            Spacer()

            Text(screenshot.timestamp.formatted(date: .complete, time: .standard))
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button(action: { showDeleteConfirm = true }) {
                Label("Delete", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var imageView: some View {
        AsyncImage(url: URL(fileURLWithPath: screenshot.imagePath)) { phase in
            switch phase {
            case .success(let img):
                img.resizable()
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(8)
                    .shadow(radius: 4)
            case .failure:
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.1))
                    .overlay(Image(systemName: "photo.slash").foregroundStyle(.secondary))
                    .frame(height: 300)
            default:
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.1))
                    .frame(height: 300)
                    .overlay(ProgressView())
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var metadataCard: some View {
        GroupBox("Details") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                metaRow("App", value: screenshot.activeApp)
                if !screenshot.windowTitle.isEmpty {
                    metaRow("Window", value: screenshot.windowTitle)
                }
                if let url = screenshot.browserURL {
                    metaRow("URL", value: url)
                }
                if let tab = screenshot.tabName {
                    metaRow("Tab", value: tab)
                }
                metaRow("Time", value: screenshot.timestamp.formatted(date: .abbreviated, time: .standard))
                metaRow("Display", value: "Display \(screenshot.displayNumber + 1)")
            }
        }
    }

    private func metaRow(_ label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var ocrCard: some View {
        GroupBox("Extracted Text") {
            ScrollView {
                Text(screenshot.ocrText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)
        }
    }
}
