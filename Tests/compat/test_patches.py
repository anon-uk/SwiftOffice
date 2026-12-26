"""One test per patch in patches/. Each builds its own file, opens it in the engine, saves it and checks the result.
usage: test_patches.py [-c qo-convert] [-s sdkjs-deploy-dir] [-k] [patch-name-part ...]
Defaults are the built app parts. Needs .build/release/qo-probe. -k keeps the files and prints where they are."""
import os, re, shutil, subprocess, sys, tempfile, zipfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pkg import *
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CONVERT, SDK, TMP = ROOT + "/.build/converter/qo-convert", ROOT + "/vendor/sdkjs/deploy/sdkjs", ""
W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
S = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
P = "http://schemas.openxmlformats.org/presentationml/2006/main"
WM, SM, PM = "wordprocessingml.", "spreadsheetml.", "presentationml."
TESTS = []


def test(patch):
    def add(f): TESTS.append((patch, f)); return f
    return add


class Result:
    """The saved package, and what the script printed."""
    def __init__(self, path, script="'opened'"):
        js, out = TMP + "/script.js", TMP + "/out"
        with open(js, "w") as f: f.write(script)
        env = dict(os.environ, QO_CONVERT=CONVERT, QO_SDK=SDK, QO_FONTS=ROOT + "/Sources/SwiftOffice/Resources/Fonts", QO_OUT=out, QO_EVAL=js)
        os.makedirs(out, exist_ok=True)
        self.path = out + "/saved-" + os.path.basename(path)
        if os.path.exists(self.path): os.remove(self.path)
        r = subprocess.run([ROOT + "/.build/release/qo-probe", path], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=100)
        self.log = r.stdout.decode("utf-8", "replace")
        assert os.path.exists(self.path), "nothing was saved:\n" + self.log[-1500:]
        self.zip = zipfile.ZipFile(self.path)
        m = re.search(r"  eval: (.*)", self.log); self.value = m.group(1) if m else ""
        for n in self.zip.namelist():
            if n.endswith((".xml", ".rels")):
                import xml.dom.minidom as d
                d.parseString(self.zip.read(n))   # every part must be well formed

    def part(self, name): return self.zip.read(name).decode()
    def all(self, pattern): return "".join(self.part(n) for n in sorted(self.zip.namelist()) if re.search(pattern, n))


def eq(got, want, what): assert got == want, f"{what}: got {got!r}, wanted {want!r}"


# ---- small packages -------------------------------------------------------------------------------------------------
def docx(name, body, styles="", numbering=""):
    path = f"{TMP}/{name}.docx"
    ns = f'xmlns:w="{W}" xmlns:r="{OD}"'
    write(path, {"/word/document.xml": WM + "document.main", "/word/styles.xml": WM + "styles", "/word/numbering.xml": WM + "numbering"}, {
        "_rels/.rels": rels([("rId1", "officeDocument", "word/document.xml")]),
        "word/_rels/document.xml.rels": rels([("rId1", "styles", "styles.xml"), ("rId2", "numbering", "numbering.xml")]),
        "word/document.xml": HDR + f'<w:document {ns}><w:body>{body}<w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr></w:body></w:document>',
        "word/styles.xml": HDR + f'<w:styles {ns}>{styles}<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>',
        "word/numbering.xml": HDR + f'<w:numbering {ns}>{numbering}</w:numbering>'})
    return path


def xlsx(name, sheet, workbook="", rel=(), types={}, parts={}, after=""):
    path = f"{TMP}/{name}.xlsx"
    t = {"/xl/workbook.xml": SM + "sheet.main", "/xl/worksheets/sheet1.xml": SM + "worksheet"}; t.update(types)
    d = {"_rels/.rels": rels([("rId1", "officeDocument", "xl/workbook.xml")]),
         "xl/_rels/workbook.xml.rels": rels([("rId1", "worksheet", "worksheets/sheet1.xml")]),
         "xl/worksheets/_rels/sheet1.xml.rels": rels(rel),
         "xl/workbook.xml": HDR + f'<workbook xmlns="{S}" xmlns:r="{OD}"><sheets><sheet name="One" sheetId="1" r:id="rId1"/></sheets>{workbook}</workbook>',
         "xl/worksheets/sheet1.xml": HDR + f'<worksheet xmlns="{S}" xmlns:r="{OD}"><sheetData>{sheet}</sheetData>{after}</worksheet>'}
    d.update(parts); write(path, t, d); return path


