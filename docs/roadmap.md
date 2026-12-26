# Roadmap

Measured on 2026-12-25, Apple M4, macOS 27.3, small sample files.

| | |
|---|---|
| Engine start | about 0.6 s |
| Open and lay out a file | 0.2 to 0.45 s after that |
| Draw a page on the GPU | 2 to 12 ms once warm |
| CPU when idle | 0% |
| Memory | whole app: 253 MB with one document open (was 391), 558 MB with three (was 706) |
| App size | 134 MB (DMG 24 MB) |

## Next, most useful first

1. **Memory.** Every document runs its own copy of the engine. Sharing one would save about 150 MB for each document after the first.
2. **Autocorrect for grammar**, using the system's grammar checker.
3. **Missing from Office:** see the end of `office-checklist.md`. Open files made with the newest features in Microsoft Office first, then the known limits there.
4. **Assistants:** try the MCP server with more apps, and serve it over local HTTP for apps that cannot start a program.
5. **Real files.** The compatibility tests are hand-made. Collect files saved by Microsoft Office and compare page by page.
6. **Files that lose something:** see "gaps" in `core-review.md`. Also HTML parts inside Word files and styled SVG pictures, which need two more libraries.
7. **Old formats** (doc, xls, ppt), passwords, and other systems. The engine host is portable; the interface is not.
8. **Accessibility:** the page itself is not yet readable by VoiceOver.
9. **Release:** Developer ID signing and notarization, automatic updates.
