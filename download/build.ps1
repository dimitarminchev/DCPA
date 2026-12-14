# Builds the e-books (EPUB, PDF, MOBI) for both languages into this folder (./download).
# Requires Pandoc and Calibre:
#   winget install JohnMacFarlane.Pandoc
#   winget install calibre.calibre
# Usage: pwsh ./download/build.ps1 [-Languages bg,en]

param([string[]]$Languages = @('bg', 'en'))

$ErrorActionPreference = 'Stop'
$out = $PSScriptRoot
$root = Split-Path $out -Parent

function Find-Tool([string]$name, [string[]]$candidates) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw "$name not found. Install it first (see the top of build.ps1)."
}

$pandoc = Find-Tool 'pandoc' @("$env:LOCALAPPDATA\Pandoc\pandoc.exe", "$env:ProgramFiles\Pandoc\pandoc.exe")
$ebookConvert = Find-Tool 'ebook-convert' @("$env:ProgramFiles\Calibre2\ebook-convert.exe")
$meta = @{
    bg = @{
        Title       = 'Разработка на мултиплатформени приложения'
        Author      = 'Димитър Минчев'
        Publisher   = 'Бургаски свободен университет'
        Description = 'Учебно пособие, което представя Microsoft технологиите за разработка на мултиплатформени приложения: Universal Windows Platform (UWP), Xamarin.Forms, WinUI и .NET MAUI. Всяка глава съдържа история на технологията, инсталация на средата за разработка и примерни приложения с изходен код.'
        Toc         = 'Съдържание'
    }
    en = @{
        Title       = 'Developing Cross-Platform Apps'
        Author      = 'Dimitar Minchev'
        Publisher   = 'Burgas Free University'
        Description = 'A tutorial on Microsoft technologies for developing cross-platform applications: Universal Windows Platform (UWP), Xamarin.Forms, WinUI and .NET MAUI. Each chapter covers the history of the technology, setting up the development environment and sample applications with source code.'
        Toc         = 'Contents'
    }
}
$isbn = @{ pdf = '978-619-7126-66-2'; mobi = '978-619-7126-67-9'; epub = '978-619-7126-68-6' }