def sp(i, name, text, extra="", pr=""):
    return (f'<p:sp><p:nvSpPr><p:cNvPr id="{i}" name="{name}"{extra}/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="900000" y="{i * 700000}"/><a:ext cx="3000000" cy="600000"/></a:xfrm>'
            f'<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>{pr}</p:spPr><p:txBody><a:bodyPr/><a:p><a:r><a:t>{text}</a:t></a:r></a:p></p:txBody></p:sp>')


def pptx(name, slides, ids=None, ext="", rel=(), types={}, parts={}, sliderel=()):
    """slides: shape XML per slide."""
    path = f"{TMP}/{name}.pptx"
    ns = f'xmlns:a="{A}" xmlns:p="{P}" xmlns:r="{OD}"'
    tree = lambda x: f'<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>{x}</p:spTree></p:cSld>'
    ids = ids or [256 + i for i in range(len(slides))]
    t = {"/ppt/presentation.xml": PM + "presentation.main", "/ppt/slideMasters/slideMaster1.xml": PM + "slideMaster", "/ppt/slideLayouts/slideLayout1.xml": PM + "slideLayout", "/ppt/theme/theme1.xml": "theme"}
    d = {"_rels/.rels": rels([("rId1", "officeDocument", "ppt/presentation.xml")]), "ppt/theme/theme1.xml": THEME,
         "ppt/_rels/presentation.xml.rels": rels([("rIdM", "slideMaster", "slideMasters/slideMaster1.xml")] + [(f"rId{i + 1}", "slide", f"slides/slide{i + 1}.xml") for i in range(len(slides))] + list(rel)),
         "ppt/presentation.xml": HDR + f'<p:presentation {ns}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rIdM"/></p:sldMasterIdLst><p:sldIdLst>' + "".join(f'<p:sldId id="{n}" r:id="rId{i + 1}"/>' for i, n in enumerate(ids)) + f'</p:sldIdLst><p:sldSz cx="9144000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/>{ext}</p:presentation>',
         "ppt/slideMasters/slideMaster1.xml": HDR + f'<p:sldMaster {ns}>{tree("")}<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>',
         "ppt/slideMasters/_rels/slideMaster1.xml.rels": rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "theme", "../theme/theme1.xml")]),
         "ppt/slideLayouts/slideLayout1.xml": HDR + f'<p:sldLayout {ns} type="blank">{tree("")}</p:sldLayout>', "ppt/slideLayouts/_rels/slideLayout1.xml.rels": rels([("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")])}
    for i, x in enumerate(slides, 1):
        t[f"/ppt/slides/slide{i}.xml"] = PM + "slide"; d[f"ppt/slides/slide{i}.xml"] = HDR + f"<p:sld {ns}>{tree(x)}</p:sld>"
        d[f"ppt/slides/_rels/slide{i}.xml.rels"] = rels([("rIdL", "slideLayout", "../slideLayouts/slideLayout1.xml")] + (list(sliderel) if i == 1 else []))
    t.update(types); d.update(parts); write(path, t, d); return path


T = lambda s: f'<w:r><w:t xml:space="preserve">{s}</w:t></w:r>'

# ---- tests ----------------------------------------------------------------------------------------------------------
@test("core/0001-xlsx-number-precision")
def number_precision():
    want = ["0.30000000000000004", "1.7976931348623157E308", "5E-324", "0.1", "123456789.12345679", "-2.5", "42", "1E21"]
    r = Result(xlsx("numbers", '<row r="1">' + "".join(f'<c r="{c}1"><v>{v}</v></c>' for c, v in zip("ABCDEFGH", want)) + "</row>"))
    eq([float(v) for v in re.findall(r"<v>([^<]*)</v>", r.part("xl/worksheets/sheet1.xml"))], [float(v) for v in want], "cell values")


