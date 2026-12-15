@testable import Shareglass
import XCTest

final class BrowserLogicTests: XCTestCase {
    private func file(_ name: String, size: Int64 = 0, days: Double = 0, dir: Bool = false) -> FileItem {
        FileItem(name: name, path: "/" + name, isDirectory: dir, size: size,
                 modified: Date(timeIntervalSince1970: days * 86400))
    }

    func testFoldersFirstAndNaturalOrder() {
        let items = [file("b 10.mkv"), file("Season 2", dir: true), file("b 2.mkv"), file("Extras", dir: true)]
        let names = FileListing.prepare(items, sortBy: .name, ascending: true).map(\.name)
        XCTAssertEqual(names, ["Extras", "Season 2", "b 2.mkv", "b 10.mkv"])
    }

    func testDescendingKeepsFoldersFirst() {
        let items = [file("a.mkv"), file("z.mkv"), file("Folder", dir: true)]
        let names = FileListing.prepare(items, sortBy: .name, ascending: false).map(\.name)
        XCTAssertEqual(names, ["Folder", "z.mkv", "a.mkv"])
    }

    func testSortBySizeAndDate() {
        let items = [file("small", size: 1, days: 3), file("big", size: 100, days: 1), file("mid", size: 50, days: 2)]
        XCTAssertEqual(FileListing.prepare(items, sortBy: .size, ascending: false).map(\.name), ["big", "mid", "small"])
        XCTAssertEqual(FileListing.prepare(items, sortBy: .date, ascending: true).map(\.name), ["big", "mid", "small"])
    }

    func testHiddenAndSearch() {
        let items = [file(".hidden"), file("@eaDir", dir: true), file("Movie.mkv"), file("Notes.txt")]
        XCTAssertEqual(FileListing.prepare(items, sortBy: .name, ascending: true).map(\.name), ["Movie.mkv", "Notes.txt"])
        XCTAssertEqual(FileListing.prepare(items, sortBy: .name, ascending: true, showHidden: true).count, 4)
        XCTAssertEqual(FileListing.prepare(items, sortBy: .name, ascending: true, search: "movie").map(\.name), ["Movie.mkv"])
    }

    func testHostsAreTrimmedAndDeduplicated() {
        var config = ServerConfig(primaryHost: " 192.168.1.10 ", fallbackHost: "")
        XCTAssertEqual(config.hosts, ["192.168.1.10"])
        config.fallbackHost = "10.0.0.1"
        XCTAssertEqual(config.hosts, ["192.168.1.10", "10.0.0.1"])
        config.fallbackHost = "192.168.1.10"
        XCTAssertEqual(config.hosts, ["192.168.1.10"])
    }

    func testStreamURLEncoding() {
        let url = SMBPath.url(host: "192.168.1.10", share: "media", path: "/Movies/A #1 (2020)/film ä.mkv")
        XCTAssertEqual(url?.absoluteString, "smb://192.168.1.10/media/Movies/A%20%231%20(2020)/film%20%C3%A4.mkv")
        XCTAssertEqual(SMBPath.url(host: "server", share: "s", path: "/")?.absoluteString, "smb://server/s")
    }

    func testLocation() {
        let root = Location.root(of: "media")
        XCTAssertEqual(root.title, "media")
        let sub = root.appending("Movies").appending("A")
        XCTAssertEqual(sub.path, "/Movies/A")
        XCTAssertEqual(sub.title, "A")
    }
}
