enum LargeMarkdownFixture {
    static func make(byteCount: Int) -> String {
        var output = ""
        var section = 1

        while output.utf8.count < byteCount {
            output += block(section: section)
            section += 1
        }

        return output
    }

    private static func block(section: Int) -> String {
        """
        # Section \(section)

        This paragraph includes **strong text**, `inline code`, and a [reference link](https://example.com/\(section)).
        It is intentionally long enough to exercise wrapping, layout, parsing, and attributed rendering across many lines.

        > A quoted observation that should keep quote styling while preserving the source text exactly.

        - First item for section \(section)
        - Second item with ![Diagram](images/diagram-\(section).png)
        - Third item before a thematic break

        ---

        ```swift
        let section = \(section)
        let markdown = "**not strong inside code**"
        print(markdown)
        ```

        More prose after the code block, with enough text to resemble a real long-form document rather than a tiny synthetic snippet.

        """
    }
}
