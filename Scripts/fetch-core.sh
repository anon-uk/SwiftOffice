#!/bin/zsh
# Fetch the parts of ONLYOFFICE core that the converter needs, at the version our patches are made for.
set -euo pipefail
PIN=ed63e94de814ff1d4ea28cddfaba6939bc9df9ed; D="${0:A:h:h}/vendor/core"
[[ -d "$D/.git" ]] && { echo "vendor/core is already there, at $(git -C "$D" rev-parse --short HEAD)"; exit 0; }
mkdir -p "$D"; git -C "$D" init -q; git -C "$D" remote add origin https://github.com/ONLYOFFICE/core.git
git -C "$D" config remote.origin.promisor true; git -C "$D" config remote.origin.partialclonefilter blob:none
git -C "$D" sparse-checkout set Common DesktopEditor/{agg-2.4,common,cximage,doctrenderer,fontengine,freetype-2.10.4,freetype_names,graphics,raster,xml,xmlsec} HtmlFile2 HtmlRenderer MsBinaryFile OOXML \
  OdfFile/{Common,DataTypes,Projects,Reader/Converter,Reader/Format} OfficeCryptReader OfficeUtils RtfFile TxtFile UnicodeConverter X2tConverter
git -C "$D" fetch -q --depth 1 --filter=blob:none origin "$PIN"; git -C "$D" checkout -q FETCH_HEAD
