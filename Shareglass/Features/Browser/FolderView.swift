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
    @State private var randomFilter: RandomFilter?

    @AppStorage("browser.sortField") private var sortField: SortField = .name
    @AppStorage("browser.sortAscending") private var sortAscending = true
    @AppStorage("browser.showHidden") private var showHidden = false
    @AppStorage("browser.viewMode") private var viewMode: ViewMode = .list

    private var visibleItems: [FileItem] {
        FileListing.prepare(items, sortBy: sortField, ascending: sortAscending, search: search, showHidden: showHidden)
    }

    var body: some View {
        content
        // Separate view from the gallery cover below: two covers on one view can clash.
        .background {
            Color.clear.fullScreenCover(item: $randomFilter) { filter in
                RandomGalleryView(location: location, filter: filter)
            }
        }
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
            ToolbarItem(placement: .topBarTrailing) { optionsMenu }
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
    private var content: some View {
        switch viewMode {
        case .list:
            List(visibleItems) { item in
                row(for: item).contextMenu { infoButton(item) }
            }
            .listStyle(.plain)
        case .smallIcons, .largeIcons:
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: viewMode.tileWidth), spacing: 12, alignment: .top)],
                          spacing: 16) {
                    ForEach(visibleItems) { item in
                        tile(for: item).contextMenu { infoButton(item) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private func infoButton(_ item: FileItem) -> some View {
        Button {
            infoItem = item
        } label: {
            Label("Info", systemImage: "info.circle")
        }
    }

    @ViewBuilder
    private func row(for item: FileItem) -> some View {
        if item.isDirectory {
            NavigationLink(value: location.appending(item.name)) {
                FileRow(item: item, location: location)
            }
        } else {
            Button {
                open(item)
            } label: {
                FileRow(item: item, location: location)
            }
            .tint(.primary)
        }
    }

    @ViewBuilder
    private func tile(for item: FileItem) -> some View {
        let tile = FileTile(item: item, location: location, showsDetails: viewMode == .largeIcons)
        if item.isDirectory {
            NavigationLink(value: location.appending(item.name)) { tile }
                .buttonStyle(.plain)
        } else {
            Button {
                open(item)
            } label: {
                tile
            }
            .buttonStyle(.plain)
        }
    }

    private var optionsMenu: some View {
        Menu {
            Menu {
                ForEach(RandomFilter.allCases) { filter in
                    Button {
                        randomFilter = filter
                    } label: {
                        Label(filter.label, systemImage: filter.symbol)
                    }
                }
            } label: {
                Label("Play Random Here", systemImage: "shuffle")
            }
            Divider()
            Picker("View", selection: $viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Label(mode.label, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.inline)
            Picker("Sort by", selection: $sortField) {
                ForEach(SortField.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Ascending", isOn: $sortAscending)
            Divider()
            Toggle("Show hidden files", isOn: $showHidden)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("View and sort")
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

enum ViewMode: String, CaseIterable, Identifiable {
    case list, smallIcons, largeIcons
    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: "List"
        case .smallIcons: "Small Icons"
        case .largeIcons: "Large Icons"
        }
    }

    var symbol: String {
        switch self {
        case .list: "list.bullet"
        case .smallIcons: "square.grid.3x3"
        case .largeIcons: "square.grid.2x2"
        }
    }

    /// Smallest tile width; the grid fits as many columns as it can.
    var tileWidth: CGFloat { self == .largeIcons ? 160 : 96 }
}

struct FileRow: View {
    let item: FileItem
    let location: Location

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(item: item, location: location, iconFont: .title3)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(2)
                Text(FileTile.subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// A square preview with the name below, for the icon views.
struct FileTile: View {
    let item: FileItem
    let location: Location
    let showsDetails: Bool

    var body: some View {
        VStack(spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ThumbnailView(item: item, location: location, iconFont: .system(size: showsDetails ? 56 : 36))
                }
                .background(item.isDirectory ? Color.clear : Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.name)
                .font(showsDetails ? .footnote : .caption2)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if showsDetails {
                Text(item.isDirectory ? Formatting.date(item.modified) : Formatting.size(item.size))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }

    static func subtitle(for item: FileItem) -> String {
        let date = Formatting.date(item.modified)
        return item.isDirectory ? date : [Formatting.size(item.size), date].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The file's preview (photos and videos) or its icon. Loads when it scrolls into view
/// and stops when it scrolls out again.
struct ThumbnailView: View {
    @Environment(AppModel.self) private var model
    let item: FileItem
    let location: Location
    let iconFont: Font

    @State private var image: UIImage?

    init(item: FileItem, location: Location, iconFont: Font = .title3) {
        self.item = item
        self.location = location
        self.iconFont = iconFont
        _image = State(initialValue: ThumbnailLoader.shared.cached(for: item, in: location))
    }

    var body: some View {
        ZStack {
            if let image {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                if item.kind.isVideo {
                    Image(systemName: "play.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.5), in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(4)
                }
            } else {
                Image(systemName: item.isDirectory ? "folder.fill" : item.kind.symbol)
                    .font(iconFont)
                    .foregroundStyle(item.isDirectory ? Color.accentColor : item.kind.tint)
            }
        }
        .task(id: item.id) {
            guard image == nil, ThumbnailLoader.supports(item), let session = model.session else { return }
            if let loaded = await ThumbnailLoader.shared.thumbnail(for: item, in: location, session: session) {
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
        }
    }
}
