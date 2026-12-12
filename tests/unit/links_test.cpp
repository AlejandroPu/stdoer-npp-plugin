// Unit tests of src\Links.cpp (link and copy-link parser, path classification, terminal folder).
// Built and run with tests\unit\run.cmd; exits with code 0 if everything passes.

#include <cstdio>
#include <string>

#include "Links.h"

namespace
{
	int g_failures = 0;
	int g_total = 0;

	void Check(bool ok, const char* name)
	{
		++g_total;
		if (!ok)
		{
			++g_failures;
			std::printf("FAIL: %s\n", name);
		}
	}

	// Returns "start:open:close" of each link separated by a space, or "-" if there are none.
	std::string Summary(const std::string& line)
	{
		const auto v = Links::Find(line.data(), line.size());
		if (v.empty())
			return "-";
		std::string r;
		for (const auto& e : v)
		{
			if (!r.empty())
				r += ' ';
			r += std::to_string(e.start) + ":" + std::to_string(e.openBracket) + ":" + std::to_string(e.closeBracket);
		}
		return r;
	}

	// Like Summary, but each link is prefixed with its kind: "L" (__link) or "C" (__copy).
	std::string KindSummary(const std::string& line, bool disabled = false)
	{
		const auto v = disabled ? Links::FindDisabled(line.data(), line.size()) : Links::Find(line.data(), line.size());
		if (v.empty())
			return "-";
		std::string r;
		for (const auto& e : v)
		{
			if (!r.empty())
				r += ' ';
			r += std::string(e.kind == Links::Kind::Copy ? "C" : "L") + std::to_string(e.start) + ":" + std::to_string(e.openBracket) + ":" + std::to_string(e.closeBracket);
		}
		return r;
	}

	void KindCase(const std::string& line, const std::string& expected, bool disabled = false)
	{
		const std::string actual = KindSummary(line, disabled);
		++g_total;
		if (actual != expected)
		{
			++g_failures;
			std::printf("FAIL %s(\"%s\"): expected [%s], got [%s]\n", disabled ? "FindDisabled" : "Find", line.c_str(), expected.c_str(), actual.c_str());
		}
	}

	void Case(const std::string& line, const std::string& expected)
	{
		const std::string actual = Summary(line);
		++g_total;
		if (actual != expected)
		{
			++g_failures;
			std::printf("FAIL Find(\"%s\"): expected [%s], got [%s]\n", line.c_str(), expected.c_str(), actual.c_str());
		}
	}
}