@test("core/0002-pptx-modern-comments")
def modern_comments():
    g = lambda c: "{%s-2222-3333-4444-555555555555}" % (c * 8)
    P188 = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"; MS = "http://schemas.microsoft.com/office/2018/10/relationships/"
    body = lambda s: f"<p188:txBody><a:bodyPr/><a:p><a:r><a:t>{s}</a:t></a:r></a:p></p188:txBody>"
    cm = HDR + (f'<p188:cmLst xmlns:p188="{P188}" xmlns:a="{A}"><p188:cm id="{g("9")}" authorId="{g("2")}" created="2024-01-02T03:04:05.006" status="resolved"><p188:replyLst>'
                f'<p188:reply id="{g("8")}" authorId="{g("1")}" created="2024-01-02T03:05:05.006">{body("The reply")}</p188:reply></p188:replyLst>{body("The question")}</p188:cm></p188:cmLst>')
    au = HDR + f'<p188:authorLst xmlns:p188="{P188}">' + "".join(f'<p188:author id="{g(i)}" name="{n}" initials="{n[0]}" userId="{n}" providerId="None"/>' for i, n in (("1", "Ann"), ("2", "Bob"))) + "</p188:authorLst>"
    r = Result(pptx("comments", [sp(2, "a", "a")], rel=[("rIdA", MS + "authors", "authors.xml")], sliderel=[("rIdC", MS + "comments", "../comments/modernComment_100_0.xml")],
                    types={"/ppt/authors.xml": "application/vnd.ms-powerpoint.authors+xml", "/ppt/comments/modernComment_100_0.xml": "application/vnd.ms-powerpoint.comments+xml"},
                    parts={"ppt/authors.xml": au, "ppt/comments/modernComment_100_0.xml": cm}),
               "JSON.stringify(__qoApi.WordControl.m_oLogicDocument.Slides[0].slideComments.comments.map(function(c){var d=c.Data;return [d.m_sUserName,d.m_sText.trim(),d.m_bSolved,d.m_aReplies.map(function(q){return [q.m_sUserName,q.m_sText.trim()];})];}))")
    eq(r.value, '[["Bob","The question",true,[["Ann","The reply"]]]]', "comments in the editor")
    names = dict(re.findall(r'<p:cmAuthor id="(\d+)" name="([^"]*)"', r.part("ppt/commentAuthors.xml")))
    x = r.all(r"ppt/comments/[^/]*\.xml$")
    eq([(names[a], t.strip()) for a, t in re.findall(r'<p:cm authorId="(\d+)".*?<p:text>([^<]*)', x)], [("Bob", "The question"), ("Ann", "The reply")], "comments in the file")
    parent = re.search(r'<p15:parentCm authorId="(\d+)" idx="(\d+)"', x); assert parent and names[parent.group(1)] == "Bob", "the reply lost its parent"


@test("core/0004-docx-customxml-and-ruby")
def customxml_and_ruby():
    cx = lambda e, x: f'<w:customXml w:uri="urn:a&gt;b" w:element="{e}"><w:customXmlPr><w:attr w:name="k" w:val="v"/></w:customXmlPr>{x}</w:customXml>'
    cell = lambda s: f'<w:tc><w:tcPr><w:tcW w:w="2000" w:type="dxa"/></w:tcPr><w:p>{T(s)}</w:p></w:tc>'
    ruby = ('<w:ruby><w:rubyPr><w:rubyAlign w:val="center"/><w:hps w:val="10"/><w:hpsRaise w:val="18"/><w:hpsBaseText w:val="21"/><w:lid w:val="ja-JP"/></w:rubyPr>'
            '<w:rt><w:r><w:rPr><w:sz w:val="10"/></w:rPr><w:t>top(1)&amp;</w:t></w:r></w:rt><w:rubyBase>' + T("base") + "</w:rubyBase></w:ruby>")
    body = (cx("block", "<w:p>" + T("block") + "</w:p>") + "<w:p>" + T("a ") + cx("inline", T("inline")) + cx("empty", "") + "</w:p>"
            + "<w:tbl><w:tblPr/><w:tblGrid><w:gridCol w:w=\"2000\"/><w:gridCol w:w=\"2000\"/></w:tblGrid>" + cx("row", "<w:tr>" + cx("cell", cell("cell1")) + cell("cell2") + "</w:tr>") + "</w:tbl>"
            + f"<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>before</w:t>{ruby}<w:t>after</w:t></w:r></w:p><w:p><w:r><w:rPr><w:i/></w:rPr>{ruby}{ruby}</w:r>{T('end')}</w:p>")
    r = Result(docx("text", body), "__qoApi.WordControl.m_oLogicDocument.Content.map(function(e){var p=e.GetText?e.GetText():'';return (p||'').replace(/\\s+/g,' ').trim();}).join('|')")
    x = r.part("word/document.xml")
    eq([t for t in re.findall(r"<w:t(?: [^>]*)?>([^<]*)", x) if t.strip()], ["block", "a ", "inline", "cell1", "cell2", "before", "base", "after", "base", "base", "end"], "text in the saved file")
    eq("".join(re.findall(r"<w:instrText[^>]*>([^<]*)", x)), " EQ \\* jc0 \\* hps10 \\o\\ac(\\s\\up 9(top\\(1\\)&amp;),base)" * 3, "phonetic guides")
    run = re.search(r"<w:r>(?:(?!</w:r>).)*>after<", x).group(0); assert "<w:b" in run, "the text after the guide lost its formatting: " + run


