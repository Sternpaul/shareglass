@testable import Shareglass
import XCTest

final class FileKindTests: XCTestCase {
    func testCommonVideos() {
        XCTAssertEqual(FileKind(fileName: "Movie.2024.2160p.mkv"), .video)
        XCTAssertEqual(FileKind(fileName: "clip.MP4"), .nativeVideo)
        XCTAssertEqual(FileKind(fileName: "old.avi"), .video)
        XCTAssertTrue(FileKind(fileName: "a.mov").isVideo)
    }

    func testImages() {
        XCTAssertEqual(FileKind(fileName: "IMG_0001.HEIC"), .image)
        XCTAssertEqual(FileKind(fileName: "photo.webp"), .image)
        XCTAssertEqual(FileKind(fileName: "DSC0001.ARW"), .rawImage)
        XCTAssertEqual(FileKind(fileName: "logo.svg"), .vectorImage)
        XCTAssertTrue(FileKind(fileName: "x.cr3").isImage)
    }

    func testOtherKinds() {
        XCTAssertEqual(FileKind(fileName: "song.flac"), .audio)
        XCTAssertEqual(FileKind(fileName: "Movie.en.srt"), .subtitle)
        XCTAssertEqual(FileKind(fileName: "manual.pdf"), .document)
        XCTAssertEqual(FileKind(fileName: "README"), .other)
        XCTAssertEqual(FileKind(fileName: "archive.rar"), .other)
    }

    func testEveryExtensionIsUnique() {
        let all = FileKind.extensions.values.flatMap { $0 }
        XCTAssertEqual(all.count, Set(all).count)
    }

    func testHiddenNames() {
        XCTAssertTrue(FileNameRules.isHidden("@eaDir"))
        XCTAssertTrue(FileNameRules.isHidden(".DS_Store"))
        XCTAssertTrue(FileNameRules.isHidden("._Movie.mkv"))
        XCTAssertFalse(FileNameRules.isHidden("Movies"))
    }

    func testNaturalOrder() {
        let names = ["Episode 10.mkv", "episode 2.mkv", "Episode 1.mkv"]
        XCTAssertEqual(names.sorted(by: FileNameRules.naturalOrder),
                       ["Episode 1.mkv", "episode 2.mkv", "Episode 10.mkv"])
    }
}
