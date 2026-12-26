# Review of the ONLYOFFICE engine: compatibility with Microsoft Office

Date: 2026-12-25. Base: ONLYOFFICE core `ed63e94`, sdkjs `9d21388`.

## What was reviewed

- Files were opened, passed through the editor and saved again, then compared with the original. Three large test
  files hold one example of each feature: `Tests/compat/word_cases.py` (456 checks), `excel_cases.py` (229) and
  `powerpoint_cases.py` (202). They are hand-written packages, not files saved by Microsoft Office.
- The losses that were fixed were followed to the converter (`vendor/core`) or the editor (`vendor/sdkjs`).
- Not covered: old binary formats (doc, xls, ppt), password-protected files, macros, most page layout, and formula results.
- Microsoft Office was not available. Statements about what Word, Excel or PowerPoint does come from the file format and
  known behaviour, not from opening the saved files in Office.

## The two reported Word faults

- **List numbers in Times New Roman:** an engine fault, fixed by `sdkjs/0001`.
- **Table shrinks to its contents:** not an engine fault. `Tests/make_fixtures.py` (lines 19 and 21) writes
  `<w:tblW w="9000"` and `<w:tcW w="3000"` without the `w:` prefix on the `w` attribute, so the file has no valid
  width. With `w:w="..."` the engine lays the table out at the full 9000 twips (3 x 52.9 mm). The fixture still has
  to be corrected.

## Patches

All tests are in `Tests/compat/test_patches.py`. Each builds its own file, opens and saves it with `qo-probe`, and
checks the result. Unpatched: 0 of 11 pass. All patches: 11 of 11 pass.

| Patch | Problem | Fix | Test result without the patch |
|---|---|---|---|
| core/0001-xlsx-number-precision | Numbers were saved with 15 digits; the largest double no longer fitted in a double | Shortest digits that read back as the same number | 0.1+0.2 saved as 0.3 |
| core/0002-pptx-modern-comments | Replies to PowerPoint 365 comments were deleted, all comments got the first author's name, "resolved" was lost | Modern comments become old-style comments on open; replies keep their parent | No reply, wrong author |
| core/0003-pptx-section-slide-ids | Sections pointed at old slide numbers | Sections get the numbers used on save | Same test as sdkjs/0006 |
| core/0004-docx-customxml-and-ruby | All text inside `w:customXml` and phonetic guides (`w:ruby`) was dropped, including whole table rows | customXml tags are removed and the text kept; a guide becomes an EQ field that shows the base text | 7 of 11 pieces of text missing |
| core/0005-docx-symbol-characters | Unicode symbols became other characters; text after a symbol got the symbol font | Only codes F000-F0FF are converted; the run's font is restored | U+2713 saved as U+0713 |
| sdkjs/0001-native-graphics-font-slot | List numbers, note marks and line numbers used the East Asian font | Correct slot values | Times New Roman instead of Arial |
| sdkjs/0002-xlsx-defined-names-and-table-formulas | Two filter names for one sheet; print titles without their prefix; calculated column formulas lost | One filter name; prefix written; formulas kept while they are still valid | Duplicate name, wrong print title name |
| sdkjs/0003-keep-hidden-objects | Hidden shapes were deleted by a save | Kept, not drawn, not clickable | Both hidden shapes gone |
| sdkjs/0004-docx-simple-fields | AUTHOR, FILENAME, TITLE, DOCPROPERTY and others were saved as REF; `=` fields lost their formula | The original instruction is kept until the field changes | 6 of 9 fields changed |
| sdkjs/0005-docx-tracked-paragraph-format | Tracked paragraph formatting was dropped by every save | The tracked change is included in the saved copy | Tracked change gone |
| sdkjs/0006-pptx-sections | Slide sections were deleted by a save | Kept, also after slides are deleted or moved | No sections |
| sdkjs/0007-chart-bar-trendlines | Exponential and polynomial trendlines on bar and column charts were deleted | Kept | Only the linear one left |

Checks lost in the wide test files after a save through the editor:

| File | Unpatched | All patches |
|---|---|---|
| Word (456 checks) | 222 | 212 |
| Excel (229) | 32 | 25 |
| PowerPoint (202) | 90 | 39 |

## Applying and testing

```sh
for r in core sdkjs; do for p in patches/$r/*.patch; do git -C vendor/$r apply "$PWD/$p"; done; done
# build-converter.py does not notice changes in files that these two include, so mark them as changed:
touch vendor/core/OOXML/PPTXFormat/Logic/pri/pptx_format_logic.cpp
touch vendor/core/OOXML/Projects/Linux/DocxFormatLib/docx_format_logic.cpp
python3 Scripts/build-converter.py
Scripts/build-engine.sh
python3 Tests/compat/test_patches.py    # -c and -s test another converter or engine
```

`core/0003` and `sdkjs/0006` must be used together. The other patches do not depend on each other.

These steps were not run on `vendor/` itself. The same patched sources were built in `.build/core-review/`.

## Limits of the patches

- **core/0002, comments:** the file is saved with old-style comments, so links to a shape or text, task data and rich
  text in comments are lost, as before. "Resolved" is stored where SwiftOffice reads it, but PowerPoint does not.
- **core/0004, phonetic guides:** the guide is saved as an EQ field, not as `w:ruby`. The editor shows only the base
  text. Where Windows uses `;` as list separator, Word may not show the field correctly. Each guide costs the editor
  about 3 ms on open: a file with 1,200 guides took 4.1 s.
- **sdkjs/0002, formulas:** a calculated column formula that refers to cells or names outside its table is still dropped.
- **sdkjs/0004, fields:** `PAGE` and `NUMPAGES` simple fields still lose their switches (for example `\* roman`).
- **sdkjs/0007, trendlines:** exponential and polynomial lines on bars are kept but not drawn.

## Known gaps, most important first

Found with the wide test files and not fixed. Most were only seen as missing in the saved file, not studied further.

1. **Word, content:** pictures linked to a web address disappear; text in some `mc:AlternateContent` blocks and in
   `altChunk` parts is lost, as are links to sub-documents and ActiveX controls.
2. **Word, layout:** optional (soft) hyphens, right-to-left table order (`bidiVisual`), character width and kerning,
   character borders, emphasis marks, emboss/outline/shadow, diagonal cell borders, alignment tabs (`ptab`),
   document grid, distributed alignment.
3. **Word, tracking and structure:** tracked cell insertion, names of tracked moves, content controls around table rows
   and cells (the text stays), formatting inside comments.
4. **Word, settings:** old compatibility options and many document settings, embedded fonts, style aliases.
5. **PowerPoint:** 3-D rotation, bevel and material; custom shows; the wipe transition and transition sounds; ink;
   video trim; embedded fonts; diagonal table borders; tags. Font sizes are rounded to half points.
6. **Excel:** a chart sheet becomes a normal sheet that holds the chart; scenarios, custom views, ignored errors,
   phonetic text, printer settings and comments on names are lost. Several conditional formats, including data bars,
   are written only in the Excel 2010 extension, which other programs may ignore.