@test("core/0005-docx-symbol-characters")
def symbol_characters():
    f = '<w:rPr><w:rFonts w:ascii="Georgia" w:hAnsi="Georgia"/></w:rPr>'
    r = Result(docx("symbols", f'<w:p><w:r>{f}<w:sym w:font="Wingdings" w:char="F0FC"/><w:t>after</w:t></w:r><w:r><w:sym w:font="Segoe UI Symbol" w:char="2713"/><w:t>plain</w:t></w:r></w:p>'))
    runs = [(re.search(r'w:ascii="([^"]*)"', b), re.search(r"<w:t(?: [^>]*)?>([^<]*)", b)) for b in re.findall(r"<w:r>(.*?)</w:r>", r.part("word/document.xml"))]
    eq([(a.group(1) if a else "", t.group(1)) for a, t in runs if t], [("Wingdings", "\u00fc"), ("Georgia", "after"), ("Segoe UI Symbol", "\u2713"), ("", "plain")], "font and text of each run")


@test("sdkjs/0001-native-graphics-font-slot")
def list_number_font():
    num = '<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/><w:lvlJc w:val="left"/></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
    sty = '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:eastAsia="Times New Roman" w:cs="Courier New"/></w:rPr></w:rPrDefault></w:docDefaults>'
    r = Result(docx("listfont", '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr></w:p>', sty, num),
               "(function(){var f=[],G=AscCommon.CNativeGraphics.prototype,o=G.SetFont;G.SetFont=function(x){f.push(x.FontFamily.Name);return o.apply(this,arguments);};__qoPage(0);G.SetFont=o;return JSON.stringify(f.filter(function(x,i){return f.indexOf(x)===i;}));})()")
    eq(r.value, '["Arial"]', "fonts used to draw a list number")


@test("sdkjs/0002-xlsx-defined-names-and-table-formulas")
def names_and_table_formulas():
    c = lambda ref, v: f'<c r="{ref}" t="str"><v>{v}</v></c>' if isinstance(v, str) else f'<c r="{ref}"><v>{v}</v></c>'
    rows = f'<row r="1">{c("A1", "Qty")}{c("B1", "Twice")}</row><row r="2">{c("A2", 3)}<c r="B2"><f>Tbl[[#This Row],[Qty]]*2</f><v>6</v></c></row><row r="5">{c("A5", "h")}</row><row r="6">{c("A6", 1)}</row>'
    r = Result(xlsx("names", rows, '<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">One!$A$5:$A$6</definedName><definedName name="_xlnm.Print_Titles" localSheetId="0">One!$1:$1</definedName></definedNames>',
                    [("rId1", "table", "../tables/table1.xml")], {"/xl/tables/table1.xml": SM + "table"},
                    {"xl/tables/table1.xml": HDR + f'<table xmlns="{S}" id="1" name="Tbl" displayName="Tbl" ref="A1:B2" totalsRowShown="0"><tableColumns count="2"><tableColumn id="1" name="Qty"/><tableColumn id="2" name="Twice"><calculatedColumnFormula>Tbl[[#This Row],[Qty]]*2</calculatedColumnFormula></tableColumn></tableColumns></table>'},
                    '<autoFilter ref="A5:A6"/><tableParts count="1"><tablePart r:id="rId1"/></tableParts>'))
    names = re.findall(r'<definedName [^>]*?name="([^"]*)"', r.part("xl/workbook.xml"))
    eq(sorted(names), ["_xlnm.Print_Titles", "_xlnm._FilterDatabase"], "defined names")
    eq(re.findall(r"<calculatedColumnFormula>([^<]*)", r.all(r"xl/tables/")), ["Tbl[[#This Row],[Qty]]*2"], "calculated column formula")