$css = @'
body { font-family: serif; line-height: 1.45; }
h1, h2, h3, h4 { font-family: sans-serif; page-break-after: avoid; }
h1 { page-break-before: always; }
img { max-width: 100%; height: auto; }
pre, code { font-family: "Consolas", "DejaVu Sans Mono", monospace; font-size: 0.85em; }
pre { background: #f5f5f5; border: 1px solid #ddd; padding: 0.5em; white-space: pre-wrap; word-wrap: break-word; }
table { border-collapse: collapse; margin: 0.5em 0; }
th, td { border: 1px solid #ccc; padding: 0.25em 0.5em; }
.hint { border-left: 4px solid #888; background: #f7f7f7; padding: 0.2em 0.8em; margin: 1em 0; }
.hint.info { border-color: #3884ff; background: #eef5ff; }
.hint.tip { border-color: #26b27a; background: #ebf8f1; }
.hint.danger { border-color: #e0383e; background: #fdeeee; }
.hint.warning { border-color: #f5a623; background: #fff6e6; }
'@

# Resolves a link target written in a page in folder $dir to a path from the language folder.
function Resolve-BookPath([string]$dir, [string]$target) {
    if ($target.StartsWith('/')) { $parts = @() } else { $parts = @($dir -split '/' | Where-Object { $_ }) }
    foreach ($p in ($target.TrimStart('/') -split '/')) {
        if ($p -eq '..') { if ($parts.Count) { $parts = @($parts | Select-Object -SkipLast 1) } }
        elseif ($p -and $p -ne '.') { $parts += $p }
    }
    return ($parts -join '/')
}

# Id of the first heading of a page, used for links between pages.
function Get-PageId([string]$path) {
    return 'page-' + ([regex]::Replace(($path -replace '\.md$', ''), '[^A-Za-z0-9]+', '-')).Trim('-')
}

# Converts one GitBook page so it fits into the combined book:
# headings are nested by the page's level in SUMMARY.md, {% hint %} blocks become styled divs,
# images get paths from the language folder and links to other pages point inside the book.
function Convert-Page([string]$text, [string]$path, [int]$level, [string]$title) {
    $dir = (Split-Path $path -Parent) -replace '\\', '/'
    $lines = New-Object Collections.Generic.List[string]
    $inCode = $false; $inHint = $false; $first = $true
    foreach ($line in ($text -split "`r?`n")) {
        if ($line -match '^\s*(```|~~~)') { $inCode = -not $inCode; $lines.Add($line); continue }
        if ($inCode) { $lines.Add($line); continue }
        if ($line -match "^\s*\{%\s*hint\s+style\s*=\s*['""](\w+)['""]\s*%\}\s*$") {
            $lines.Add(''); $lines.Add("::: {.hint .$($Matches[1])}"); $inHint = $true; continue
        }
        if ($line -match '^\s*\{%\s*endhint\s*%\}\s*$') { $lines.Add(':::'); $lines.Add(''); $inHint = $false; continue }
        if ($line -match '^(#{1,6})\s+(.*?)\s*$') {
            if ($inHint) { $lines.Add("**$($Matches[2])**"); continue }
            $heading = $Matches[2]
            if ($first) {
                if ($level -eq 0) { $heading = $title }
                $lines.Add(('#' * [Math]::Min(6, $Matches[1].Length + $level)) + " $heading {#$(Get-PageId $path)}")
                $first = $false
                continue
            }
            $lines.Add(('#' * [Math]::Min(6, $Matches[1].Length + $level)) + " $heading")
            continue
        }
        $lines.Add($line)
    }
    $text = $lines -join "`n"
    # Images from this folder on GitHub (e.g. the covers) are taken from the local copy.
    $text = [regex]::Replace($text, '!\[([^\]]*)\]\(https://github\.com/dimitarminchev/DCPA/raw/[^/]+/download/([^)\s]+)\)', {
            param($m) "![$($m.Groups[1].Value)]($((Join-Path $out $m.Groups[2].Value) -replace '\\', '/'))" })
    $text = [regex]::Replace($text, '!\[([^\]]*)\]\((?!https?:|[A-Za-z]:)([^)\s]+)\)', {
            param($m) "![$($m.Groups[1].Value)]($(Resolve-BookPath $dir $m.Groups[2].Value))" })
    $text = [regex]::Replace($text, '(?<!!)\[([^\]]*)\]\((?!https?:|mailto:|#)([^)\s#]+\.md)(#[^)\s]*)?\)', {
            param($m) "[$($m.Groups[1].Value)](#$(Get-PageId (Resolve-BookPath $dir $m.Groups[2].Value)))" })
    return $text
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) "dcpa-build-$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)
$cssFile = Join-Path $tmp 'book.css'
[IO.File]::WriteAllText($cssFile, $css, $utf8)

try {
    foreach ($lang in $Languages) {
        $m = $meta[$lang]
        if (-not $m) { throw "Unknown language: $lang" }
        $src = Join-Path $root $lang
        $cover = Join-Path $out "${lang}_cover.png"
        Write-Host "== $lang =="

        # Assemble one Markdown document in the order of SUMMARY.md.
        $parts = New-Object Collections.Generic.List[string]
        $indents = New-Object Collections.Generic.List[int]
        foreach ($line in Get-Content (Join-Path $src 'SUMMARY.md') -Encoding UTF8) {
            if ($line -notmatch '^(\s*)\*\s+\[(.+?)\]\((.+?\.md)\)\s*$') { continue }
            $indent, $title, $path = $Matches[1].Length, $Matches[2].Trim(), $Matches[3]
            while ($indents.Count -and $indents[$indents.Count - 1] -ge $indent) { $indents.RemoveAt($indents.Count - 1) }
            $indents.Add($indent)
            $text = Get-Content (Join-Path $src $path) -Raw -Encoding UTF8
            $parts.Add((Convert-Page $text $path ($indents.Count - 1) $title))
        }
        $md = Join-Path $tmp "$lang.md"
        [IO.File]::WriteAllText($md, ($parts -join "`n`n"), $utf8)

        $common = @(
            '--from', 'commonmark_x-implicit_figures', '--toc', '--toc-depth=3', '--split-level=1',
            '--resource-path', $src, '--css', $cssFile,
            '--metadata', "title=$($m.Title)", '--metadata', "author=$($m.Author)",
            '--metadata', "lang=$lang", '--metadata', "publisher=$($m.Publisher)",
            '--metadata', "description=$($m.Description)", '--metadata', "toc-title=$($m.Toc)",
            '--metadata', 'rights=CC BY-NC-SA 4.0', '--metadata', "date=$(Get-Date -Format yyyy)",
            '--epub-cover-image', $cover
        )

        # The EPUB carries its own ISBN; PDF and MOBI are converted from an EPUB with their ISBN.
        foreach ($fmt in 'epub', 'pdf', 'mobi') {
            $target = Join-Path $out "${lang}_book.$fmt"
            $epub = if ($fmt -eq 'epub') { $target } else { Join-Path $tmp "$lang-$fmt.epub" }
            & $pandoc $md @common '--metadata' "identifier=urn:isbn:$($isbn[$fmt])" -o $epub
            if ($LASTEXITCODE) { throw "pandoc failed for $lang $fmt" }

            if ($fmt -ne 'epub') {
                $convArgs = @($epub, $target, '--isbn', $isbn[$fmt], '--cover', $cover, '--language', $lang)
                if ($fmt -eq 'pdf') {
                    $convArgs += @('--paper-size', 'a4', '--pdf-page-numbers', '--pdf-add-toc',
                        '--pdf-serif-family', 'Cambria', '--pdf-sans-family', 'Calibri', '--pdf-mono-family', 'Consolas',
                        '--pdf-default-font-size', '16', '--pdf-mono-font-size', '13',
                        '--pdf-page-margin-left', '50', '--pdf-page-margin-right', '50',
                        '--pdf-page-margin-top', '50', '--pdf-page-margin-bottom', '50')
                }
                & $ebookConvert @convArgs | Out-Null
                if ($LASTEXITCODE) { throw "ebook-convert failed for $lang $fmt" }
            }
            Write-Host "  $target"
        }
    }
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
