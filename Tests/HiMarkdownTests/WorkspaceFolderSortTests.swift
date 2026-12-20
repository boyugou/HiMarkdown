import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceFolderSortTests: XCTestCase {
    private func file(_ name: String, date: Date? = nil) -> WorkspaceFileNode {
        WorkspaceFileNode(
            url: URL(fileURLWithPath: "/x/\(name)"),
            name: name,
            isDirectory: false,
            children: nil,
            modificationDate: date
        )
    }

    private func dir(_ name: String) -> WorkspaceFileNode {
        WorkspaceFileNode(
            url: URL(fileURLWithPath: "/x/\(name)"),
            name: name,
            isDirectory: true,
            children: [],
            modificationDate: nil
        )
    }

    func testDirectoriesAlwaysSortBeforeFilesRegardlessOfOrder() {
        let nodes = [file("a.md"), dir("z"), file("b.md"), dir("a")]
        for order in WorkspaceFolderSort.allCases {
            let sorted = WorkspaceFolderTree.sorted(nodes, by: order)
            let firstFileIndex = sorted.firstIndex { !$0.isDirectory }!
            let lastDirIndex = sorted.lastIndex { $0.isDirectory }!
            XCTAssertLessThan(lastDirIndex, firstFileIndex, "directories must precede files for \(order)")
        }
    }

    func testNameSortIsFinderStyleNatural() {
        let nodes = [file("file10.md"), file("file2.md"), file("file1.md")]
        let asc = WorkspaceFolderTree.sorted(nodes, by: .nameAscending).map(\.name)
        XCTAssertEqual(asc, ["file1.md", "file2.md", "file10.md"], "natural order, not lexicographic")
        let desc = WorkspaceFolderTree.sorted(nodes, by: .nameDescending).map(\.name)
        XCTAssertEqual(desc, ["file10.md", "file2.md", "file1.md"])
    }

    func testDateSortOrdersByModificationDate() {
        let old = Date(timeIntervalSince1970: 1_000)
        let mid = Date(timeIntervalSince1970: 2_000)
        let new = Date(timeIntervalSince1970: 3_000)
        let nodes = [file("a.md", date: mid), file("b.md", date: new), file("c.md", date: old)]
        XCTAssertEqual(
            WorkspaceFolderTree.sorted(nodes, by: .dateModifiedNewest).map(\.name),
            ["b.md", "a.md", "c.md"]
        )
        XCTAssertEqual(
            WorkspaceFolderTree.sorted(nodes, by: .dateModifiedOldest).map(\.name),
            ["c.md", "a.md", "b.md"]
        )
    }

    func testFlattenedFilesCollectsEveryFileSortedWithoutDirectories() {
        let tree = [
            dir("sub"),
            file("root.md", date: Date(timeIntervalSince1970: 50)),
        ]
        // Give the directory some nested files.
        let nested = WorkspaceFileNode(
            url: URL(fileURLWithPath: "/x/sub"), name: "sub", isDirectory: true,
            children: [
                file("b.md", date: Date(timeIntervalSince1970: 100)),
                file("a.md", date: Date(timeIntervalSince1970: 200)),
            ],
            modificationDate: nil
        )
        let nodes = [nested, tree[1]]

        let byName = WorkspaceFolderTree.flattenedFiles(nodes, by: .nameAscending)
        XCTAssertEqual(byName.map(\.name), ["a.md", "b.md", "root.md"])
        XCTAssertTrue(byName.allSatisfy { !$0.isDirectory }, "flat list has no directories")

        let byNewest = WorkspaceFolderTree.flattenedFiles(nodes, by: .dateModifiedNewest)
        XCTAssertEqual(byNewest.map(\.name), ["a.md", "b.md", "root.md"])
    }

    func testCurrentReadsPersistedPreferenceWithNameDefault() {
        let key = EditorPreferences.workspaceFolderSortKey
        let previous = UserDefaults.standard.string(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(WorkspaceFolderSort.current, .nameAscending)
        UserDefaults.standard.set(WorkspaceFolderSort.dateModifiedNewest.rawValue, forKey: key)
        XCTAssertEqual(WorkspaceFolderSort.current, .dateModifiedNewest)
    }
}
