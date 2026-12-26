#!/usr/bin/env python3
"""Add a grid of simple copied shapes to the repository's synthetic sample."""
from copy import deepcopy
from pathlib import Path
import sys
from xml.etree import ElementTree as ET
from zipfile import ZipFile

PREFIXES = {
    "a": "http://schemas.openxmlformats.org/drawingml/2006/main",
    "p": "http://schemas.openxmlformats.org/presentationml/2006/main",
    "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
}
FIRST = "ppt/slides/slide1.xml"


def write_fixture(source: Path, destination: Path) -> None:
    for key, value in PREFIXES.items():
        ET.register_namespace(key, value)
    with ZipFile(source) as original, ZipFile(destination, "x") as result:
        slide = ET.fromstring(original.read(FIRST))
        shapes = slide.find(".//p:spTree", PREFIXES)
        prototype = shapes.findall("p:sp", PREFIXES)[1]
        for i in range(30):
            shape = deepcopy(prototype)
            ident = shape.find(".//p:cNvPr", PREFIXES)
            ident.set("id", str(100 + i))
            ident.set("name", f"Profile object {i + 1}")
            transform = shape.find("p:spPr/a:xfrm", PREFIXES)
            offset = transform.find("a:off", PREFIXES)
            offset.set("x", str(300000 + i % 6 * 1500000))
            offset.set("y", str(300000 + i // 6 * 1100000))
            extent = transform.find("a:ext", PREFIXES)
            extent.set("cx", "1250000")
            extent.set("cy", "780000")
            shapes.append(shape)
        for entry in original.infolist():
            data = ET.tostring(slide, encoding="utf-8", xml_declaration=True) if entry.filename == FIRST else original.read(entry)
            result.writestr(entry, data)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: make-stage-profile.py <sample.pptx> <new-fixture.pptx>")
    write_fixture(Path(sys.argv[1]), Path(sys.argv[2]))
