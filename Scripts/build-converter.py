"""Build qo-convert from ONLYOFFICE core with clang only. Incremental; safe to re-run."""
import concurrent.futures as cf, hashlib, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from qmake_sources import Pro

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE, OUT = ROOT + "/vendor/core", ROOT + "/.build/converter"
BOOST = ROOT + "/vendor/boost/boost_1_86_0"
JOBS = max(2, (os.cpu_count() or 4) - 2)
CONFIG = ["core_mac", "core_mac_arm64", "core_release", "build_monolith_objects", "precompile_header"]
LIBS = ["Common/kernel.pro", "OOXML/Projects/Linux/DocxFormatLib/DocxFormatLib.pro",
        "OOXML/Projects/Linux/PPTXFormatLib/PPTXFormatLib.pro", "OOXML/Projects/Linux/XlsbFormatLib/XlsbFormatLib.pro",
        "OOXML/Projects/Linux/BinDocument/BinDocument.pro", "MsBinaryFile/Projects/XlsFormatLib/Linux/XlsFormatLib.pro",
        "MsBinaryFile/Projects/VbaFormatLib/Linux/VbaFormatLib.pro", "Common/cfcpp/cfcpp.pro",
        "Common/3dParty/cryptopp/project/cryptopp.pro", "DesktopEditor/graphics/pro/graphics.pro",
        "MsBinaryFile/Projects/DocFormatLib/Linux/DocFormatLib.pro", "MsBinaryFile/Projects/PPTFormatLib/Linux/PPTFormatLib.pro",
        "RtfFile/Projects/Linux/RtfFormatLib.pro", "TxtFile/Projects/Linux/TxtXmlFormatLib.pro"] + sys.argv[1:]
SDK = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
BASE = ["-arch", "arm64", "-mmacosx-version-min=14.0", "-O2", "-w", "-fvisibility=hidden", "-ffunction-sections",
        "-isysroot", SDK, "-I" + BOOST, "-I" + SDK + "/usr/include/libxml2", "-I" + CORE,
        "-I" + OUT + "/shim/a/b/c", "-DDISABLE_FILE_DOWNLOADER", "-DHAVE_UNISTD_H", "-D_LIBCPP_ENABLE_CXX17_REMOVED_UNARY_BINARY_FUNCTION"]

def lang(src):
    if src.endswith(".c"): return ["-std=gnu11"]
    return ["-std=c++14"]

# These need third-party libraries; Sources/qo-convert/platform_mac.mm replaces what the converter uses.
SKIP = ("fontengine/TextShaper.cpp", "fontengine/TextHyphen.cpp", "raster/heif/heif.cpp", "svg/SvgObjects/CStyle.cpp",
        "css/src/CCssCalculator", "/katana", "/brotli/")
# Already part of ppt_format_logic.cpp.
SKIP += ("PptFile/Drawing/Elements.cpp", "PptFile/Drawing/TextAttributesEx.cpp")

def job(src, flags, pch):
    key = hashlib.sha1((src + "\0".join(BASE + flags)).encode()).hexdigest()[:10]
    obj = f"{OUT}/obj/{os.path.basename(src)}.{key}.o"
    if os.path.exists(obj) and os.path.getmtime(obj) > os.path.getmtime(src): return obj, None, 0
    cmd = ["nice", "clang" if src.endswith(".c") else "clang++", "-c", src, "-o", obj] + BASE + lang(src) + flags
    if pch and src.endswith(".cpp"): cmd += ["-include", pch]
    t = time.time(); r = subprocess.run(cmd, capture_output=True, text=True)
    return obj, (r.stderr if r.returncode else None), time.time() - t

os.makedirs(OUT + "/obj", exist_ok=True)
# ONLYOFFICE includes a private libxml2 checkout by relative path; forward those to the system copy.
shim = OUT + "/shim/Common/3dParty/libxml/libxml2"
os.makedirs(shim + "/include/libxml", exist_ok=True); os.makedirs(OUT + "/shim/a/b/c", exist_ok=True)
for f, inc in {"libxml.h": "parser", "include/libxml/xmlreader.h": "xmlreader", "include/libxml/c14n.h": "c14n"}.items():
    if not os.path.exists(f"{shim}/{f}"): open(f"{shim}/{f}", "w").write(f"#include <libxml/{inc}.h>\n")
