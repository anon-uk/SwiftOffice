// qo-convert: turns Office files into the ONLYOFFICE engine's binary form and back.
// Runs as a separate process, so a malformed file cannot crash the app and all of its
// parsing memory is returned to the system when it exits.
//
//   qo-convert open <in.docx|xlsx|pptx> <out-dir>   writes Editor.bin and media/
//   qo-convert save <in-dir> <out.docx|xlsx|pptx>   reads Editor.bin and media/
#include <iostream>
#include "OOXML/Binary/Document/DocWrapper/DocxSerializer.h"
#include "OOXML/Binary/Document/DocWrapper/XlsxSerializer.h"
#include "OOXML/PPTXFormat/DrawingConverter/ASCOfficePPTXFile.h"
#include "OfficeUtils/src/OfficeUtils.h"
#include "DesktopEditor/common/Directory.h"
#include "DesktopEditor/common/File.h"

static std::wstring ext(const std::wstring& p) {
	size_t d = p.rfind(L'.');
	std::wstring e = d == std::wstring::npos ? L"" : p.substr(d + 1);
	for (wchar_t& c : e) c = towlower(c);
	return e;
}
static int fail(const char* what) { std::cerr << "qo-convert: " << what << std::endl; return 1; }

int main(int argc, char** argv) {
	if (argc != 4) return fail("usage: open <file> <dir> | save <dir> <file>");
	const std::string mode = argv[1];
	const bool opening = mode == "open";
	if (!opening && mode != "save") return fail("unknown command");

	std::wstring from = NSFile::CUtf8Converter::GetUnicodeStringFromUTF8((BYTE*)argv[2], (LONG)strlen(argv[2]));
	std::wstring to = NSFile::CUtf8Converter::GetUnicodeStringFromUTF8((BYTE*)argv[3], (LONG)strlen(argv[3]));
	const std::wstring dir = opening ? to : from, bin = dir + L"/Editor.bin", tmp = dir + L"/tmp", pkg = tmp + L"/package";
	const std::wstring type = ext(opening ? from : to);
	const wchar_t kind = type.empty() ? 0 : type[0];   // d, x or p
	const bool macros = !type.empty() && type.back() == L'm';   // docm, xlsm and pptm keep their Visual Basic
	if (kind != L'd' && kind != L'x' && kind != L'p') return fail("unsupported file type");

	NSDirectory::CreateDirectories(pkg);
	COfficeUtils zip(NULL);
	bool ok = false;

	if (opening) {
		if (S_OK != zip.ExtractToDirectory(from, pkg, NULL, 0)) return fail("not a readable Office package");
		if (kind == L'd') {
			BinDocxRW::CDocxSerializer s; s.setIsNoBase64(true);
			ok = s.saveToFile(bin, pkg, tmp);
		} else if (kind == L'x') {
			BinXlsxRW::CXlsxSerializer s; s.setIsNoBase64(true);
			ok = 0 == s.saveToFile(bin, pkg, L"");
		} else {
			CPPTXFile s; s.SetIsNoBase64(true); s.put_TempDirectory(tmp);
			ok = S_OK == s.OpenFileToPPTY(pkg, bin);
		}
	} else {
		if (kind == L'd') {
			BinDocxRW::CDocxSerializer s; s.setIsNoBase64(true);
			s.setMacroEnabled(macros);
			std::wstring theme, media, embed;
			s.CreateDocxFolders(pkg, theme, media, embed);
			ok = s.loadFromFile(bin, pkg, theme, media, embed);
		} else if (kind == L'x') {
			BinXlsxRW::CXlsxSerializer s; s.setIsNoBase64(true);
			s.setMacroEnabled(macros);
			std::wstring media, embed;
			s.CreateXlsxFolders(pkg, media, embed);
			ok = 0 == s.loadFromFile(bin, pkg, L"", media, embed);
		} else {
			CPPTXFile s; s.SetIsNoBase64(true); s.SetMacroEnabled(macros);
			ok = S_OK == s.ConvertPPTYToPPTX(bin, pkg, L"");
		}
		ok = ok && S_OK == zip.CompressFileOrDirectory(pkg, to, true);
	}
	NSDirectory::DeleteDirectory(tmp);
	return ok ? 0 : fail(opening ? "could not read the document" : "could not write the document");
}
