# Verifies the folding with { } of the stdoer lexer: opens in the portable Notepad++ each
# tests\braces\*.stdoer, forces full coloring and compares the fold level
# (SCI_GETFOLDLEVEL) of EVERY line with tests\braces\<case>.expected.
#
# Usage (from the stdoer folder):   .\tests\check-braces.ps1
#
# Format of .expected (one line of text, one token per document line):
#   <depth>[H]     depth = level - 1024; H = fold header (it can be folded).
# The expected values are worked out by hand from the rules (src\Braces.h), not taken from
# the program's output. A document without matched braces keeps Python's levels
# (in a document without indentation, all 0).
#
# - Uses ONLY the portable Notepad++ (npp-portable), with -multiInst -nosession.
# - No document is modified (it works on copies in build\braces\).

$ErrorActionPreference = 'Stop'
$script:Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'npp-tools.ps1')

$work = Join-Path $Root 'build\braces'
$SCI_GETLINECOUNT = 2154; $SCI_GETFOLDLEVEL = 2223; $SCI_COLOURISE = 4003

if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
$cases = @(Get-ChildItem (Join-Path $Root 'tests\braces') -Filter *.stdoer | Sort-Object Name)
$files = @()
foreach ($f in $cases) {
    $base = [IO.Path]::GetFileNameWithoutExtension($f.Name)
    $copy = Join-Path $work $f.Name
    Copy-Item $f.FullName $copy
    $exp = (Get-Content (Join-Path $Root "tests\braces\$base.expected") -Raw).Trim()
    $files += [pscustomobject]@{ Base = $base; Path = $copy; Expected = $exp }
}

function Fmt([int]$v) {
    $s = [string](($v -band 0xFFF) - 1024)
    if ($v -band 0x2000) { $s += 'H' }
    $s
}

$ok = 0; $bad = 0
$report = New-Object 'System.Collections.Generic.List[string]'
$report.Add("Braces check - " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
try {
    Npp-Open ($files | ForEach-Object { $_.Path })
    $docs = Npp-Documents
    Write-Host "Open documents: $($docs.Count) (expected $($files.Count))"
    foreach ($a in $files) {
        $tab = $docs | Where-Object { $_.Path -eq $a.Path } | Select-Object -First 1
        if ($null -eq $tab) { throw "Document not opened: $($a.Path)" }
        Npp-Activate $tab.Index
        [void](Sci $SCI_COLOURISE 0 -1)
        $lexer = SciLexerName
        $lineCount = Sci $SCI_GETLINECOUNT
        $got = @(); for ($k = 0; $k -lt $lineCount; $k++) { $got += (Fmt ([int](Sci $SCI_GETFOLDLEVEL $k))) }
        $actual = $got -join ' '
        $good = ($actual -eq $a.Expected) -and ($lexer -eq 'stdoer')
        $state = if ($good) { 'OK' } else { 'BAD' }
        $line = "{0,-36} {1}" -f $a.Base, $state
        Write-Host $line
        $report.Add($line)
        if ($good) { $ok++ } else {
            $bad++
            $report.Add("   lexer=$lexer (expected stdoer)")
            $report.Add("   expected: $($a.Expected)")
            $report.Add("   got:      $actual")
            Write-Host "   lexer=$lexer (expected stdoer)"
            Write-Host "   expected: $($a.Expected)"; Write-Host "   got:      $actual"
        }
    }
}
finally {
    Npp-Close
}
$report.Add("SUMMARY: $ok good, $bad bad, out of $($files.Count) cases")
$report | Set-Content -Encoding utf8 (Join-Path $work 'report.txt')
Write-Host "SUMMARY: $ok good, $bad bad, out of $($files.Count) cases"
if ($bad -gt 0) { exit 1 }
