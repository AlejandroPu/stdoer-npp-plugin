# Test of "Open PowerShell here" FOR REAL: it starts a real terminal window for a moment.
#
# Usage (from the stdoer folder):   .\tests\test-terminal.ps1 [-Fallback]
#   (-Fallback sets STDOER_NO_WT, so the plugin skips Windows Terminal and opens the plain
#   PowerShell window it falls back to.)
#
# The other tests run with STDOER_NO_SHELL (the plugin only logs the folder it WOULD start in).
# This one chooses the menu item for real, in the portable Notepad++, on a link to a folder whose
# name has characters that mean something to a command line ( ; & [ ] $( ) ), and then checks,
# on the process that appeared:
#   - it is Windows PowerShell and its WORKING DIRECTORY is that folder (read from the process);
#   - its command line is fixed text: it does not contain the folder name anywhere;
#   - (without -Fallback) it runs inside Windows Terminal.
# It only closes what it started: the new terminal window (found by comparing the windows before
# and after) and the shell whose working directory is the test folder. Nothing else is touched.
# The folder is made up, inside build\terminal\. Nothing is saved.

param([switch]$Fallback)
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'npp-tools.ps1')

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class TermT {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("ntdll.dll")] static extern int NtQueryInformationProcess(IntPtr h, int cls, ref PBI pbi, int len, out int ret);
    [StructLayout(LayoutKind.Sequential)] struct PBI { public IntPtr ExitStatus, PebBaseAddress, AffinityMask, BasePriority, UniqueProcessId, ParentPid; }
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, int n, out IntPtr r);
    // Visible top-level windows whose class is "CASCADIA_HOSTING_WINDOW_CLASS" (Windows Terminal) or "ConsoleWindowClass".
    public static List<long> TerminalWindows() {
        var r = new List<long>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            var c = new StringBuilder(80); GetClassName(h, c, 80);
            string k = c.ToString();
            if (k == "CASCADIA_HOSTING_WINDOW_CLASS" || k == "ConsoleWindowClass") r.Add((long)h);
            return true; }, IntPtr.Zero);
        return r;
    }
    // Current directory of a 64-bit process of the same user (read from its PEB), or null.
    public static string Cwd(int pid) {
        IntPtr h = OpenProcess(0x0410, false, pid);   // QUERY_INFORMATION | VM_READ
        if (h == IntPtr.Zero) return null;
        try {
            PBI pbi = new PBI(); int n;
            if (NtQueryInformationProcess(h, 0, ref pbi, Marshal.SizeOf(typeof(PBI)), out n) != 0) return null;
            byte[] b = new byte[8]; IntPtr got;
            if (!ReadProcessMemory(h, (IntPtr)((long)pbi.PebBaseAddress + 0x20), b, 8, out got)) return null;   // PEB.ProcessParameters
            long pp = BitConverter.ToInt64(b, 0);
            byte[] us = new byte[16];
            if (!ReadProcessMemory(h, (IntPtr)(pp + 0x38), us, 16, out got)) return null;                       // CurrentDirectory.DosPath
            int len = BitConverter.ToUInt16(us, 0); long buf = BitConverter.ToInt64(us, 8);
            if (len <= 0 || len > 4096) return null;
            byte[] s = new byte[len];
            if (!ReadProcessMemory(h, (IntPtr)buf, s, len, out got)) return null;
            return Encoding.Unicode.GetString(s);
        } finally { CloseHandle(h); }
    }
}
'@

$work = Join-Path $Root 'build\terminal'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
$marker = 'stdoer-term-test-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$folder = Join-Path $work ($marker + ' ;& [1] $(x)')
New-Item -ItemType Directory $folder | Out-Null
[IO.File]::WriteAllText((Join-Path $folder 'note.txt'), "made up`n", (New-Object Text.UTF8Encoding $false))
$doc = Join-Path $work 'terminal.stdoer'; $log = Join-Path $work 'terminal.log'
$lines = @("folder: __link[$folder]", "file in it: __link[$folder\note.txt]", '')
[IO.File]::WriteAllText($doc, ($lines -join "`n"), (New-Object Text.UTF8Encoding $false))

