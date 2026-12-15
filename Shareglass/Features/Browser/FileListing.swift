import Foundation

enum SortField: String, CaseIterable, Identifiable, Sendable {
    case name, date, size, kind
    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: "Name"
        case .date: "Date"
        case .size: "Size"
        case .kind: "Kind"
        }
    }
}

/// Turns a raw directory listing into what the browser shows.
enum FileListing {
    static func prepare(
        _ items: [FileItem],
        sortBy field: SortField,
        ascending: Bool,
        search: String = "",
        showHidden: Bool = false
    ) -> [FileItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let visible = items.filter { item in
            (showHidden || !FileNameRules.isHidden(item.name))
                && (query.isEmpty || item.name.localizedCaseInsensitiveContains(query))
        }
        return visible.sorted { a, b in
            // Folders always first.
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            let result = compare(a, b, field)
            if result == .orderedSame {
                return FileNameRules.naturalOrder(a.name, b.name)
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }

    private static func compare(_ a: FileItem, _ b: FileItem, _ field: SortField) -> ComparisonResult {
        switch field {
        case .name:
            return a.name.localizedStandardCompare(b.name)
        case .date:
            return order(a.modified ?? .distantPast, b.modified ?? .distantPast)
        case .size:
            return a.isDirectory ? a.name.localizedStandardCompare(b.name) : order(a.size, b.size)
        case .kind:
            let ea = (a.name as NSString).pathExtension.lowercased()
            let eb = (b.name as NSString).pathExtension.lowercased()
            return ea == eb ? .orderedSame : ea.localizedStandardCompare(eb)
        }
    }

    private static func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }
}