heif = OUT + "/shim/a/Common/3dParty/heif/libheif/libheif/api/libheif"
os.makedirs(heif, exist_ok=True)
if not os.path.exists(heif + "/heif.h"): open(heif + "/heif.h", "w").write("struct heif_error { int code; }; struct heif_context;\n")
jobs = []
for p in LIBS:
    v = Pro(f"{CORE}/{p}", CONFIG).vars
    flags = ["-D" + d for d in v.get("DEFINES", []) if all(ch.isalnum() or ch in "_=" for ch in d)
              and d not in ("FT_CONFIG_OPTION_USE_BROTLI", "SUPPORT_LIB_HEIF_SOURCES")]   # not vendored: WOFF2 fonts, HEIF
    flags += ["-I" + i for i in v.get("INCLUDEPATH", []) if os.path.isdir(i) and "libxml2" not in i]
    if "XlsFormatLib" in p: flags.append("-I" + CORE + "/MsBinaryFile/XlsFile/Format/Logic")
    pch = v.get("PRECOMPILED_HEADER"); pch = os.path.join(os.path.dirname(f"{CORE}/{p}"), pch[0]) if pch else None
    for s in dict.fromkeys(v.get("SOURCES", []) + v.get("OBJECTIVE_SOURCES", [])):
        if any(k in s for k in SKIP): continue
        if "/libxml2/" in s: continue                 # macOS ships libxml2
        if os.path.exists(s): jobs.append((s, flags, pch))
        else: print("skipping missing", os.path.relpath(s, CORE))
jobs += [(ROOT + "/Sources/qo-convert/unicode_mac.cpp", [], None), (ROOT + "/Sources/qo-convert/platform_mac.mm", ["-DUNICODE", "-D_UNICODE", "-DLINUX", "-DMAC"] +
         ["-I" + CORE + "/DesktopEditor/" + d for d in ("graphics", "graphics/pro", "raster/Metafile/svg")], None), (ROOT + "/Sources/qo-convert/main.cpp",
         ["-DUNICODE", "-D_UNICODE", "-DLINUX", "-D_LINUX", "-DMAC", "-D_MAC", "-DDONT_WRITE_EMBEDDED_FONTS", "-DAVS_USE_CONVERT_PPTX_TOCUSTOM_VML",
          "-I" + CORE + "/OOXML/XlsbFormat", "-I" + CORE + "/MsBinaryFile/XlsFile/Format"], None)]
jobs += [(CORE + f, ["-DUNICODE", "-D_UNICODE", "-DLINUX", "-DMAC"], None) for f in ("/OdfFile/Common/logging.cpp", "/Common/OfficeFileFormatChecker2.cpp")]
jobs += [(f"{BOOST}/libs/filesystem/src/{f}", ["-DBOOST_FILESYSTEM_STATIC_LINK", "-DBOOST_FILESYSTEM_NO_CXX20_ATOMIC_REF", "-I" + BOOST + "/libs/filesystem/src"], None)
         for f in sorted(os.listdir(BOOST + "/libs/filesystem/src")) if f.endswith(".cpp") and "windows" not in f]
# Several libraries list the same source; one copy is enough in a single program.
seen = set()
jobs = [j for j in jobs if not (os.path.realpath(j[0]) in seen or seen.add(os.path.realpath(j[0])))]
# The biggest combined files take longest, so start them first.
jobs.sort(key=lambda j: ("format_logic" not in j[0], -os.path.getsize(j[0])))
if os.path.exists(OUT + "/link.txt"): os.remove(OUT + "/link.txt")
start, objs, errs, slow = time.time(), [], [], []
with cf.ThreadPoolExecutor(JOBS) as ex:
    futs = {ex.submit(job, *j): j[0] for j in jobs}
    for n, f in enumerate(cf.as_completed(futs), 1):
        o, e, t = f.result(); objs.append(o); slow.append((t, os.path.basename(futs[f])))
        if e: errs.append((futs[f], e)); print("FAIL", os.path.relpath(futs[f], CORE), flush=True)
        if n % 50 == 0: print(f"{n}/{len(jobs)} after {time.time()-start:.0f}s", flush=True)
print(f"compiled {len(jobs)} files in {time.time()-start:.0f}s; slowest {[(round(t), s) for t, s in sorted(slow, reverse=True)[:4]]}")
open(OUT + "/errors.txt", "w").write("\n\n".join(f"### {s}\n{e}" for s, e in errs))
if errs: sys.exit(f"{len(errs)} files failed; see {OUT}/errors.txt")
r = subprocess.run(["clang++", "-arch", "arm64", "-mmacosx-version-min=14.0", "-Wl,-dead_strip", "-o", OUT + "/qo-convert"] + sorted(objs) +
                   ["-lxml2", "-lz", "-liconv", "-framework", "Foundation", "-framework", "Security", "-framework", "AppKit", "-framework", "ImageIO", "-framework", "CoreGraphics", "-framework", "CoreText", "-framework", "CoreFoundation"], capture_output=True, text=True)
open(OUT + "/link.txt", "w").write(r.stderr)
if r.returncode: sys.exit("link failed; see " + OUT + "/link.txt")
print("built", OUT + "/qo-convert", os.path.getsize(OUT + "/qo-convert") // 1024, "KB")