$bad = 0
function Verdict([string]$name, [bool]$ok, [string]$detail = '') {
    if (-not $ok) { $script:bad++ }
    Write-Host ("{0,-76} {1}" -f $name, $(if ($ok) { 'OK' } else { "BAD  $detail" }))
}
function ShellPids { @(Get-Process -Name powershell, pwsh, cmd -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) }
function SameFolder([string]$a, [string]$b) { $a -and $b -and ($a.TrimEnd('\') -ieq $b.TrimEnd('\')) }

# Starts the terminal through the real menu and returns the shell processes that showed up with
# the test folder as working directory.
function Run-Case([int]$line, [string]$what) {
    $beforePids = ShellPids
    $beforeWin = [TermT]::TerminalWindows()
    $pos = (Sci 2167 $line) + $lines[$line].IndexOf('__link[') + 3     # on the link (the labels are ASCII)
    [void](Npp-ContextMenu $pos -Choose -Down 3)       # "Open PowerShell here" (the third item)
    $mine = @()
    for ($i = 0; $i -lt 60 -and $mine.Count -eq 0; $i++) {
        Start-Sleep -Milliseconds 250
        foreach ($id in (ShellPids | Where-Object { $_ -notin $beforePids })) {
            $cwd = [TermT]::Cwd($id)
            if (SameFolder $cwd $folder) { $mine += $id }
        }
    }
    $newWin = @([TermT]::TerminalWindows() | Where-Object { $_ -notin $beforeWin })
    return [pscustomobject]@{ Pids = $mine; NewWindows = $newWin; What = $what }
}
# Closes only what this case started: its new window(s) and its shell(s).
function Cleanup($case) {
    foreach ($w in $case.NewWindows) { [void][TermT]::PostMessage([IntPtr]$w, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) }   # WM_CLOSE
    Start-Sleep -Milliseconds 1500
    foreach ($id in $case.Pids) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 800
}

try {
    $env = @{}
    if ($Fallback) { $env['STDOER_NO_WT'] = '1' }
    Npp-Open @($doc) -Log $log -Env $env           # no STDOER_NO_SHELL: the terminal is REALLY started
    $d = Npp-Documents | Where-Object { $_.Path -eq $doc }
    Npp-Activate $d.Index
    [void](Sci 4003 0 -1)
    Start-Sleep -Milliseconds 500

    foreach ($case in @(@{ line = 0; what = 'link to the folder' }, @{ line = 1; what = 'link to a file inside the folder' })) {
        Write-Host "--- $($case.what)"
        $r = Run-Case $case.line $case.what
        Verdict 'a PowerShell appeared, with the folder as its working directory' ($r.Pids.Count -ge 1) "windows: $($r.NewWindows -join ',')"
        foreach ($id in $r.Pids) {
            $wmi = Get-CimInstance Win32_Process -Filter "ProcessId=$id"
            $parent = Get-Process -Id $wmi.ParentProcessId -ErrorAction SilentlyContinue
            Verdict '   the process is Windows PowerShell' ($wmi.Name -ieq 'powershell.exe')
            Verdict '   its command line is fixed text: the folder name is not in it' (-not ($wmi.CommandLine -like "*$marker*") -and -not ($wmi.CommandLine -like '*;&*')) $wmi.CommandLine
            if ($Fallback) {
                Verdict '   (-Fallback) it was started directly, not through Windows Terminal' (($parent -eq $null) -or ($parent.Name -notmatch 'WindowsTerminal|OpenConsole|wt')) ("parent: " + $parent.Name)
            } else {
                Verdict '   it runs inside Windows Terminal' (($parent -ne $null) -and ($parent.Name -match 'OpenConsole|WindowsTerminal')) ("parent: " + $parent.Name)
            }
        }
        Verdict '   a new terminal window appeared (and it is the one that will be closed)' ($r.NewWindows.Count -ge 1) 'no new window: a tab may have been added to an existing one; it will NOT be closed'
        Cleanup $r
        Verdict '   after closing it, no shell is left in the test folder' (@($r.Pids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue }).Count -eq 0)
    }
    $logLines = if (Test-Path $log) { @(Get-Content $log) } else { @() }
    Verdict 'the plugin log says which terminal it started' (@($logLines | Where-Object { $_ -match '^terminal: started' }).Count -ge 2) ($logLines -join ' | ')
    Verdict 'the log mentions no errors' (@($logLines | Where-Object { $_ -match 'error|exception|no terminal could be started' }).Count -eq 0)
}
finally {
    Npp-Close
}
Write-Host "SUMMARY: $bad failures"
if ($bad -gt 0) { exit 1 }
