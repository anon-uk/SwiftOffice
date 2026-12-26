"""Write small Word, Excel and PowerPoint files that exercise common features."""
import os, struct, sys, zlib
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Scripts"))
from ooxml import *
from ooxml import theme as make_theme, pack as pack_into
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
pack = lambda *a: pack_into(out, *a)
THEME = make_theme("Georgia", "Arial", ["1B6CA8","D9622B","3C8D5A","C99A2E","7A5BA6","2A9DA5"])

def png(w=160, h=100):
    rows = b"".join(b"\0" + b"".join(bytes((x * 255 // w, y * 255 // h, 160)) for x in range(w)) for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(rows)) + ch(b"IEND", b"")

# ---- Word ----
def run(t, pr=""): return f'<w:r><w:rPr>{pr}</w:rPr><w:t xml:space="preserve">{t}</w:t></w:r>'
def para(runs, ppr=""): return f"<w:p><w:pPr>{ppr}</w:pPr>{runs}</w:p>"
LOREM = "The quarterly review covers revenue, staffing and the plan for the next two quarters. Each section can be read on its own, and figures are rounded to the nearest thousand. "
cell = lambda t, fill="", b="": f'<w:tc><w:tcPr><w:tcW w:w="3000" w:type="dxa"/>{f"""<w:shd w:val="clear" w:color="auto" w:fill="{fill}"/>""" if fill else ""}</w:tcPr>{para(run(t, b))}</w:tc>'
rows = [("Region", "Revenue", "Change"), ("North", "412,000", "+8%"), ("South", "287,500", "-3%"), ("West", "530,250", "+12%")]
table = '<w:tbl><w:tblPr><w:tblW w:w="9000" w:type="dxa"/><w:tblBorders>' + "".join(f'<w:{s} w:val="single" w:sz="4" w:color="7F8C99"/>' for s in ("top","left","bottom","right","insideH","insideV")) + '</w:tblBorders></w:tblPr><w:tblGrid>' + '<w:gridCol w:w="3000"/>' * 3 + "</w:tblGrid>" + "".join("<w:tr>" + "".join(cell(c, "DCE8F2" if i == 0 else "", "<w:b/>" if i == 0 else "") for c in r) + "</w:tr>" for i, r in enumerate(rows)) + "</w:tbl>"
pic = f'<w:p><w:r><w:drawing><wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"><wp:extent cx="2880000" cy="1800000"/><wp:docPr id="1" name="Pic"/><a:graphic xmlns:a="{A}"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="1" name="Pic"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId4"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="2880000" cy="1800000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>'
body = para(run("Quarterly review"), '<w:pStyle w:val="Heading1"/>') + para(run(LOREM) + run("Bold", "<w:b/>") + run(", ") + run("italic", "<w:i/>") + run(", ") + run("underlined", '<w:u w:val="single"/>') + run(" and ") + run("coloured", '<w:color w:val="C0392B"/>') + run(" text sit on one line. " + LOREM), '<w:jc w:val="both"/>')
body += "".join(para(run(t), '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>') for t in ("Hire two engineers", "Open the west office", "Review supplier costs"))
body += table + para(run("Centred caption", "<w:i/>"), '<w:jc w:val="center"/>') + pic
body += "".join(para(run("Section %d" % i), '<w:pStyle w:val="Heading1"/>') + para(run(LOREM * 4), '<w:jc w:val="both"/>') for i in range(1, 12))
HEADER = para(run("SwiftOffice sample", '<w:sz w:val="18"/>'), '<w:jc w:val="right"/>')
doc = X + f'<w:document xmlns:w="{W}" xmlns:r="{R}"><w:body>{body}<w:sectPr><w:headerReference w:type="default" r:id="rId3"/><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body></w:document>'
styles = X + f'<w:styles xmlns:w="{W}"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="80"/></w:pPr><w:rPr><w:rFonts w:ascii="Georgia" w:hAnsi="Georgia"/><w:b/><w:color w:val="1B6CA8"/><w:sz w:val="36"/></w:rPr></w:style></w:styles>'
num = X + f'<w:numbering xmlns:w="{W}"><w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/><w:lvlJc w:val="left"/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>'
pack("sample.docx", [("/word/document.xml", "wordprocessingml.document.main"), ("/word/styles.xml", "wordprocessingml.styles"), ("/word/numbering.xml", "wordprocessingml.numbering"), ("/word/header1.xml", "wordprocessingml.header")], {
    "_rels/.rels": rels([("rId1", "officeDocument", "word/document.xml")]), "word/document.xml": doc, "word/styles.xml": styles, "word/numbering.xml": num,
    "word/header1.xml": X + f'<w:hdr xmlns:w="{W}">{HEADER}</w:hdr>',
    "word/_rels/document.xml.rels": rels([("rId1", "styles", "styles.xml"), ("rId2", "numbering", "numbering.xml"), ("rId3", "header", "header1.xml"), ("rId4", "image", "media/image1.png")]), "word/media/image1.png": png()})

# ---- Excel ----
esc = lambda t: t.replace("&", "&amp;").replace("<", "&lt;")
def c(ref, v, s=0):
    if isinstance(v, str) and v.startswith("="): return f'<c r="{ref}" s="{s}"><f>{esc(v[1:])}</f></c>'
    if isinstance(v, str): return f'<c r="{ref}" s="{s}" t="inlineStr"><is><t>{esc(v)}</t></is></c>'
    return f'<c r="{ref}" s="{s}"><v>{v}</v></c>'
grid = [f'<row r="1">{c("A1","Item",1)}{c("B1","Qty",1)}{c("C1","Price",1)}{c("D1","Total",1)}{c("E1","Share",1)}{c("F1","Date",1)}</row>']
N = 40
for i in range(2, N + 2):
    grid.append(f'<row r="{i}">{c(f"A{i}", f"Product {i-1}")}{c(f"B{i}", (i*37)%50+1)}{c(f"C{i}", round(4.75+i*1.35,2),2)}{c(f"D{i}", f"=B{i}*C{i}",2)}{c(f"E{i}", f"=D{i}/D${N+2}",3)}{c(f"F{i}", 46000+i*3,4)}</row>')
grid.append(f'<row r="{N+2}">{c(f"A{N+2}","Total",1)}{c(f"B{N+2}",f"=SUM(B2:B{N+1})",1)}{c(f"C{N+2}",f"=AVERAGE(C2:C{N+1})",5)}{c(f"D{N+2}",f"=SUM(D2:D{N+1})",5)}</row>')
OVER = f'=IF(D{N+2}>1000,"Over 1,000","Under")'
grid.append(f'<row r="{N+3}">{c(f"A{N+3}","Largest")}{c(f"B{N+3}",f"=INDEX(A2:A{N+1},MATCH(MAX(D2:D{N+1}),D2:D{N+1},0))")}{c(f"C{N+3}", OVER)}</row>')
sheet = X + f'<worksheet xmlns="{S}"><cols><col min="1" max="1" width="18" customWidth="1"/><col min="2" max="6" width="12" customWidth="1"/></cols><sheetData>{"".join(grid)}</sheetData></worksheet>'
b = "<{0} style='thin'><color rgb='FFB8C4CE'/></{0}>".format
sst = X + f'<styleSheet xmlns="{S}"><numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;$&quot;#,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Arial"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF1F7A4D"/></patternFill></fill></fills><borders count="2"><border/><border>{b("left")}{b("right")}{b("top")}{b("bottom")}</border></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="6"><xf borderId="1" applyBorder="1"/><xf fontId="1" fillId="2" borderId="1" applyFont="1" applyFill="1"/><xf numFmtId="164" borderId="1" applyNumberFormat="1"/><xf numFmtId="10" borderId="1" applyNumberFormat="1"/><xf numFmtId="14" borderId="1" applyNumberFormat="1"/><xf numFmtId="164" fontId="1" fillId="2" borderId="1" applyNumberFormat="1" applyFont="1" applyFill="1"/></cellXfs></styleSheet>'
pack("sample.xlsx", [("/xl/workbook.xml", "spreadsheetml.sheet.main"), ("/xl/worksheets/sheet1.xml", "spreadsheetml.worksheet"), ("/xl/styles.xml", "spreadsheetml.styles")], {
    "_rels/.rels": rels([("rId1", "officeDocument", "xl/workbook.xml")]),
    "xl/workbook.xml": X + f'<workbook xmlns="{S}" xmlns:r="{R}"><sheets><sheet name="Orders" sheetId="1" r:id="rId1"/></sheets></workbook>',
    "xl/_rels/workbook.xml.rels": rels([("rId1", "worksheet", "worksheets/sheet1.xml"), ("rId2", "styles", "styles.xml")]), "xl/worksheets/sheet1.xml": sheet, "xl/styles.xml": sst})

# ---- PowerPoint ----
def sp(i, geom, x, y, w, h, fill, text="", size=1800, rot=0, color="lt1"):
    f = lambda v: int(v * 360000)
    return f'<p:sp><p:nvSpPr><p:cNvPr id="{i}" name="S{i}"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm rot="{rot*60000}"><a:off x="{f(x)}" y="{f(y)}"/><a:ext cx="{f(w)}" cy="{f(h)}"/></a:xfrm><a:prstGeom prst="{geom}"><a:avLst/></a:prstGeom>{fill}</p:spPr><p:txBody><a:bodyPr anchor="ctr"/><a:lstStyle/><a:p><a:pPr algn="ctr"/><a:r><a:rPr lang="en-US" sz="{size}"><a:solidFill><a:schemeClr val="{color}"/></a:solidFill></a:rPr><a:t>{text}</a:t></a:r></a:p></p:txBody></p:sp>'
solid = lambda c: f'<a:solidFill><a:schemeClr val="{c}"/></a:solidFill>'
grad = '<a:gradFill><a:gsLst><a:gs pos="0"><a:schemeClr val="accent1"/></a:gs><a:gs pos="100000"><a:schemeClr val="accent6"/></a:gs></a:gsLst><a:lin ang="2700000" scaled="0"/></a:gradFill>'
line = '<a:ln w="38100"><a:solidFill><a:schemeClr val="dk2"/></a:solidFill></a:ln>'
picture = '<p:pic><p:nvPicPr><p:cNvPr id="9" name="Pic"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="rId2"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x="7920000" y="2520000"/><a:ext cx="3456000" cy="2160000"/></a:xfrm><a:prstGeom prst="roundRect"><a:avLst/></a:prstGeom></p:spPr></p:pic>'
slides = [sp(2, "rect", 0, 0, 33.87, 5, grad, "Product launch", 4400) + sp(3, "ellipse", 2, 7, 6, 6, solid("accent2") + line, "Design") + sp(4, "roundRect", 10, 7, 8, 5, solid("accent3"), "Build &amp; test") + sp(5, "star5", 3, 13.5, 4.5, 4.5, solid("accent4"), rot=15) + sp(6, "rightArrow", 10, 13.5, 8, 3, grad + line, "Ship") + picture,
          sp(2, "rect", 2, 1.5, 29, 3, "<a:noFill/>", "Second slide", 4000, color="dk2") + sp(3, "flowChartDecision", 12, 7, 10, 7, solid("accent5"), "Ready?", 2400)]
slide_xml = lambda s: X + f'<p:sld {NS}><p:cSld><p:spTree>{GRP}{s}</p:spTree></p:cSld></p:sld>'
pack("sample.pptx", [("/ppt/presentation.xml", "presentationml.presentation.main"), ("/ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster"), ("/ppt/slideLayouts/slideLayout1.xml", "presentationml.slideLayout"), ("/ppt/theme/theme1.xml", "theme")] + [(f"/ppt/slides/slide{i+1}.xml", "presentationml.slide") for i in range(2)], {
    "_rels/.rels": rels([("rId1", "officeDocument", "ppt/presentation.xml")]),
    "ppt/presentation.xml": X + f'<p:presentation {NS}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId3"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
    "ppt/_rels/presentation.xml.rels": rels([("rId1", "slideMaster", "slideMasters/slideMaster1.xml"), ("rId2", "slide", "slides/slide1.xml"), ("rId3", "slide", "slides/slide2.xml"), ("rId4", "theme", "theme/theme1.xml")]),
    "ppt/slideMasters/slideMaster1.xml": X + f'<p:sldMaster {NS}><p:cSld><p:bg><p:bgPr>{solid("bg1")}<a:effectLst/></p:bgPr></p:bg><p:spTree>{GRP}</p:spTree></p:cSld>{MAP}<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>',
    "ppt/slideMasters/_rels/slideMaster1.xml.rels": rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "theme", "../theme/theme1.xml")]),
    "ppt/slideLayouts/slideLayout1.xml": X + f'<p:sldLayout {NS} type="blank"><p:cSld name="Blank"><p:spTree>{GRP}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>',
    "ppt/slideLayouts/_rels/slideLayout1.xml.rels": rels([("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")]), "ppt/theme/theme1.xml": THEME,
    "ppt/slides/slide1.xml": slide_xml(slides[0]), "ppt/slides/slide2.xml": slide_xml(slides[1]), "ppt/media/image1.png": png(),
    "ppt/slides/_rels/slide1.xml.rels": rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "image", "../media/image1.png")]),
    "ppt/slides/_rels/slide2.xml.rels": rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml")])})
