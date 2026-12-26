"""Helpers for writing small Office files with the Python standard library."""
import os, zipfile
X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
CT = "http://schemas.openxmlformats.org/package/2006/content-types"
PR = "http://schemas.openxmlformats.org/package/2006/relationships"
R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
A = "http://schemas.openxmlformats.org/drawingml/2006/main"
OX = "application/vnd.openxmlformats-officedocument."

W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
S = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
P = "http://schemas.openxmlformats.org/presentationml/2006/main"
NS = f'xmlns:a="{A}" xmlns:r="{R}" xmlns:p="{P}"'
GRP = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
MAP = '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" ' + " ".join(f'accent{i}="accent{i}"' for i in range(1, 7)) + ' hlink="hlink" folHlink="folHlink"/>'

def rels(items):
    return X + f'<Relationships xmlns="{PR}">' + "".join(
        f'<Relationship Id="{i}" Type="{t if t.startswith("http") else R + "/" + t}" Target="{g}"/>' for i, t, g in items) + "</Relationships>"

def pack(out, name, overrides, parts):
    ct = X + f'<Types xmlns="{CT}"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>'
    ct += "".join(f'<Override PartName="{p}" ContentType="{OX}{t}+xml"/>' for p, t in overrides) + "</Types>"
    with zipfile.ZipFile(os.path.join(out, name), "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        for p, d in parts.items(): z.writestr(p, d)

def theme(major, minor, colors, dk2="24425C", lt2="EEF2F6"):
    return X + f'''<a:theme xmlns:a="{A}" name="T"><a:themeElements><a:clrScheme name="C"><a:dk1><a:srgbClr val="1F2328"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="{dk2}"/></a:dk2><a:lt2><a:srgbClr val="{lt2}"/></a:lt2>{"".join(f'<a:accent{i+1}><a:srgbClr val="{c}"/></a:accent{i+1}>' for i, c in enumerate(colors))}<a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme><a:fontScheme name="F"><a:majorFont><a:latin typeface="{major}"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="{minor}"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="S"><a:fillStyleLst>{'<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'*3}</a:fillStyleLst><a:lnStyleLst>{'<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'*3}</a:lnStyleLst><a:effectStyleLst>{'<a:effectStyle><a:effectLst/></a:effectStyle>'*3}</a:effectStyleLst><a:bgFillStyleLst>{'<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'*3}</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>'''
solid = lambda c: f'<a:solidFill><a:schemeClr val="{c}"/></a:solidFill>'
