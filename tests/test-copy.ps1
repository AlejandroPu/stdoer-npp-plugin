# Test of the __copy[text] links with the REAL clipboard, in the portable Notepad++.
#
# Usage (from the stdoer folder):   powershell -STA -File .\tests\test-copy.ps1
#   (-STA is required: the clipboard needs a single-threaded apartment.)
#
# The other tests run with STDOER_NO_SHELL (the plugin only logs what it would copy). This one does
# not: a simulated left click on "copy[]" really puts the text on the clipboard, and the test reads
# it back. Only copy links are clicked (nothing is opened, nothing is run).
#   - the text arrives exactly as written (spaces at the ends removed; shell characters, quotes,
#     brackets and non-ASCII text untouched), also from the right-click menu's "Copy";
#   - a text with a control character, or an empty one, leaves the clipboard alone;
#   - Shift + click, a click on the "__", and a disabled link leave the clipboard alone;
#   - the document never changes.
# The clipboard is saved first and restored at the end if it held only text; if it holds anything
# else (an image, files...) the test does not run, so as not to destroy it.
# Everything in this file is made up. Nothing is saved.

$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { Write-Host 'Run it with: powershell -STA -File .\tests\test-copy.ps1'; exit 2 }
$script:Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'npp-tools.ps1')
Add-Type -AssemblyName System.Windows.Forms

# --- save the clipboard (text only) ---
$data = [Windows.Forms.Clipboard]::GetDataObject()
$formats = if ($data) { @($data.GetFormats($false)) } else { @() }
$textOnly = ($formats.Count -eq 0) -or (@($formats | Where-Object { $_ -notin @('Text', 'UnicodeText', 'OEMText', 'System.String', 'Locale') }).Count -eq 0)
if (-not $textOnly) { Write-Host 'clipboard: it holds non-text data; this test does not run so as not to destroy it'; exit 0 }
$saved = if ($data -and $data.GetDataPresent([string])) { [Windows.Forms.Clipboard]::GetText() } else { $null }

$work = Join-Path $Root 'build\copy'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
$doc = Join-Path $work 'copy.stdoer'; $log = Join-Path $work 'copy.log'

$accents = 'caf' + [char]0xE9 + ' ' + [char]0xF1 + 'and' + [char]0xFA + ' ' + [char]0x4E2D + [char]0x6587 + ' ' + [char]0x2713
$cases = @(
    @{ tag = 'a command';                  text = 'claude --resume 0000-demo-session';      want = 'claude --resume 0000-demo-session' },
    @{ tag = 'spaces around (trimmed)';    text = '   padded text   ';                      want = 'padded text' },
    @{ tag = 'non-ASCII text';             text = $accents;                                 want = $accents },
    @{ tag = 'shell characters';           text = 'a "quoted" ''x'' ; & | $x `` > < ( )';    want = 'a "quoted" ''x'' ; & | $x `` > < ( )' },
    @{ tag = 'brackets balanced';          text = 'echo [1] [[2]] done';                    want = 'echo [1] [[2]] done' },
    @{ tag = 'a long text (3000 chars)';   text = ('x' * 3000);                             want = ('x' * 3000) }
)
$blocked = @(
    @{ tag = 'empty text';                 text = '' },
    @{ tag = 'a tab inside';               text = "a`tb" },
    @{ tag = 'an ESC character inside';    text = "a$([char]27)31mb" },
    @{ tag = 'a Ctrl+C character inside';  text = "a$([char]3)b" },
    @{ tag = 'a DEL character inside';     text = "a$([char]127)b" },
    @{ tag = 'a right-to-left override';   text = "ls $([char]0x202E)txt.exe" },
    @{ tag = 'a zero-width space';         text = "ls$([char]0x200B)-la" },
    @{ tag = 'Unicode tag characters';     text = "claude $([char]0xDB40)$([char]0xDC41)$([char]0xDB40)$([char]0xDC42)" }
)
$lines = @()
foreach ($c in $cases) { $lines += ('__copy[' + $c.text + ']') }
foreach ($c in $blocked) { $lines += ('__copy[' + $c.text + ']') }
$lines += '_copy[disabled text, must not copy]'
$lines += 'plain line'
$linkPathLine = $lines.Count
$lines += '__link[C:\Stdoer\demo\note [1].txt]'
$linkUrlLine = $lines.Count
$lines += '__link[  https://example.com/path?a=1&b=2  ]'
$lines += ''
$original = ($lines -join "`n")
[IO.File]::WriteAllText($doc, $original, (New-Object Text.UTF8Encoding $false))

$bad = 0
function Verdict([string]$name, [bool]$ok, [string]$detail = '') {
    if (-not $ok) { $script:bad++ }
    Write-Host ("{0,-72} {1}" -f $name, $(if ($ok) { 'OK' } else { "BAD  $detail" }))
}
$sentinel = 'STDOER-TEST-SENTINEL'
function Clip { try { [Windows.Forms.Clipboard]::GetText() } catch { '' } }
function SetClip([string]$t) { [Windows.Forms.Clipboard]::SetText($t) }

