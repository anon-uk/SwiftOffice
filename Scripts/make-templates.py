"""Write the blank Word, Excel and PowerPoint files that new documents start from."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ooxml import *
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
COLORS = ["2F6FDE", "E0653A", "2E9E6B", "E2A72E", "7E5BC2", "1FA3B5"]
THEME = theme("Calibri", "Calibri", COLORS)

# ---- Word ----
# Mode 15 is Word 2013 and later. Without it Word opens the file in Compatibility Mode.
SETTINGS = X + f'<w:settings xmlns:w="{W}"><w:defaultTabStop w:val="720"/><w:compat><w:compatSetting w:name="compatibilityMode" w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>'
DEFAULT = 'w:default="1" '
def style(i, name, ppr="", rpr="", based="Normal", nxt="Normal", pri=9, default=False):
    return (f'<w:style w:type="paragraph" {DEFAULT if default else ""}w:styleId="{i}"><w:name w:val="{name}"/>' + ("" if default else f'<w:basedOn w:val="{based}"/><w:next w:val="{nxt}"/>')
            + f'<w:uiPriority w:val="{pri}"/><w:qFormat/><w:pPr>{ppr}</w:pPr><w:rPr>{rpr}</w:rPr></w:style>')
def head(n, size, before): return style(f"Heading{n}", f"heading {n}", f'<w:keepNext/><w:keepLines/><w:spacing w:before="{before}" w:after="80"/><w:outlineLvl w:val="{n-1}"/>', f'<w:b/><w:color w:val="24425C"/><w:sz w:val="{size}"/><w:szCs w:val="{size}"/>')
styles = X + f'<w:styles xmlns:w="{W}"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="en-US"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
styles += style("Normal", "Normal", pri=0, default=True) + style("NoSpacing", "No Spacing", '<w:spacing w:after="0" w:line="240" w:lineRule="auto"/>', nxt="NoSpacing", pri=1)
styles += head(1, 34, 360) + head(2, 28, 240) + head(3, 24, 200)
styles += style("Title", "Title", '<w:spacing w:after="80" w:line="240" w:lineRule="auto"/><w:contextualSpacing/>', '<w:color w:val="24425C"/><w:sz w:val="56"/><w:szCs w:val="56"/>', pri=10)
styles += style("Subtitle", "Subtitle", "", '<w:color w:val="5B6B7B"/><w:sz w:val="28"/><w:szCs w:val="28"/>', pri=11)
styles += style("Quote", "Quote", '<w:spacing w:before="160"/><w:ind w:left="720" w:right="720"/>', '<w:i/><w:color w:val="404040"/>', pri=29) + style("ListParagraph", "List Paragraph", '<w:ind w:left="720"/><w:contextualSpacing/>', nxt="ListParagraph", pri=34)
styles += '<w:style w:type="table" w:default="1" w:styleId="TableNormal"><w:name w:val="Normal Table"/><w:uiPriority w:val="99"/><w:tblPr><w:tblInd w:w="0" w:type="dxa"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/><w:left w:w="108" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style></w:styles>'
doc = X + f'<w:document xmlns:w="{W}" xmlns:r="{R}"><w:body><w:p/><w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body></w:document>'
pack(out, "blank.docx", [("/word/document.xml", "wordprocessingml.document.main"), ("/word/styles.xml", "wordprocessingml.styles"), ("/word/theme/theme1.xml", "theme"), ("/word/settings.xml", "wordprocessingml.settings")], {
    "_rels/.rels": rels([("rId1", "officeDocument", "word/document.xml")]), "word/document.xml": doc, "word/styles.xml": styles, "word/theme/theme1.xml": THEME, "word/settings.xml": SETTINGS,
    "word/_rels/document.xml.rels": rels([("rId1", "styles", "styles.xml"), ("rId2", "theme", "theme/theme1.xml"), ("rId3", "settings", "settings.xml")])})

# ---- Excel ----
sst = X + f'<styleSheet xmlns="{S}"><fonts count="1"><font><sz val="11"/><color theme="1"/><name val="Calibri"/><family val="2"/><scheme val="minor"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'
pack(out, "blank.xlsx", [("/xl/workbook.xml", "spreadsheetml.sheet.main"), ("/xl/worksheets/sheet1.xml", "spreadsheetml.worksheet"), ("/xl/styles.xml", "spreadsheetml.styles"), ("/xl/theme/theme1.xml", "theme")], {
    "_rels/.rels": rels([("rId1", "officeDocument", "xl/workbook.xml")]),
    "xl/workbook.xml": X + f'<workbook xmlns="{S}" xmlns:r="{R}"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>',
    "xl/_rels/workbook.xml.rels": rels([("rId1", "worksheet", "worksheets/sheet1.xml"), ("rId2", "styles", "styles.xml"), ("rId3", "theme", "theme/theme1.xml")]),
    "xl/worksheets/sheet1.xml": X + f'<worksheet xmlns="{S}"><sheetFormatPr defaultRowHeight="15"/><sheetData/></worksheet>', "xl/styles.xml": sst, "xl/theme/theme1.xml": THEME})

# ---- PowerPoint ----
def ph(i, name, kind, box=None, idx=None, prompt="", body=""):
    xf = "" if box is None else '<a:xfrm><a:off x="{}" y="{}"/><a:ext cx="{}" cy="{}"/></a:xfrm>'.format(*(int(v * 12700) for v in box))
    kind = (f' type="{kind}"' if kind else "") + (f' idx="{idx}"' if idx else "")
    text = f'<a:p><a:r><a:rPr lang="en-US"/><a:t>{prompt}</a:t></a:r></a:p>' if prompt else "<a:p><a:endParaRPr lang=\"en-US\"/></a:p>"
    return f'<p:sp><p:nvSpPr><p:cNvPr id="{i}" name="{name}"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph{kind}/></p:nvPr></p:nvSpPr><p:spPr>{xf}</p:spPr><p:txBody>{body or "<a:bodyPr/><a:lstStyle/>"}{text}</p:txBody></p:sp>'
CENTER = lambda anchor, size: f'<a:bodyPr anchor="{anchor}"><a:normAutofit/></a:bodyPr><a:lstStyle><a:lvl1pPr marL="0" indent="0" algn="ctr"><a:buNone/><a:defRPr sz="{size}"/></a:lvl1pPr></a:lstStyle>'
T, B = "Click to add title", "Click to add text"
layouts = [("Title Slide", "title", ph(2, "Title", "ctrTitle", (120, 88, 720, 188), prompt=T, body=CENTER("b", 6000)) + ph(3, "Subtitle", "subTitle", (120, 284, 720, 130), 1, "Click to add subtitle", CENTER("t", 2400))),
           ("Title and Content", "obj", ph(2, "Title", "title", prompt=T) + ph(3, "Content", "", None, 1, B)),
           ("Two Content", "twoObj", ph(2, "Title", "title", prompt=T) + ph(3, "Content 1", "", (66, 144, 408, 343), 1, B) + ph(4, "Content 2", "", (486, 144, 408, 343), 2, B)),
           ("Title Only", "titleOnly", ph(2, "Title", "title", prompt=T)), ("Blank", "blank", "")]
lv = lambda n, size: f'<a:lvl{n}pPr marL="{228600 + 457200 * (n - 1)}" indent="-228600" algn="l" defTabSz="914400"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:spcBef><a:spcPts val="{1000 if n == 1 else 500}"/></a:spcBef><a:buFont typeface="Arial"/><a:buChar char="&#8226;"/><a:defRPr sz="{size}"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="+mn-lt"/></a:defRPr></a:lvl{n}pPr>'
TX = ('<p:txStyles><p:titleStyle><a:lvl1pPr algn="l" defTabSz="914400"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:buNone/><a:defRPr sz="4400"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="+mj-lt"/></a:defRPr></a:lvl1pPr></p:titleStyle><p:bodyStyle>'
      + "".join(lv(i + 1, s) for i, s in enumerate((2800, 2400, 2000, 1800, 1800))) + '</p:bodyStyle><p:otherStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:otherStyle></p:txStyles>')
MIDDLE = '<a:bodyPr anchor="ctr"><a:normAutofit/></a:bodyPr><a:lstStyle/>'
FLOW = '<a:bodyPr><a:normAutofit/></a:bodyPr><a:lstStyle/>'
master = X + f'<p:sldMaster {NS}><p:cSld><p:bg><p:bgPr>{solid("bg1")}<a:effectLst/></p:bgPr></p:bg><p:spTree>{GRP}{ph(2, "Title", "title", (66, 29, 828, 104), prompt=T, body=MIDDLE)}{ph(3, "Text", "body", (66, 144, 828, 343), 1, B, FLOW)}</p:spTree></p:cSld>{MAP}<p:sldLayoutIdLst>' + "".join(f'<p:sldLayoutId id="{2147483649 + i}" r:id="rId{i + 1}"/>' for i in range(len(layouts))) + f'</p:sldLayoutIdLst>{TX}</p:sldMaster>'
n = len(layouts); parts = {
    "_rels/.rels": rels([("rId1", "officeDocument", "ppt/presentation.xml")]),
    "ppt/presentation.xml": X + f'<p:presentation {NS}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
    "ppt/_rels/presentation.xml.rels": rels([("rId1", "slideMaster", "slideMasters/slideMaster1.xml"), ("rId2", "slide", "slides/slide1.xml"), ("rId3", "theme", "theme/theme1.xml")]),
    "ppt/slideMasters/slideMaster1.xml": master, "ppt/theme/theme1.xml": THEME,
    "ppt/slideMasters/_rels/slideMaster1.xml.rels": rels([(f"rId{i + 1}", "slideLayout", f"../slideLayouts/slideLayout{i + 1}.xml") for i in range(n)] + [(f"rId{n + 1}", "theme", "../theme/theme1.xml")]),
    "ppt/slides/slide1.xml": X + f'<p:sld {NS}><p:cSld><p:spTree>{GRP}{ph(2, "Title 1", "ctrTitle")}{ph(3, "Subtitle 2", "subTitle", idx=1)}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>',
    "ppt/slides/_rels/slide1.xml.rels": rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml")])}
for i, (name, kind, shapes) in enumerate(layouts):
    parts[f"ppt/slideLayouts/slideLayout{i + 1}.xml"] = X + f'<p:sldLayout {NS} type="{kind}" preserve="1"><p:cSld name="{name}"><p:spTree>{GRP}{shapes}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>'
    parts[f"ppt/slideLayouts/_rels/slideLayout{i + 1}.xml.rels"] = rels([("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")])
pack(out, "blank.pptx", [("/ppt/presentation.xml", "presentationml.presentation.main"), ("/ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster"), ("/ppt/theme/theme1.xml", "theme"), ("/ppt/slides/slide1.xml", "presentationml.slide")]
     + [(f"/ppt/slideLayouts/slideLayout{i + 1}.xml", "presentationml.slideLayout") for i in range(n)], parts)
