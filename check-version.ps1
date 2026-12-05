<#
.SYNOPSIS
  Checks one version against the SemVer rules of DEVELOPPEMENT.md: the same MAJOR.MINOR.PATCH in every
  file that carries it, no version number hard-coded in tests\ (they read src\manifest.toml), and, when
  the folder is a git repository, exactly one step after the latest vX.Y.Z tag.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\check-version.ps1 0.1.0

.NOTES
  Reads only: changes no file or tag. Prints what it found and ends with "OK", or lists every mismatch
  and exits with code 1.
#>
param([Parameter(Mandatory = $true, Position = 0)][string]$Version)
Set-Location $PSScriptRoot
if ($Version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$') {
    Write-Host "'$Version' is not MAJOR.MINOR.PATCH (for example 0.1.1)."
    exit 1
}
$problems = New-Object System.Collections.Generic.List[string]
$V = '(\d+\.\d+\.\d+)'

# Every place that carries the version: file, pattern (group 1 is the version), label, first match only.
$places = @(
    @('src/manifest.toml', "^version = `"$V`"", 'version', $false),
    @('src/scripts/main.lua', "^local VERSION = `"$V`"", 'VERSION', $false),
    @('CHANGELOG.md', "^## $V ", 'top section', $true),
    @('README.md', "^- \*\*Current version:\*\* $V", 'current version', $false),
    @('DEVELOPPEMENT.md', "^\| Version \| $V ", 'version row', $false),
    @('DEVELOPPEMENT.md', "-$V\.tempest`"", 'pack command', $false)
)
foreach ($p in $places) {
    $file, $pattern, $what, $firstOnly = $p
    $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $file), [Text.Encoding]::UTF8)
    $found = @([regex]::Matches($text, $pattern, 'Multiline') | ForEach-Object { $_.Groups[1].Value })
    if ($firstOnly) { $found = @($found | Select-Object -First 1) }
    $shown = if ($found.Count) { (@($found | Sort-Object -Unique)) -join ', ' } else { '(not found)' }
    '{0,-28} {1,-18} {2}' -f $file, $what, $shown
    if (-not $found.Count -or @($found | Where-Object { $_ -ne $Version }).Count) {
        $problems.Add("$file ($what) says $shown, not $Version")
    }
}

# The tests take the version from the manifest: no number written in tests\.
foreach ($f in Get-ChildItem (Join-Path $PSScriptRoot 'tests') -File) {
    $text = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8)
    if ($text -match "(?<![\d.])$([regex]::Escape($Version))(?![\d.])") {
        $problems.Add("tests/$($f.Name) hard-codes $($Version): read the version from src/manifest.toml")
    }
}
'{0,-28} {1,-18} {2}' -f 'tests/*', 'version', 'read from src/manifest.toml'

# One step after the release before it, when this folder is a git repository with vX.Y.Z tags.
$ErrorActionPreference = 'Continue'
$tags = @(& git tag -l 'v*' 2>$null | Where-Object { $_ -match '^v\d+\.\d+\.\d+$' } |
        ForEach-Object { [version]$_.Substring(1) } | Sort-Object)
$want = [version]$Version
$before = @($tags | Where-Object { $_ -lt $want }) | Select-Object -Last 1
if ($before) {
    $next = @("$($before.Major).$($before.Minor).$($before.Build + 1)", "$($before.Major).$($before.Minor + 1).0",
              "$($before.Major + 1).0.0")
    'previous release             v{0}; the next version is {1}' -f $before, ($next -join ', ')
    if ($next -notcontains $Version) { $problems.Add("$Version is not one step after v$($before): use $($next -join ', ')") }
} elseif (-not $tags.Count) {
    'previous release             none (first version)'
}
if ($tags -contains $want) { $problems.Add("v$Version is already released: the next change takes the next version") }
$newer = @($tags | Where-Object { $_ -gt $want })
if ($newer.Count) { $problems.Add("newer tags exist: v$(($newer | ForEach-Object { "$_" }) -join ', v')") }

if ($problems.Count) {
    ''
    "Version check FAILED for ${Version}:"
    $problems | ForEach-Object { "  - $_" }
    exit 1
}
"OK: $Version is the same in every file."