@test("sdkjs/0003-keep-hidden-objects")
def hidden_objects():
    group = '<p:grpSp><p:nvGrpSpPr><p:cNvPr id="4" name="group"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="5000000" cy="5000000"/><a:chOff x="0" y="0"/><a:chExt cx="5000000" cy="5000000"/></a:xfrm></p:grpSpPr>' + sp(5, "inGroup", "HIDDENB", ' hidden="1"') + sp(6, "seen", "SEENB") + "</p:grpSp>"
    r = Result(pptx("hidden", [sp(2, "top", "HIDDENA", ' hidden="1"') + sp(3, "plain", "SEENA") + group]))
    x = r.part("ppt/slides/slide1.xml")
    eq([w for w in ("HIDDENA", "SEENA", "HIDDENB", "SEENB") if w in x], ["HIDDENA", "SEENA", "HIDDENB", "SEENB"], "shapes in the saved slide")
    eq(len(re.findall(r'<p:cNvPr [^>]*hidden="(?:1|true)"', x)), 2, "shapes still marked hidden")


FIELDS = ["AUTHOR", "FILENAME \\p", "TITLE \\* Upper", "DOCPROPERTY Company", "=1+2", "SEQ Figure \\* ARABIC", 'STYLEREF "Heading 1"', "REF bk1 \\h", "CREATEDATE \\@ \"d MMM\""]


@test("sdkjs/0004-docx-simple-fields")
def simple_fields():
    q = lambda s: s.replace('"', "&quot;")
    r = Result(docx("fields", "".join(f'<w:p><w:fldSimple w:instr=" {q(f)} ">{T("result%d" % i)}</w:fldSimple></w:p>' for i, f in enumerate(FIELDS))))
    x = r.part("word/document.xml")
    eq([i.replace("&quot;", '"').strip() for i in re.findall(r'<w:fldSimple w:instr="([^"]*)"', x)], FIELDS, "field instructions")
    eq(re.findall(r"result\d", x), ["result%d" % i for i in range(len(FIELDS))], "field results")


@test("sdkjs/0005-docx-tracked-paragraph-format")
def tracked_paragraph_format():
    r = Result(docx("pprchange", '<w:p><w:pPr><w:jc w:val="center"/><w:pPrChange w:id="1" w:author="Ann" w:date="2024-01-02T03:04:05Z"><w:pPr><w:jc w:val="right"/></w:pPr></w:pPrChange></w:pPr>' + T("x") + "</w:p>"))
    x = r.part("word/document.xml"); m = re.search(r"<w:pPrChange ([^>]*)>(.*?)</w:pPrChange>", x)
    assert m, "the tracked change is gone"
    assert 'w:author="Ann"' in m.group(1) and '<w:jc w:val="right"' in m.group(2), "the tracked change was altered: " + m.group(0)


@test("core/0003-pptx-sections + sdkjs/0006-pptx-sections")
def sections():
    ids = [300, 256, 299, 310]; g = lambda i: "{%d1111111-2222-3333-4444-555555555555}" % i
    lst = lambda *sec: "".join(f'<p14:section name="{n}" id="{g(i)}"><p14:sldIdLst>' + "".join(f'<p14:sldId id="{s}"/>' for s in sl) + "</p14:sldIdLst></p14:section>" for i, (n, sl) in enumerate(sec, 1))
    ext = '<p:extLst><p:ext uri="{521415D9-36F7-43E2-AB2F-B90AF26B5E84}"><p14:sectionLst xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main">%s</p14:sectionLst></p:ext></p:extLst>'
    src = pptx("sections", [sp(2, "s", f"slide{i}") for i in range(4)], ids, ext % lst(("Intro", [300, 256]), ("Empty", []), ("End &amp; more", [299, 310])))

    def read(r):
        x = r.part("ppt/presentation.xml"); order = re.findall(r'<p:sldId id="(\d+)"', x)
        return [(n, i, [order.index(s) for s in re.findall(r'<p14:sldId id="(\d+)"', b)]) for n, i, b in re.findall(r'<p14:section name="([^"]*)" id="([^"]*)">(.*?)</p14:section>', x)]
    eq(read(Result(src)), [("Intro", g(1), [0, 1]), ("Empty", g(2), []), ("End &amp; more", g(3), [2, 3])], "sections")
    # Delete the first slide: the ids must follow the slides that are left.
    d = "var d=__qoApi.WordControl.m_oLogicDocument;"
    eq(read(Result(src, d + "d.StartAction(0);d.removeSlide(0);d.Recalculate();d.FinalizeAction();d.Slides.length")), [("Intro", g(1), [0]), ("Empty", g(2), []), ("End &amp; more", g(3), [1, 2])], "sections after deleting slide 1")
    # Move the last slide to the front: it joins the first section, and sections stay ranges.
    eq(read(Result(src, d + "d.StartAction(0);var s=d.Slides[3];d.removeSlide(3);d.insertSlide(0,s);d.Recalculate();d.FinalizeAction();d.Slides.length")), [("Intro", g(1), [0, 1, 2]), ("Empty", g(2), []), ("End &amp; more", g(3), [3])], "sections after moving a slide")