try {
    Npp-Open @($doc) -Log $log          # note: NO STDOER_NO_SHELL: the real clipboard is written
    $d = Npp-Documents | Where-Object { $_.Path -eq $doc }
    Npp-Activate $d.Index
    [void](Sci 4003 0 -1)
    Start-Sleep -Milliseconds 400
    function LineStart([int]$line) { [int](Sci 2167 $line) }
    function ByteOffset([int]$line, [string]$needle, [int]$shift = 0) {
        $i = $lines[$line].IndexOf($needle)
        (LineStart $line) + [Text.Encoding]::UTF8.GetByteCount($lines[$line].Substring(0, $i)) + $shift
    }
    function PointOf([int64]$pos) { @([int](Sci 2164 0 $pos), [int](Sci 2165 0 $pos)) }
    function Click([int]$x, [int]$y, [int]$keys = 0) {
        $lp = Npp-LParamMouse $x $y
        [void][NppT]::SendMessage($script:VNpp, 0x0200, [IntPtr]0, $lp)
        [void][NppT]::SendMessage($script:VNpp, 0x0201, [IntPtr](1 -bor $keys), $lp)
        [void][NppT]::SendMessage($script:VNpp, 0x0202, [IntPtr]$keys, $lp)
    }
    function ClickCopy([int]$line, [int]$keys = 0) { $p = PointOf (ByteOffset $line 'copy[' 1); Click ($p[0] + 2) ($p[1] + 4) $keys }
    # waits for the clipboard to stop being the sentinel (up to 2 s)
    function WaitClip { for ($i = 0; $i -lt 25; $i++) { $t = Clip; if ($t -ne $sentinel) { return $t }; Start-Sleep -Milliseconds 80 }; return $sentinel }

    Write-Host '--- a click copies the text'
    for ($i = 0; $i -lt $cases.Count; $i++) {
        SetClip $sentinel
        ClickCopy $i
        $got = WaitClip
        Verdict "click: $($cases[$i].tag)" ($got -ceq $cases[$i].want) ("got [" + $got.Substring(0, [Math]::Min(60, $got.Length)) + "]")
        Start-Sleep -Milliseconds 300
    }

    Write-Host '--- the right-click menu''s Copy'
    $items = $null
    SetClip $sentinel
    $items = Npp-ContextMenu ((LineStart 0) + 3) -Choose -Down 1
    $got = WaitClip
    Verdict 'menu Copy (__copy[]): the text is on the clipboard' ($got -ceq $cases[0].want) "got [$got]"
    Start-Sleep -Milliseconds 300
    SetClip $sentinel
    $items = Npp-ContextMenu ((LineStart $linkPathLine) + 3) -Choose -Down 4
    $got = WaitClip
    Verdict 'menu Copy path (__link[path]): the path is on the clipboard' ($got -ceq 'C:\Stdoer\demo\note [1].txt') "got [$got]"
    Start-Sleep -Milliseconds 300
    SetClip $sentinel
    $items = Npp-ContextMenu ((LineStart $linkUrlLine) + 3) -Choose -Down 3
    $got = WaitClip
    Verdict 'menu Copy URL (__link[url]): the trimmed URL is on the clipboard' ($got -ceq 'https://example.com/path?a=1&b=2') "got [$got]"
    Start-Sleep -Milliseconds 300

    Write-Host '--- clicks that must leave the clipboard alone'
    for ($j = 0; $j -lt $blocked.Count; $j++) {
        $line = $cases.Count + $j
        SetClip $sentinel
        ClickCopy $line
        Start-Sleep -Milliseconds 700
        Verdict "click: $($blocked[$j].tag) -> not copied" ((Clip) -ceq $sentinel) ("clipboard: [" + (Clip) + "]")
        Start-Sleep -Milliseconds 1700    # let the notice go away
    }
    SetClip $sentinel
    ClickCopy 0 4                          # Shift + click: it is selecting
    Start-Sleep -Milliseconds 700
    Verdict 'Shift + click -> not copied' ((Clip) -ceq $sentinel)
    $p = PointOf (ByteOffset 0 '__copy[' 0)
    Click ($p[0] + 2) ($p[1] + 4)          # on the "__": not the clickable zone
    Start-Sleep -Milliseconds 700
    Verdict 'click on the "__" -> not copied' ((Clip) -ceq $sentinel)
    ClickCopy ($cases.Count + $blocked.Count)   # the disabled one
    Start-Sleep -Milliseconds 700
    Verdict 'click on a disabled link (_copy[) -> not copied' ((Clip) -ceq $sentinel)
    $p = PointOf (ByteOffset ($cases.Count + $blocked.Count + 1) 'plain' 1)
    Click ($p[0] + 2) ($p[1] + 4)          # on plain text
    Start-Sleep -Milliseconds 500
    Verdict 'click on plain text -> not copied' ((Clip) -ceq $sentinel)

    Verdict 'the document did not change' ((SciText) -ceq $original)
    $logLines = if (Test-Path $log) { @(Get-Content $log) } else { @() }
    Verdict 'the log mentions no errors' (@($logLines | Where-Object { $_ -match 'error|exception' }).Count -eq 0)
    Verdict 'nothing was opened by any click' (@($logLines | Where-Object { $_ -match '^open:' }).Count -eq 0)
}
finally {
    if ($saved -ne $null) { [Windows.Forms.Clipboard]::SetText($saved) } else { [Windows.Forms.Clipboard]::Clear() }
    Npp-Close
}
Write-Host "SUMMARY: $bad failures"
if ($bad -gt 0) { exit 1 }