int main()
{
	using namespace Links;

	// --- Find ---
	Case("", "-");
	Case("__link[a]", "0:6:8");
	Case("_link[a]", "-");                       // disabled
	Case("link[a]", "-");
	Case("___link[a]", "-");                     // extra "_": does not count
	Case("x __link[a [1].txt] y", "2:8:18");     // brackets inside the path
	Case("__link[a] y __link[b]", "0:6:8 12:18:20");
	Case("__link[a", "-");                       // unclosed
	Case("__link[a __link[b]", "9:15:17");       // the first stays unclosed; the second counts
	Case("__link[]", "0:6:7");                   // empty path
	Case("__link[a]]", "0:6:8");                 // an extra "]" is ignored
	Case("__link[[x]]", "0:6:10");
	Case("__link[a] __link[b", "0:6:8");         // the second, unclosed, does not count
	Case("__LINK[a]", "-");                      // case-sensitive
	Case("__link [a]", "-");
	Case(R"(  __link[F:\folder\file.txt])", "2:8:27");
	Case("# __link[a] {", "2:8:10");             // # and braces do not matter

	// --- __copy[text]: same rules as links, own kind ---
	KindCase("__copy[a]", "C0:6:8");
	KindCase("__link[a]", "L0:6:8");
	KindCase("_copy[a]", "-");                               // disabled
	KindCase("copy[a]", "-");
	KindCase("___copy[a]", "-");                             // extra "_": does not count
	KindCase("__COPY[a]", "-");                              // case-sensitive
	KindCase("__copy [a]", "-");
	KindCase("__copy[a", "-");                               // unclosed
	KindCase("__copy[]", "C0:6:7");                          // empty text
	KindCase("__copy[claude --resume 0000-demo]", "C0:6:32");
	KindCase("x __copy[a [1] b] y", "C2:8:16");              // brackets inside the text balance
	KindCase("__copy[a]]", "C0:6:8");                        // an extra "]" is ignored
	KindCase("__copy[a __copy[b]", "C9:15:17");              // the first stays unclosed
	KindCase("__copy[a] __link[b] __copy[c]", "C0:6:8 L10:16:18 C20:26:28");   // both kinds, in order
	KindCase("__link[a __copy[b] c]", "L0:6:20");            // a copy inside a link is part of its path
	KindCase("__copy[a __link[b] c]", "C0:6:20");            // and the other way round
	KindCase("__copy[a] __link[b", "C0:6:8");                // the second, unclosed, does not count
	KindCase("__copy[\"q\" # {]", "C0:6:14");                // quotes, # and braces do not matter
	// disabled links of both kinds
	KindCase("_copy[a]", "C0:5:7", true);
	KindCase("_link[a]", "L0:5:7", true);
	KindCase("__copy[a]", "-", true);                        // an active one is not a disabled one
	KindCase("my_copy[0] x_copy[p] ___copy[x]", "-", true);  // a letter, digit or "_" before the "_"
	KindCase("a _copy[x] b _link[y] c _copy[z", "C2:7:9 L13:18:20", true);   // the unclosed one does not count

	// --- MayContainLinks ---
	Check(MayContainLinks("a __link[b]"), "MayContainLinks: link");
	Check(MayContainLinks("a __copy[b]"), "MayContainLinks: copy");
	Check(!MayContainLinks("a _copy[b] _link[c]"), "MayContainLinks: only disabled ones");
	Check(!MayContainLinks(""), "MayContainLinks: empty");

	// --- IsCopyable: no control characters ---
	Check(IsCopyable(L"claude --resume 00000000-demo"), "IsCopyable: a command");
	Check(IsCopyable(L"a \"quoted\" 'text' ; & | $x"), "IsCopyable: shell characters are just text");
	Check(IsCopyable(L"accents: \u00f3\u00f1 and \u4e2d\u6587"), "IsCopyable: non-ASCII text");
	Check(!IsCopyable(L""), "IsCopyable: empty");
	Check(!IsCopyable(L"a\tb"), "IsCopyable: tab inside");
	Check(!IsCopyable(L"a\x1b[31mb"), "IsCopyable: ESC");
	Check(!IsCopyable(L"a\x03" L"b"), "IsCopyable: Ctrl+C");
	Check(!IsCopyable(L"a\rb"), "IsCopyable: carriage return");
	Check(!IsCopyable(L"a\nb"), "IsCopyable: line feed");
	Check(!IsCopyable(L"a\x7f" L"b"), "IsCopyable: DEL");
	Check(!IsCopyable(std::wstring(L"a\0b", 3)), "IsCopyable: NUL");
	Check(!IsCopyable(L"a\x85" L"b"), "IsCopyable: C1 control (NEL)");
	Check(!IsCopyable(L"a\u2028" L"b"), "IsCopyable: line separator");
	Check(!IsCopyable(L"a\u2029" L"b"), "IsCopyable: paragraph separator");
	Check(!IsCopyable(L"ls \u202e" L"txt.exe"), "IsCopyable: right-to-left override");
	Check(!IsCopyable(L"a\u200f" L"b"), "IsCopyable: right-to-left mark");
	Check(!IsCopyable(L"a\u2066" L"b\u2069"), "IsCopyable: direction isolates");
	Check(!IsCopyable(L"a\u061c" L"b"), "IsCopyable: Arabic letter mark");
	Check(!IsCopyable(L"a\u200b" L"b"), "IsCopyable: zero-width space");
	Check(!IsCopyable(L"a\u2060" L"b"), "IsCopyable: word joiner");
	Check(!IsCopyable(L"a\ufeff" L"b"), "IsCopyable: byte-order mark");
	Check(!IsCopyable(std::wstring(L"claude \xDB40\xDC41\xDB40\xDC42")), "IsCopyable: Unicode tag characters (hidden text)");
	Check(IsCopyable(std::wstring(L"emoji \xD83D\xDE00 and \xD83D\xDC68\u200d\xD83D\xDCBB")), "IsCopyable: emoji, also with a zero-width joiner, are fine");
	Check(IsCopyable(std::wstring(L"a\xDB40\xDD00" L"b")), "IsCopyable: a variation selector (not a tag character) is fine");
	Check(IsCopyable(L"\u05e9\u05dc\u05d5\u05dd and \u0645\u0631\u062d\u0628\u0627"), "IsCopyable: ordinary Hebrew and Arabic text is fine");

	// --- TerminalDirectory: where "Open PowerShell here" starts ---
	Check(TerminalDirectory(LR"(C:\work\project)", true) == LR"(C:\work\project)", "folder: itself");
	Check(TerminalDirectory(LR"(C:\work\project\)", true) == LR"(C:\work\project\)", "folder with a trailing backslash: as is");
	Check(TerminalDirectory(LR"(C:\work\project\notes.txt)", false) == LR"(C:\work\project)", "file: its folder");
	Check(TerminalDirectory(LR"(C:\notes.txt)", false) == LR"(C:\)", "file in a drive root: the root with its backslash, not the bare drive");
	Check(TerminalDirectory(L"c:/work/project/notes.txt", false) == LR"(c:\work\project)", "forward slashes are normalized (file)");
	Check(TerminalDirectory(L"c:/work/project", true) == LR"(c:\work\project)", "forward slashes are normalized (folder)");
	Check(TerminalDirectory(LR"(\\server\share\dir\a.txt)", false) == LR"(\\server\share\dir)", "UNC file: its folder");
	Check(TerminalDirectory(LR"(\\server\share\dir)", true) == LR"(\\server\share\dir)", "UNC folder: itself");
	Check(TerminalDirectory(LR"(work\project)", true).empty(), "relative: none");
	Check(TerminalDirectory(L"", true).empty(), "empty: none");
	Check(TerminalDirectory(L"https://example.com/x", true).empty(), "web address: none");
	Check(TerminalDirectory(LR"(C:\a;b & c "d"\e.txt)", false) == LR"(C:\a;b & c "d")", "special characters stay as they are (it is only a working directory)");

	// --- PathTouched: path [107,110), cursor zone 107..110 ---
	{
		const auto v = Find("__link[abc]", 11);
		const Link link = v.at(0);
		Check(PathTouched(link, 100, 107, 107), "cursor right after [");
		Check(PathTouched(link, 100, 110, 110), "cursor right before ]");
		Check(PathTouched(link, 100, 108, 108), "cursor inside the path");
		Check(!PathTouched(link, 100, 106, 106), "cursor before [");
		Check(!PathTouched(link, 100, 111, 111), "cursor after ]");
		Check(PathTouched(link, 100, 90, 120), "selection that contains the link");
		Check(PathTouched(link, 100, 90, 107), "selection that ends at [");
		Check(!PathTouched(link, 100, 90, 106), "selection that ends before");
		Check(PathTouched(link, 100, 110, 130), "selection that starts at ]");
		Check(!PathTouched(link, 100, 111, 130), "selection that starts after");
		Check(!PathTouched(link, 100, -1, -1), "nothing touched");
	}

	// --- Shared revealed state ---
	{
		SetRevealed(-1, -1);
		const Link link = Find("__link[abc]", 11).at(0);
		Check(PathStyle(link, 100) == kStyleHiddenPath, "no revealed interval: hidden");
		SetRevealed(108, 108);
		Check(PathStyle(link, 100) == kStyleVisiblePath, "with revealed interval: visible");
		Check(PathStyle(link, 500) == kStyleHiddenPath, "another link: hidden");
		SetRevealed(-1, -1);
	}

	// --- Classification by extension ---
	Check(ClassifyExtension(L".txt") == Action::Notepad, ".txt");
	Check(ClassifyExtension(L".STDOER") == Action::Notepad, ".STDOER in uppercase");
	Check(ClassifyExtension(L".js") == Action::Notepad, ".js opens in Notepad++ (it is not run)");
	Check(ClassifyExtension(L".ods") == Action::Windows, ".ods");
	Check(ClassifyExtension(L".xlsx") == Action::Windows, ".xlsx");
	Check(ClassifyExtension(L".html") == Action::Windows, ".html");
	Check(ClassifyExtension(L".pdf") == Action::Windows, ".pdf");
	Check(ClassifyExtension(L".exe") == Action::Folder, ".exe");
	Check(ClassifyExtension(L".EXE") == Action::Folder, ".EXE");
	Check(ClassifyExtension(L".bat") == Action::Folder, ".bat");
	Check(ClassifyExtension(L".cmd") == Action::Folder, ".cmd");
	Check(ClassifyExtension(L".ps1") == Action::Folder, ".ps1");
	Check(ClassifyExtension(L".vbs") == Action::Folder, ".vbs");
	Check(ClassifyExtension(L".lnk") == Action::Folder, ".lnk");
	Check(ClassifyExtension(L".hta") == Action::Folder, ".hta");
	Check(ClassifyExtension(L".msi") == Action::Folder, ".msi");
	Check(ClassifyExtension(L".jar") == Action::Folder, ".jar");
	Check(ClassifyExtension(L".scr") == Action::Folder, ".scr");
	Check(ClassifyExtension(L".reg") == Action::Folder, ".reg");
	Check(ClassifyExtension(L".docm") == Action::Folder, ".docm (macros)");
	Check(ClassifyExtension(L".xlsm") == Action::Folder, ".xlsm (macros)");
	Check(ClassifyExtension(L"") == Action::Folder, "no extension");

	// --- ExtensionOf ---
	Check(ExtensionOf(LR"(C:\a\b.TXT)") == L".txt", "ExtensionOf uppercase");
	Check(ExtensionOf(LR"(C:\a.b\c)") == L"", "dot in folder, not in file");
	Check(ExtensionOf(LR"(C:\a\b)") == L"", "no extension");
	Check(ExtensionOf(LR"(C:\a\b.tar.gz)") == L".gz", "last extension");
	Check(ExtensionOf(LR"(C:\a\.stdoer)") == L".stdoer", "file that starts with a dot");

	// --- IsAbsolutePath ---
	Check(IsAbsolutePath(LR"(C:\a)"), "drive");
	Check(IsAbsolutePath(L"c:/a"), "drive with forward slash");
	Check(IsAbsolutePath(LR"(\\server\share\a)"), "UNC");
	Check(!IsAbsolutePath(LR"(a\b.txt)"), "relative");
	Check(!IsAbsolutePath(LR"(..\a)"), "relative with ..");
	Check(!IsAbsolutePath(L"C:a"), "drive without slash (relative to the drive)");
	Check(!IsAbsolutePath(LR"(\a)"), "root without drive");
	Check(!IsAbsolutePath(L""), "empty");
	Check(!IsAbsolutePath(LR"(\\?\C:\a)"), "long path prefix: not supported");
	Check(!IsAbsolutePath(L"http://x"), "URL");

	// --- Trim ---
	Check(Trim("  a b \t") == "a b", "Trim");
	Check(Trim("   ") == "", "Trim only spaces");
	Check(Trim("a") == "a", "Trim with nothing to remove");

	std::printf("%d checks, %d failures\n", g_total, g_failures);
	return g_failures == 0 ? 0 : 1;
}
