import SwiftUI

struct FolderView: View {
    @Environment(AppModel.self) private var model
    let location: Location

    @State private var items: [FileItem] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var search = ""
    @State private var openedItem: OpenedItem?
    @State private var infoItem: FileItem?

    @AppStorage("browser.sortField") private var sortField: SortField = .name
    @AppStorage("browser.sortAscending") private var sortAscending = true
    @AppStorage("browser.showHidden") private var showHidden = false

    private var visibleItems: [FileItem] {
        FileListing.prepare(items, sortBy: sortField, ascending: sortAscending, search: search, showHidden: showHidden)
    }

    var body: some View {
        List(visibleItems) { item in
            row(for: item)
                .contextMenu {
                    Button {
                        infoItem = item
                    } label: {
                        Label("Info", systemImage: "info.circle")
                    }
                }
        }
        .listStyle(.plain)
        .overlay {
            LoadStateOverlay(
                isLoading: isLoading && items.isEmpty,
                errorText: errorText,
                isEmpty: visibleItems.isEmpty,
                emptyText: search.isEmpty ? "Empty folder" : "No matches",
                retry: load
            )
        }
        .navigationTitle(location.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Filter this folder")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { sortMenu }
        }
        .refreshable { await load() }
        .task { if items.isEmpty { await load() } }
        .fullScreenCover(item: $openedItem) { opened in
            GalleryView(items: opened.items, startAt: opened.item, location: location)
        }
        .sheet(item: $infoItem) { item in
            FileInfoView(item: item, location: location)
        }
    }

    @ViewBuilder
    private func row(for item: FileItem) -> some View {
        if item.isDirectory {
            NavigationLink(value: location.appending(item.name)) {
                FileRow(item: item)
            }
        } else {
            Button {
                open(item)
            } label: {
                FileRow(item: item)
            }
            .tint(.primary)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sortField) {
                ForEach(SortField.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Ascending", isOn: $sortAscending)
            Divider()
            Toggle("Show hidden files", isOn: $showHidden)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("Sort")
    }

    private func open(_ item: FileItem) {
        switch item.kind {
        case .nativeVideo, .video, .image, .rawImage:
            // Swipe through all photos and videos of this folder, in the order shown.
            let media = visibleItems.filter { $0.kind.isVideo || $0.kind == .image || $0.kind == .rawImage }
            openedItem = OpenedItem(item: item, items: media)
        case .audio:
            openedItem = OpenedItem(item: item, items: [item])
        default:
            infoItem = item
        }
    }

    private func load() async {
        guard let session = model.session else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await session.listDirectory(location)
            errorText = nil
        } catch {
            Log.error("Listing \(location.share)\(location.path) failed: \(error.localizedDescription)")
            errorText = error.localizedDescription
        }
    }
}

struct OpenedItem: Identifiable {
    /// The file that was tapped.
    let item: FileItem
    /// Everything the gallery can swipe through.
    let items: [FileItem]
    var id: String { item.id }
}

struct FileRow: View {
    let item: FileItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.isDirectory ? "folder.fill" : item.kind.symbol)
                .font(.title3)
                .foregroundStyle(item.isDirectory ? Color.accentColor : item.kind.tint)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        let date = Formatting.date(item.modified)
        return item.isDirectory ? date : [Formatting.size(item.size), date].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
