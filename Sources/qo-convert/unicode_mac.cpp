// NSUnicodeConverter for macOS, on CoreFoundation instead of a bundled ICU.
#include "UnicodeConverter/UnicodeConverter.h"
#include <CoreFoundation/CoreFoundation.h>
#include <vector>

namespace {
CFStringEncoding named(const char* n) {
	CFStringRef s = CFStringCreateWithCString(NULL, n ? n : "utf-8", kCFStringEncodingASCII);
	CFStringEncoding e = s ? CFStringConvertIANACharSetNameToEncoding(s) : kCFStringEncodingInvalidId;
	if (s) CFRelease(s);
	return e == kCFStringEncodingInvalidId ? kCFStringEncodingUTF8 : e;
}
std::wstring wide(CFStringRef s) {
	if (!s) return L"";
	CFIndex len = CFStringGetLength(s), used = 0;
	CFRange all = CFRangeMake(0, len);
	CFStringGetBytes(s, all, kCFStringEncodingUTF32LE, '?', false, NULL, 0, &used);
	std::wstring out(used / sizeof(wchar_t), L'\0');
	if (used) CFStringGetBytes(s, all, kCFStringEncodingUTF32LE, '?', false, (UInt8*)&out[0], used, NULL);
	return out;
}
std::string narrow(CFStringRef s, CFStringEncoding e) {
	if (!s) return "";
	CFIndex used = 0;
	CFRange all = CFRangeMake(0, CFStringGetLength(s));
	CFStringGetBytes(s, all, e, '?', false, NULL, 0, &used);
	std::string out(used, '\0');
	if (used) CFStringGetBytes(s, all, e, '?', false, (UInt8*)&out[0], used, NULL);
	return out;
}
CFStringRef make(const wchar_t* p, size_t n) {
	return CFStringCreateWithBytes(NULL, (const UInt8*)p, n * sizeof(wchar_t), kCFStringEncodingUTF32LE, false);
}
std::wstring decode(const char* p, unsigned n, CFStringEncoding e) {
	CFStringRef s = CFStringCreateWithBytes(NULL, (const UInt8*)p, n, e, true);
	// Bytes that are invalid in the declared encoding are read as Latin-1, never dropped.
	if (!s) s = CFStringCreateWithBytes(NULL, (const UInt8*)p, n, kCFStringEncodingISOLatin1, true);
	std::wstring out = wide(s);
	if (s) CFRelease(s);
	return out;
}
}

namespace NSUnicodeConverter {
class CUnicodeConverter_Private {};
CUnicodeConverter::CUnicodeConverter() : m_pInternal(NULL) {}
CUnicodeConverter::~CUnicodeConverter() {}
std::string CUnicodeConverter::fromUnicode(const wchar_t* p, const unsigned int& n, const char* name) {
	CFStringRef s = make(p, n);
	std::string out = narrow(s, named(name));
	if (s) CFRelease(s);
	return out;
}
std::string CUnicodeConverter::fromUnicode(const std::wstring& s, const char* name) { return fromUnicode(s.c_str(), (unsigned)s.size(), name); }
std::wstring CUnicodeConverter::toUnicode(const char* p, const unsigned int& n, const char* name, bool) { return decode(p, n, named(name)); }
std::wstring CUnicodeConverter::toUnicode(const std::string& s, const char* name, bool) { return decode(s.data(), (unsigned)s.size(), named(name)); }
std::wstring CUnicodeConverter::toUnicode(const char* p, const unsigned int& n, int cp, bool) {
	CFStringEncoding e = CFStringConvertWindowsCodepageToEncoding(cp);
	return decode(p, n, e == kCFStringEncodingInvalidId ? kCFStringEncodingWindowsLatin1 : e);
}
std::wstring CUnicodeConverter::toUnicode(const std::string& s, int cp, bool x) { return toUnicode(s.data(), (unsigned)s.size(), cp, x); }
std::string CUnicodeConverter::SASLprepToUtf8(const std::wstring& src) {
	CFStringRef s = make(src.c_str(), src.size());
	if (!s) return "";
	CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, s);
	CFStringNormalize(m, kCFStringNormalizationFormKC);
	std::string out = narrow(m, kCFStringEncodingUTF8);
	CFRelease(m); CFRelease(s);
	return out;
}
void CUnicodeConverter::setIcuDataPath(const std::wstring&) {}
}
