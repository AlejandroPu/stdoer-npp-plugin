// Stdoer — the part of the plugin that serves the __link[path] and __copy[text] links in the
// Notepad++ window: view styles (path hidden and not modifiable), showing the path while the
// cursor or the selection touch it, the tooltip on mouse hover, the click (opens a link, copies
// a copy link) and the right-click menu, including "Open PowerShell here".
//
// The coloring of each link is done by the lexer (StdoerLexer.cxx); this module never writes
// to the document except for the Enable / Disable menu items: otherwise it only changes
// Scintilla styles.

#pragma once

#include <windows.h>
#include "PluginInterface.h"

namespace LinksUI
{
	void Init(const NppData& data);
	void Notify(const SCNotification* n);

	// Message from another program (NPPM_MSGTOPLUGIN). Only in test mode (environment variable
	// STDOER_NO_SHELL, in which nothing is opened, no terminal is started and the clipboard is
	// not touched): internalMsg 1 = show the link's tooltip at position `*info` (long long) of the
	// current document, as if the mouse had stopped there; 2 = log its menu options; 3 = a left
	// click there; 11..16 = choose Open / Open containing folder / Disable / Enable / Open
	// PowerShell here / Copy.
	LRESULT TestMessage(const CommunicationInfo* ci);
}
