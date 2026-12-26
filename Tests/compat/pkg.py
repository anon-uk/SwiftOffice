"""Small helpers for hand-written OOXML packages used by the compatibility tests."""
import os, struct, zipfile, zlib
HDR = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
OD = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
MSR = "http://schemas.microsoft.com/office"
OX = "application/vnd.openxmlformats-officedocument."
A = "http://schemas.openxmlformats.org/drawingml/2006/main"
MC = "http://schemas.openxmlformats.org/markup-compatibility/2006"


def png(w=16, h=16):
    rows = \
        b"".join(b"\0" + b"".join(bytes((x * 15 % 256, y * 15 % 256, 160)) for x in range(w)) for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(rows)) + ch(b"IEND", b"")


def rels(items):
    """items: (id, type, target) or (id, type, target, 'External'); short types are officeDocument ones."""
    out = HDR + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    for it in items:
        t = it[1] if it[1].startswith("http") else OD + "/" + it[1]
        mode = ' TargetMode="External"' if len(it) > 3 else ""
        out += f'<Relationship Id="{it[0]}" Type="{t}" Target="{it[2]}"{mode}/>'
    return out + "</Relationships>"


def write(path, types, parts, defaults=()):
    """types: {part name: content type}; short types get the usual prefix and +xml."""
    ct = HDR + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    base = {"rels": "application/vnd.openxmlformats-package.relationships+xml", "xml": "application/xml", "png": "image/png",
            "bin": "application/octet-stream", "vml": OX + "vmlDrawing", "svg": "image/svg+xml"}
    base.update(defaults)
    ct += "".join(f'<Default Extension="{e}" ContentType="{t}"/>' for e, t in base.items())
    ct += "".join(f'<Override PartName="{p}" ContentType="{t if "/" in t else OX + t + "+xml"}"/>' for p, t in types.items()) + "</Types>"
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        for p, d in parts.items(): z.writestr(p, d)


CORE = HDR + '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>TitleX</dc:title><dc:subject>SubjectX</dc:subject><dc:creator>CreatorX</dc:creator><cp:keywords>KeywordsX</cp:keywords><dc:description>DescriptionX</dc:description><cp:lastModifiedBy>ModX</cp:lastModifiedBy><cp:revision>7</cp:revision><dcterms:created xsi:type="dcterms:W3CDTF">2020-01-02T03:04:05Z</dcterms:created><cp:category>CategoryX</cp:category><cp:contentStatus>StatusX</cp:contentStatus></cp:coreProperties>'
APP = HDR + '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Template>Normal.dotm</Template><TotalTime>42</TotalTime><Manager>ManagerX</Manager><Company>CompanyX</Company><HyperlinkBase>http://base.example/</HyperlinkBase><AppVersion>16.0000</AppVersion></Properties>'
CUSTOM = HDR + '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="2" name="CustPropX"><vt:lpwstr>CustValX</vt:lpwstr></property><property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="3" name="CustDateX"><vt:filetime>2021-05-06T07:08:09Z</vt:filetime></property></Properties>'
PROPTYPES = {"/docProps/core.xml": "application/vnd.openxmlformats-package.core-properties+xml", "/docProps/app.xml": "extended-properties", "/docProps/custom.xml": "custom-properties"}
PROPRELS = [("rIdC", "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", "docProps/core.xml"),
            ("rIdA", "extended-properties", "docProps/app.xml"), ("rIdU", "custom-properties", "docProps/custom.xml")]
PROPPARTS = {"docProps/core.xml": CORE, "docProps/app.xml": APP, "docProps/custom.xml": CUSTOM}

THEME = HDR + f'<a:theme xmlns:a="{A}" name="ThemeX"><a:themeElements><a:clrScheme name="ClrX"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="24425C"/></a:dk2><a:lt2><a:srgbClr val="EEF2F6"/></a:lt2>' + "".join(f'<a:accent{i+1}><a:srgbClr val="{c}"/></a:accent{i+1}>' for i, c in enumerate(["1B6CA8", "D9622B", "3C8D5A", "C99A2E", "7A5BA6", "2A9DA5"])) + '<a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme><a:fontScheme name="F"><a:majorFont><a:latin typeface="Georgia"/><a:ea typeface=""/><a:cs typeface=""/><a:font script="Jpan" typeface="JpanX"/></a:majorFont><a:minorFont><a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="S"><a:fillStyleLst>' + '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>' * 3 + '</a:fillStyleLst><a:lnStyleLst>' + '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>' * 3 + '</a:lnStyleLst><a:effectStyleLst>' + '<a:effectStyle><a:effectLst/></a:effectStyle>' * 3 + '</a:effectStyleLst><a:bgFillStyleLst>' + '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>' * 3 + '</a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>'


def mini_xlsx():
    """A small valid workbook, for embedding."""
    import io
    b, s, m = io.BytesIO(), "application/vnd.openxmlformats-officedocument.spreadsheetml.", "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    with zipfile.ZipFile(b, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", HDR + f'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="{s}sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{s}worksheet+xml"/></Types>')
        z.writestr("_rels/.rels", rels([("rId1", "officeDocument", "xl/workbook.xml")]))
        z.writestr("xl/workbook.xml", HDR + f'<workbook xmlns="{m}" xmlns:r="{OD}"><sheets><sheet name="Emb" sheetId="1" r:id="rId1"/></sheets></workbook>')
        z.writestr("xl/_rels/workbook.xml.rels", rels([("rId1", "worksheet", "worksheets/sheet1.xml")]))
        z.writestr("xl/worksheets/sheet1.xml", HDR + f'<worksheet xmlns="{m}"><sheetData><row r="1"><c r="A1"><v>42</v></c></row></sheetData></worksheet>')
    return b.getvalue()