def barchart(name):
    """A column chart with one trendline of each kind."""
    C = "http://schemas.openxmlformats.org/drawingml/2006/chart"; X = "http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"
    kinds = (("exp", ""), ("poly", '<c:order val="3"/>'), ("linear", ""))
    tl = lambda k, extra: f'<c:trendline><c:name>TL {k}</c:name><c:spPr><a:ln w="19050"><a:solidFill><a:srgbClr val="FF0000"/></a:solidFill></a:ln></c:spPr><c:trendlineType val="{k}"/>{extra}<c:dispRSqr val="1"/><c:dispEq val="1"/></c:trendline>'
    val = [3, 5, 4, 9, 14]
    ser = (f'<c:ser><c:idx val="0"/><c:order val="0"/><c:invertIfNegative val="0"/>' + "".join(tl(k, x) for k, x in kinds) +
           f'<c:val><c:numRef><c:f>One!$A$1:$A$5</c:f><c:numCache><c:formatCode>General</c:formatCode><c:ptCount val="5"/>' + "".join(f'<c:pt idx="{i}"><c:v>{v}</c:v></c:pt>' for i, v in enumerate(val)) + '</c:numCache></c:numRef></c:val></c:ser>')
    ax = lambda t, i, o, p: f'<c:{t}><c:axId val="{i}"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="{p}"/><c:crossAx val="{o}"/></c:{t}>'
    chart = HDR + f'<c:chartSpace xmlns:c="{C}" xmlns:a="{A}" xmlns:r="{OD}"><c:chart><c:autoTitleDeleted val="1"/><c:plotArea><c:layout/><c:barChart><c:barDir val="col"/><c:grouping val="clustered"/><c:varyColors val="0"/>{ser}<c:gapWidth val="100"/><c:axId val="1"/><c:axId val="2"/></c:barChart>{ax("catAx", 1, 2, "b")}{ax("valAx", 2, 1, "l")}</c:plotArea><c:plotVisOnly val="1"/></c:chart></c:chartSpace>'
    mark = lambda n, c, r: f"<xdr:{n}><xdr:col>{c}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>{r}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:{n}>"
    drawing = HDR + f'<xdr:wsDr xmlns:xdr="{X}" xmlns:a="{A}"><xdr:twoCellAnchor>{mark("from", 1, 1)}{mark("to", 9, 20)}<xdr:graphicFrame macro=""><xdr:nvGraphicFramePr><xdr:cNvPr id="2" name="Chart 1"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr><xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm><a:graphic><a:graphicData uri="{C}"><c:chart xmlns:c="{C}" xmlns:r="{OD}" r:id="rId1"/></a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>'
    return xlsx(name, "".join(f'<row r="{i}"><c r="A{i}"><v>{v}</v></c></row>' for i, v in enumerate(val, 1)), rel=[("rId1", "drawing", "../drawings/drawing1.xml")], after='<drawing r:id="rId1"/>',
                types={"/xl/drawings/drawing1.xml": "drawing", "/xl/charts/chart1.xml": "drawingml.chart"},
                parts={"xl/drawings/drawing1.xml": drawing, "xl/drawings/_rels/drawing1.xml.rels": rels([("rId1", "chart", "../charts/chart1.xml")]), "xl/charts/chart1.xml": chart})


@test("sdkjs/0007-chart-bar-trendlines")
def bar_trendlines():
    x = Result(barchart("barchart")).all(r"xl/charts/chart[^/]*\.xml$")
    eq(sorted(re.findall(r'<c:trendlineType val="(\w+)"', x)), ["exp", "linear", "poly"], "trendlines")
    eq(sorted(re.findall(r"<c:name>(TL \w+)<", x)), ["TL exp", "TL linear", "TL poly"], "trendline names")


