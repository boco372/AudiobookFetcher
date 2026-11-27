import SwiftUI

/// Shows what is selected, the total size, the free space on the phone,
/// and starts the download (or sends you to delete things first).
struct ReviewView: View {
    let client: ServerClient

    @EnvironmentObject var transfer: TransferModel
    @EnvironmentObject var local: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingCleanup = false

    private var shortfall: Int64 { transfer.shortfall(freeBytes: local.freeBytes) }

    private var canDownload: Bool {
        local.rootURL != nil && shortfall == 0 && !transfer.toDownload.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                selectedSection
                switch transfer.phase {
                case .idle:
                    idleSection
                case .planning:
                    planningSection
                case .ready, .downloading, .finished:
                    planSections
                }
                if !transfer.failures.isEmpty {
                    failuresSection
                }
            }
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .disabled(transfer.phase == .downloading)
                }
            }
            .task { start() }
            .sheet(isPresented: $showingCleanup, onDismiss: {
                local.refreshFreeSpace()
                transfer.recheckLocal(local)
            }) {
                CleanupView()
            }
        }
        .interactiveDismissDisabled(transfer.phase == .downloading)
    }

    private func start() {
        local.refreshFreeSpace()
        if transfer.phase == .idle {
            transfer.preparePlan(client: client, local: local)
        } else {
            transfer.recheckLocal(local)
        }
    }

    // MARK: Sections

    private var selectedSection: some View {
        Section("Selected") {
            ForEach(transfer.selected.values.sorted { $0.url.path < $1.url.path }) { entry in
                Label(client.relativePath(of: entry.url),
                      systemImage: entry.isFolder ? "folder" : "music.note")
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private var idleSection: some View {
        Section {
            if !transfer.statusText.isEmpty {
                Text(transfer.statusText).foregroundStyle(.red).font(.footnote)
            }
            if transfer.selected.isEmpty {
                Text("Nothing is selected.").foregroundStyle(.secondary)
            } else {
                Button("Calculate Size") {
                    transfer.preparePlan(client: client, local: local)
                }
            }
        }
    }

    @ViewBuilder
    private var planningSection: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text(transfer.statusText).font(.footnote)
            }
            Button("Cancel", role: .destructive) { transfer.cancelPlanning() }
        }
    }

    @ViewBuilder
    private var planSections: some View {
        Section("Download") {
            LabeledContent("Files to download", value: "\(transfer.toDownload.count)")
            LabeledContent("Download size", value: formatBytes(transfer.neededBytes))
            if transfer.alreadyHaveCount > 0 {
                LabeledContent("Already on phone (skipped)", value: "\(transfer.alreadyHaveCount)")
            }
            if transfer.unknownSizes > 0 {
                Text("\(transfer.unknownSizes) files did not report a size, so the real total may be higher.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if transfer.toDownload.isEmpty && transfer.phase != .downloading {
                Text("Everything selected is already on the phone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            LabeledContent("Free space now", value: formatBytes(local.freeBytes))
            if shortfall > 0 {
                Label("Not enough space. Free up at least \(formatBytes(shortfall)).",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.subheadline)
                if transfer.phase == .ready {
                    Button {
                        showingCleanup = true
                    } label: {
                        Label("Choose Items to Delete…", systemImage: "trash")
                    }
                }
            } else if transfer.neededBytes > 0 {
                Label("Enough space.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.subheadline)
            }
            if local.rootURL == nil {
                Text("Choose the audiobook folder on the main screen first.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Space on this phone")
        } footer: {
            Text("A safety margin of \(formatBytes(TransferModel.reserveBytes)) is always kept free.")
        }

        actionSection
    }

    @ViewBuilder
    private var actionSection: some View {
        Section {
            switch transfer.phase {
            case .ready:
                Button {
                    transfer.startDownload(local: local)
                } label: {
                    Label("Download \(formatBytes(transfer.neededBytes))", systemImage: "arrow.down.circle.fill")
                }
                .disabled(!canDownload)
                if !transfer.statusText.isEmpty {
                    Text(transfer.statusText).font(.footnote)
                }
            case .downloading:
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: transfer.progressFraction)
                    Text("\(transfer.filesDone) of \(transfer.toDownload.count) files done")
                        .font(.footnote)
                        .monospacedDigit()
                    Text(transfer.currentFile)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Button("Cancel", role: .destructive) { transfer.cancelDownload() }
            case .finished:
                Text(transfer.statusText).font(.footnote)
                Button("Finish and Clear Selection") {
                    transfer.reset()
                    dismiss()
                }
            default:
                EmptyView()
            }
        } footer: {
            if transfer.phase == .downloading {
                Text("Keep this app open until the download finishes.")
            }
        }
    }

    private var failuresSection: some View {
        Section("Problems") {
            ForEach(transfer.failures, id: \.self) { message in
                Text(message).font(.footnote)
            }
        }
    }
}
