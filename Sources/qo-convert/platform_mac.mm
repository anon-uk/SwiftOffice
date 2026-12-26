// macOS replacements for third-party libraries that ONLYOFFICE core expects.
//  - HEIF photos: Apple's ImageIO instead of libheif.
//  - SVG styling: presentation attributes and style="" work; <style> sheets need the Katana CSS parser.
//  - HTML/MHT chunks inside a .docx need Gumbo and Katana. They are reported as not converted.
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#include "DesktopEditor/raster/heif/heif.h"
#include "DesktopEditor/raster/Metafile/svg/SvgObjects/CStyle.h"
#include "DesktopEditor/raster/Metafile/svg/SvgObjects/CObjectBase.h"
#include "HtmlFile2/htmlfile2.h"
#include <iostream>

namespace {
CGImageSourceRef heifSource(CFDataRef d) {
	if (!d) return NULL;
	CGImageSourceRef s = CGImageSourceCreateWithData(d, NULL);
	CFStringRef t = s ? CGImageSourceGetType(s) : NULL;
	const bool ok = t && (CFEqual(t, CFSTR("public.heic")) || CFEqual(t, CFSTR("public.heif")) || CFEqual(t, CFSTR("public.avif")));
	if (s && !ok) { CFRelease(s); s = NULL; }
	return s;
}
CFDataRef fileData(const std::wstring& path) {
	const std::string p = NSUnicodeConverter::CUnicodeConverter().fromUnicode(path, "UTF-8");
	@autoreleasepool {
		NSData* d = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:p.c_str()]];
		return d ? CFDataCreateCopy(NULL, (__bridge CFDataRef)d) : NULL;
	}
}
bool isHeifData(CFDataRef d) {
	CGImageSourceRef s = heifSource(d);
	if (s) CFRelease(s);
	return s != NULL;
}
bool decode(CFDataRef d, CBgraFrame* frame, bool rgba) {
	CGImageSourceRef s = heifSource(d);
	if (!s) return false;
	CGImageRef img = CGImageSourceCreateImageAtIndex(s, 0, NULL);
	CFRelease(s);
	if (!img) return false;
	const size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
	bool ok = false;
	if (w && h && w <= 30000 && h <= 30000) {
		BYTE* px = new BYTE[w * h * 4]();
		CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
		const CGBitmapInfo info = rgba ? (CGBitmapInfo)kCGImageAlphaNoneSkipLast : (CGBitmapInfo)kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little;
		CGContextRef c = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, info);
		CGColorSpaceRelease(cs);
		if (c) {
			CGContextDrawImage(c, CGRectMake(0, 0, w, h), img);
			CGContextRelease(c);
			for (size_t i = 3; i < w * h * 4; i += 4) px[i] = 255;
			frame->put_Width((int)w); frame->put_Height((int)h); frame->put_Stride((int)w * 4); frame->put_Data(px);
			ok = true;
		} else delete[] px;
	}
	CGImageRelease(img);
	return ok;
}
template <class F> bool with(CFDataRef d, F f) { const bool r = d && f(d); if (d) CFRelease(d); return r; }
HRESULT noHtml() { std::cerr << "qo-convert: warning: embedded HTML content was not converted" << std::endl; return S_FALSE; }
}

namespace NSHeif {
bool CHeifFile::isHeif(const std::wstring& f) { return with(fileData(f), isHeifData); }
bool CHeifFile::isHeif(BYTE* b, DWORD n) { return with(CFDataCreate(NULL, b, n), isHeifData); }
bool CHeifFile::Open(CBgraFrame* fr, const std::wstring& f, bool rgba) { return with(fileData(f), [&](CFDataRef d) { return decode(d, fr, rgba); }); }
bool CHeifFile::Open(CBgraFrame* fr, BYTE* b, DWORD n, bool rgba) { return with(CFDataCreate(NULL, b, n), [&](CFDataRef d) { return decode(d, fr, rgba); }); }
bool CHeifFile::Save(const BYTE*, int, int, int, const std::wstring&, bool) { return false; }   // Office files never need HEIF output
}

namespace SVG {
CSvgCalculator::CSvgCalculator() : m_pInternal(NULL) {}
CSvgCalculator::~CSvgCalculator() {}
void CSvgCalculator::AddStyles(const std::wstring&) {}
void CSvgCalculator::Clear() {}
void CSvgCalculator::SetData(CObject* o) const {
	if (!o) return;
	const std::vector<NSCSS::CNode> path = o->GetFullPath();
	for (size_t i = 0; i < path.size(); ++i) {
		o->SetData(path[i].m_mAttributes, (unsigned short)(i + 1));
		if (!path[i].m_wsStyle.empty()) o->SetData(path[i].m_wsStyle, (unsigned short)(i + 1), true);
	}
}
}

CHtmlFile2::CHtmlFile2() { m_pReader = NULL; }
CHtmlFile2::~CHtmlFile2() {}
void CHtmlFile2::SetTempDirectory(const std::wstring&) {}
HRESULT CHtmlFile2::ConvertHTML2OOXML(const std::wstring&, const std::wstring&, HTML::THTMLParameters*) { return noHtml(); }
HRESULT CHtmlFile2::ConvertMHT2OOXML(const std::wstring&, const std::wstring&, HTML::THTMLParameters*) { return noHtml(); }
