import Foundation
import Testing
@testable import MarkdownCore

@Suite("Relative references in relocated Markdown")
struct MarkdownRelativeReferenceRebaserTests {
    private let original = URL(fileURLWithPath: "/fixture/South #1/Index.md")
    private let copy = URL(fileURLWithPath: "/fixture/Copies/Index.md")

    @Test func relativeDestinationsKeepTitlesEscapesAndReferences() {
        let source = """
        👩‍💻 **[Detail](./Detail%20note.md#route "Survey")**

        [![South](<./assets/south map.png>)](../Shared/Notes.md)

        ![Map][map]
        [Route][route]

        [map]:   ./assets/a%23b.png "Photo"
        [route]: ./Route.md#route
        """
        let expected = """
        👩‍💻 **[Detail](../South%20%231/Detail%20note.md#route "Survey")**

        [![South](<../South%20%231/assets/south map.png>)](../Shared/Notes.md)

        ![Map][map]
        [Route][route]

        [map]:   ../South%20%231/assets/a%23b.png "Photo"
        [route]: ../South%20%231/Route.md#route
        """
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
    }

    @Test func imageTagsKeepTheirPictures() {
        let source = """
        <img alt="A" src="assets/map.png" width="200">

        <p align="center">
          <IMG src='./south%20map.png'> <img data-src="no.png" src="../Shared/a.png">
        </p>

        Text <img src="b.png"> and `<img src="b.png">` <!-- <img src="b.png"> -->

        ```html
        <img src="b.png">
        ```

        <img src="https://example.org/a.png"> <img src="/a.png">
        """
        let expected = """
        <img alt="A" src="../South%20%231/assets/map.png" width="200">

        <p align="center">
          <IMG src='../South%20%231/south%20map.png'> <img data-src="no.png" src="../Shared/a.png">
        </p>

        Text <img src="../South%20%231/b.png"> and `<img src="b.png">` <!-- <img src="b.png"> -->

        ```html
        <img src="b.png">
        ```

        <img src="https://example.org/a.png"> <img src="/a.png">
        """
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
        let picture = original.deletingLastPathComponent().appendingPathComponent("b.png").standardizedFileURL
        let moved = MarkdownRelativeReferenceRebaser.rebase("<img src=\"b.png\">", from: original, to: original) {
            $0 == picture ? picture.deletingLastPathComponent().appendingPathComponent("New name.png") : nil
        }
        #expect(moved == "<img src=\"New%20name.png\">")
        let words = "<img alt=\"src='c.png'\" src=\"b.png\"> \\<img src=\"b.png\"> <img alt='a \"' src='b.png'>"
        #expect(
            MarkdownRelativeReferenceRebaser.rebase(words, from: original, to: copy)
                == "<img alt=\"src='c.png'\" src=\"../South%20%231/b.png\"> \\<img src=\"b.png\"> "
                + "<img alt='a \"' src='../South%20%231/b.png'>"
        )
    }

    @Test func onlyLiveRelativeMarkdownDestinationsAreRewritten() {
        let source = """
        [Local](note.md) [Heading](#route) [Web](https://example.org/a)
        [Absolute](/assets/map.png) [Encoded absolute](%2Fassets/map.png) ![Data](data:image/png;base64,VGVzdA==)

        `[Inline example](example.md)`

        ```markdown
        ![Literal](example.png)

        [example]: sample.md
        ```

        > ```markdown
        > [Quoted example](example.md)
        > ```

        <!-- [Commented example](example.md) -->
        """
        let expected = source.replacingOccurrences(of: "[Local](note.md)", with: "[Local](../South%20%231/note.md)")
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
        #expect(MarkdownRelativeReferenceRebaser.rebase(
            source, from: original, to: original.deletingLastPathComponent().appendingPathComponent("Copy.md")
        ) == source)
    }

    @Test func destinationsInTitlesAndOtherLiteralContentStayVerbatim() {
        let source = """
        [Open](guide.md "Use ![icon](icon.png)")
        ![Map](map.png "Example: [open](example.md)")

        [guide]: notes.md "Example ![label](sample.png) and `ticks`"

        A comment <!-- [literal](comment.md) --> and a [real link](visible.md).
        Example `[sample](code.md)
        continued inline code` and a [real image link](image.png).

        > > ~~~~markdown
        > > ![Literal](literal.png)
        > > ~~~
        > > [Still literal](literal.md)
        > > ~~~~
        > > [Actual](after.md)
        """
        let expected = source
            .replacingOccurrences(of: "(guide.md", with: "(../South%20%231/guide.md")
            .replacingOccurrences(of: "(map.png", with: "(../South%20%231/map.png")
            .replacingOccurrences(of: ": notes.md", with: ": ../South%20%231/notes.md")
            .replacingOccurrences(of: "(visible.md", with: "(../South%20%231/visible.md")
            .replacingOccurrences(of: "(image.png", with: "(../South%20%231/image.png")
            .replacingOccurrences(of: "(after.md", with: "(../South%20%231/after.md")
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
    }

    @Test func imagesKeepTheirFrontMatterBaseAndCoverAcrossFolders() {
        let source = """
        ---
        title: South
        root-url: 'site images'
        cover-image: "./cover%20photo.png"
        ---
        ![Route](/maps/route.png)
        """
        let expected = source
            .replacingOccurrences(of: "'site images'", with: "'../South #1/site images'")
            .replacingOccurrences(of: "./cover%20photo.png", with: "../South%20%231/cover%20photo.png")
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)

        let absolute = "+++\nroot-url: /site\ncover-image: /images/cover.png\n+++\n"
        #expect(MarkdownRelativeReferenceRebaser.rebase(absolute, from: original, to: copy) == absolute)
        let metadataOnly = "---\nroot-url: site\n...\n"
        #expect(MarkdownRelativeReferenceRebaser.rebase(metadataOnly, from: original, to: copy)
            == "---\nroot-url: \"../South #1/site\"\n...\n")
        let body = "# Note\n\nroot-url: site\n"
        #expect(MarkdownRelativeReferenceRebaser.rebase(body, from: original, to: copy) == body)
    }

    @Test func movingANoteWithItsAssetsKeepsTheReferencesRelativeToTheirNewLocations() {
        let source = """
        ---
        root-url: 'site images'
        cover-image: "./cover%20photo.png"
        ---
        ![Route](/maps/route.png)
        [Detail](./Detail.md#map "Leave <!-- in the title")

        <!-- [literal]: ./unused.md -->
        [reference]: ./Detail.md#map
        """
        let oldDirectory = original.deletingLastPathComponent()
        let newDirectory = copy.deletingLastPathComponent()
        let movedTogether = MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) { target in
            guard target.pathComponents.starts(with: oldDirectory.pathComponents) else { return nil }
            return target.pathComponents.dropFirst(oldDirectory.pathComponents.count)
                .reduce(newDirectory) { $0.appendingPathComponent($1) }
        }
        #expect(movedTogether == source)

        let paths = [
            oldDirectory.appendingPathComponent("site images"): newDirectory
                .appendingPathComponent("New Parent/site images"),
            oldDirectory.appendingPathComponent("cover photo.png"): newDirectory
                .appendingPathComponent("New Parent/cover photo.png"),
            oldDirectory.appendingPathComponent("Detail.md"): newDirectory
                .appendingPathComponent("New Parent/Detail.md")
        ]
        let movedToSubfolder = MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) { target in
            paths[target.standardizedFileURL]
        }
        #expect(movedToSubfolder == source
            .replacingOccurrences(of: "'site images'", with: "'New Parent/site images'")
            .replacingOccurrences(of: "./cover%20photo.png", with: "New%20Parent/cover%20photo.png")
            .replacingOccurrences(of: "./Detail.md#map", with: "New%20Parent/Detail.md#map"))
    }

    @Test func aDocumentThatMovesAwayAndBackHasTheSameLinks() {
        let source = """
        ![Map](map.png) [Up](../Shared/Notes.md) [Down](parts/one%20two.md#top) <./site map.png>
        [Folder](parts/) [Here](Index.md) [Time](./10:30.md)

        [far]: ../../elsewhere/x.md
        """
        for place in ["Copies", "Copies/Deep/Er", "South #1/parts", "", "../other"] {
            let away = URL(fileURLWithPath: "/fixture/\(place)/Index.md").standardizedFileURL
            let moved = MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: away) {
                $0.path == original.path ? away : nil
            }
            #expect(moved != source)
            let back = MarkdownRelativeReferenceRebaser.rebase(moved, from: away, to: original) {
                $0.path == away.path ? original : nil
            }
            #expect(back == source, "by way of \(place)")
        }
    }

    @Test func aLinkWithoutAFileStaysIfAsked() {
        let moved = MarkdownRelativeReferenceRebaser.rebase(
            "![a](map.png) [b](later.md)", from: original, to: copy,
            isMissing: { $0.lastPathComponent == "later.md" }
        )
        #expect(moved == "![a](../South%20%231/map.png) [b](later.md)")
    }

    @Test func aPathDoesNotLeaveAFolderToReturnToIt() {
        func rebased(_ link: String, to folder: String) -> String {
            MarkdownRelativeReferenceRebaser.rebase(
                "[a](\(link))", from: original, to: URL(fileURLWithPath: "/fixture/\(folder)/Index.md")
            )
        }
        #expect(rebased("x.md", to: "South #1/parts") == "[a](../x.md)")
        #expect(rebased("parts/x.md", to: "South #1/parts") == "[a](x.md)")
        #expect(rebased("parts/", to: "South #1/parts") == "[a](./)")
        #expect(rebased("../Copies/x.md", to: "Copies") == "[a](x.md)")
        #expect(rebased("../Copies", to: "Copies/Deep") == "[a](../../Copies)")
    }

    @Test func onlyActualCommentsProtectReferenceDefinitions() {
        let source = """
        [One](one.md "Literal <!-- in the title") and [Two](two.md) <!-- actual comment -->

        Text <!--
        [example]: ./literal.md
        -->

        [live]: ./live.md
        """
        let expected = source
            .replacingOccurrences(of: "(one.md", with: "(../South%20%231/one.md")
            .replacingOccurrences(of: "(two.md", with: "(../South%20%231/two.md")
            .replacingOccurrences(of: ": ./live.md", with: ": ../South%20%231/live.md")
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
    }

    /// The system writes `/var` for what exists, and `/private/var` for the place that a file is about to get.
    @Test func twoSpellingsOfOneFolderMakeNoWayAround() {
        let old = URL(fileURLWithPath: "/var/mobile/Notes/trip/Plan.md")
        let new = URL(fileURLWithPath: "/private/var/mobile/Notes/archive/trip/Plan.md")
        let source = "[b](../Budget.md) [r](Route.md)"
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: old, to: new)
            == "[b](../../Budget.md) [r](../../trip/Route.md)")
        let together = MarkdownRelativeReferenceRebaser.rebase(source, from: old, to: new) { target in
            target.lastPathComponent == "Route.md"
                ? URL(fileURLWithPath: "/var/mobile/Notes/archive/trip/Route.md")
                : nil
        }
        #expect(together == "[b](../../Budget.md) [r](Route.md)")
    }

    @Test func modelMatchesEditorMathSettings() {
        let source = #"\([sample](sample.md)\) and $[literal](math.md)$"#
        let expected = #"\([sample](sample.md)\) and $[literal](../South%20%231/math.md)$"#
        let options = MarkdownSyntaxOptions(inlineMath: false, latexMathDelimiters: true)
        #expect(MarkdownRelativeReferenceRebaser
            .rebase(source, from: original, to: copy, syntaxOptions: options) == expected)
    }

    @Test func filenamesWithMalformedPercentEscapesKeepTheirLiteralSpellingOnDisk() {
        let source = "[Budget](100%done%20final.md#target%20heading) ![Map](100%done.png)"
        let expected = "[Budget](../South%20%231/100%25done%2520final.md#target%20heading) ![Map](../South%20%231/100%25done.png)"
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
    }

    @Test func relativeTargetsKeepExactEscapedNamesAndLineEndings() {
        let source = "[Trail\r\nmap](./north\\(old\\).md#%E8%B7%AF%E7%BA%BF)\r\n"
        let expected = "[Trail\r\nmap](../South%20%231/north\\(old\\).md#%E8%B7%AF%E7%BA%BF)\r\n"
        #expect(MarkdownRelativeReferenceRebaser.rebase(source, from: original, to: copy) == expected)
    }
}
