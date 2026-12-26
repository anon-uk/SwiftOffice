# SwiftOffice

SwiftOffice opens, edits and saves Word, Excel and PowerPoint files on the Mac.

It is **based on ONLYOFFICE** ([core](https://github.com/ONLYOFFICE/core) and [sdkjs](https://github.com/ONLYOFFICE/sdkjs)), whose original developer is **Ascensio System SIA**.
This is a **modified version**, first modified on 2026-12-25. Ascensio System SIA does not make, support or endorse it. The changes to their code are the patch files in `patches/`, each with its date.
The engine scripts in the app also have their comments removed to save memory; `Scripts/strip-js.py` does that.

SwiftOffice is free software under the **GNU Affero General Public License, version 3**, and comes with **no warranty**. You may use, study, change and share it under that licence. Whoever gives you the app must also give you, or offer you, its complete source code.

Also included: Boost (Boost Software License), the Carlito and Caladea fonts (SIL Open Font License), and the libraries listed in the two "third-party" files in `Contents/Resources/Licenses`.

SwiftOffice does not distribute Microsoft Office fonts. It can use fonts from a locally installed copy of Office when that setting is enabled, and offers only genuinely available font families. Existing documents retain their requested font names; missing fonts are rendered using aliases (including the bundled, openly licensed Carlito and Caladea), which may differ in appearance and some layout metrics.

SwiftOffice is not connected with Microsoft. Word, Excel and PowerPoint are Microsoft's trademarks.
