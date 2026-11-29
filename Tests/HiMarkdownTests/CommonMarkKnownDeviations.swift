/// CommonMark 0.31.2 specification examples the HTML exporter does not yet
/// render as the specification says, grouped by spec section. The list is a
/// ratchet for `CommonMarkSpecConformanceTests`: an example listed here must
/// still differ, an example not listed must match. Fixing a parser bug means
/// deleting its numbers here; a regression in a conforming example fails the
/// test. Some entries are deliberate (the editor keeps `[]()` and `#tag` as
/// editing-friendly constructs).
enum CommonMarkKnownDeviations {
    static let examples: Set<Int> = [
        // Tabs (6)
        2, 4, 5, 6, 7, 9,
        // Backslash escapes (3)
        20, 21, 24,
        // Thematic breaks (1)
        61,
        // Setext headings (5)
        81, 82, 90, 93, 96,
        // Indented code blocks (1)
        110,
        // Fenced code blocks (2)
        131, 133,
        // HTML blocks (21)
        148, 162, 163, 164, 165, 166, 167, 169, 170, 171, 172, 173, 174, 176, 177, 178, 179,
        180, 181, 182, 183,
        // Link reference definitions (14)
        193, 195, 196, 197, 198, 200, 201, 202, 206, 208, 209, 213, 217, 218,
        // Paragraphs (1)
        226,
        // Block quotes (5)
        236, 237, 238, 249, 252,
        // List items (19)
        257, 264, 273, 274, 276, 278, 280, 285, 289, 290, 292, 293, 294, 295, 296, 297, 298, 299,
        300,
        // Lists (16)
        304, 307, 308, 309, 310, 311, 312, 313, 315, 317, 318, 319, 320, 321, 323, 324,
        // Code spans (5)
        335, 337, 342, 344, 346,
        // Emphasis and strong emphasis (4): block classification / raw HTML.
        367, 475, 476, 477,
        // Links (28)
        484, 487, 488, 489, 490, 491, 493, 494, 502, 504, 507, 508, 518, 519, 520, 524, 526,
        532, 533, 536, 538, 540, 541, 547, 548, 556, 559, 568,
        // Images (10)
        573, 574, 575, 576, 577, 585, 587, 589, 590, 593,
        // Autolinks (1)
        603,
        // Raw HTML (1)
        631,
        // Hard line breaks (8)
        638, 640, 641, 642, 643, 644, 645, 646,
        // Soft line breaks (1)
        649,
    ]
}