@test("sdkjs/0008-docx-border-styles")
def border_styles():
    kinds = ["dashed", "dotted", "double", "dotDash", "triple", "wave", "single"]
    body = "".join(f'<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="5000"/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w="5000" w:type="dxa"/><w:tcBorders><w:top w:val="{k}" w:sz="12" w:space="0" w:color="112233"/></w:tcBorders></w:tcPr><w:p><w:r><w:t>{k}</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p/>' for k in kinds)
    body += '<w:p><w:pPr><w:pBdr><w:bottom w:val="dashed" w:sz="8" w:space="1" w:color="445566"/></w:pBdr></w:pPr><w:r><w:t>paragraph</w:t></w:r></w:p>'
    x = Result(docx("borders", body)).part("word/document.xml")
    eq([k for k in kinds if re.search(rf'<w:top [^>]*w:val="{k}"', x)], kinds, "cell borders")
    eq(bool(re.search(r'<w:bottom [^>]*w:val="dashed"', x)), True, "paragraph border")


@test("core/0006-docx-text-styles + sdkjs/0009-docx-text-styles")
def text_styles():
    kinds = ["single", "words", "double", "thick", "dotted", "dash", "dotDash", "dotDotDash", "wave", "wavyDouble", "dashLong", "wavyHeavy"]
    run = lambda p: f'<w:p><w:r><w:rPr>{p}</w:rPr><w:t>text</w:t></w:r></w:p>'
    rest = ['<w:w w:val="150"/>', '<w:kern w:val="28"/>', '<w:em w:val="dot"/>', "<w:outline/>", "<w:emboss/>", "<w:imprint/>", "<w:shadow/>"]
    d = Result(docx("styles.docx", "".join(run(f'<w:u w:val="{k}" w:color="C00000"/>') for k in kinds) + "".join(map(run, rest)))).part("word/document.xml")
    eq([(re.search('w:val="([^"]*)"', u)[1], re.search('w:color="([^"]*)"', u)[1][-6:].upper()) for u in re.findall("<w:u [^>]*>", d)], [(k, "C00000") for k in kinds], "underlines")
    for r in rest: assert re.search(r.replace("/>", " ?/?>").replace(" w:val", " w:val"), d), r + " was lost"


@test("sdkjs/0010-3d-shapes-and-calculated-fields")
def three_d():
    three = '<a:scene3d><a:camera prst="isometricLeftDown"/><a:lightRig rig="threePt" dir="t"/></a:scene3d><a:sp3d extrusionH="381000" contourW="12700" prstMaterial="metal"><a:bevelT w="101600" h="50800" prst="angle"/><a:extrusionClr><a:srgbClr val="C00000"/></a:extrusionClr></a:sp3d>'
    sp = f'<p:sp><p:nvSpPr><p:cNvPr id="9" name="Solid"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="900000" y="900000"/><a:ext cx="1800000" cy="1200000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="4472C4"/></a:solidFill>{three}</p:spPr></p:sp>'
    x = Result(pptx("solid", [sp])).part("ppt/slides/slide1.xml")
    for want in ['prst="isometricLeftDown"', 'extrusionH="381000"', 'contourW="12700"', 'prstMaterial="metal"', 'w="101600"', 'prst="angle"', "C00000"]: assert want in x, want + " was lost"


if __name__ == "__main__":
    a = sys.argv[1:]; keep = "-k" in a; a = [x for x in a if x != "-k"]
    while a and a[0] in ("-c", "-s"):
        if a[0] == "-c": CONVERT = os.path.abspath(a[1])
        else: SDK = os.path.abspath(a[1])
        a = a[2:]
    TMP = tempfile.mkdtemp(prefix="so-compat-"); bad = 0; ran = 0
    for patch, f in TESTS:
        if a and not any(x in patch for x in a): continue
        ran += 1
        try: f(); print("ok    ", patch, flush=True)
        except Exception as e: bad += 1; print("FAILED", patch, "|", f"{type(e).__name__ + ': ' if not isinstance(e, AssertionError) else ''}{str(e)[:700]}", flush=True)
    print(f"{ran - bad} of {ran} passed" + (f"; files in {TMP}" if keep else ""))
    if not keep: shutil.rmtree(TMP, ignore_errors=True)
    sys.exit(1 if bad or not ran else 0)
