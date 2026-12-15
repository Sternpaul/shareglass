import SwiftUI

struct FileInfoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: FileItem
    let location: Location

    @State private var speedResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name") { Text(item.name).textSelection(.enabled) }
                    LabeledContent("Type", value: typeDescription)
                    if !item.isDirectory {
                        LabeledContent("Size", value: Formatting.size(item.size))
                    }
                    LabeledContent("Modified", value: Formatting.date(item.modified))
                    LabeledContent("Share", value: location.share)
                    LabeledContent("Path") { Text(item.path).textSelection(.enabled) }
                }
                if !viewerAvailable {
                    Section {
                        Text("A viewer for this file type comes in a later version.")
                            .foregroundStyle(.secondary)
                    }
                }
                if !item.isDirectory && item.size > 0 {
                    Section {
                        Button {
                            Task { await testSpeed() }
                        } label: {
                            HStack {
                                Text(isTesting ? "Reading…" : "Test read speed")
                                if isTesting { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(isTesting)
                        if let speedResult { Text(speedResult) }
                    } footer: {
                        Text("Reads up to 64 MB of this file and measures the transfer rate.")
                    }
                }
            }
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var typeDescription: String {
        if item.isDirectory { return "Folder" }
        let ext = (item.name as NSString).pathExtension.uppercased()
        return ext.isEmpty ? "File" : "\(ext) file"
    }

    private var viewerAvailable: Bool {
        switch item.kind {
        case .nativeVideo, .video, .audio, .image, .rawImage: true
        default: item.isDirectory
        }
    }

    private func testSpeed() async {
        guard let session = model.session else { return }
        isTesting = true
        defer { isTesting = false }
        let length = UInt64(min(item.size, 64 * 1024 * 1024))
        let started = Date()
        do {
            let data = try await session.read(share: location.share, path: item.path, range: 0 ..< length)
            let seconds = max(Date().timeIntervalSince(started), 0.001)
            let mbps = Double(data.count) * 8 / seconds / 1_000_000
            let host = await session.connectedHost ?? "?"
            speedResult = String(format: "%@ in %.2f s = %.0f Mbit/s (%.1f MB/s) via %@",
                                 Formatting.size(Int64(data.count)), seconds, mbps, mbps / 8, host)
            Log.info("Speed test \(item.name): \(speedResult ?? "")")
        } catch {
            speedResult = "Failed: \(error.localizedDescription)"
        }
    }
}
