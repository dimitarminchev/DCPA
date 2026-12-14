#!/usr/bin/env bash
# Build download/<lang>_book.{epub,pdf,mobi} (+ .7z archives) from bg/ and en/.
# Requires pandoc and Calibre (ebook-convert); 7-Zip is optional.
set -euo pipefail
cd "$(dirname "$0")/.."

SEVENZIP=$(command -v 7z || echo "/c/Program Files/7-Zip/7z.exe")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p download

for lang in ${@:-bg en}; do
  title=$(sed -n '1s/^#\s*//p' "$lang/README.md" | sed 's/\r$//; s/\s*$//')
  author=$([ "$lang" = bg ] && echo "Димитър Минчев" || echo "Dimitar Minchev")
  base="download/${lang}_book"

  pandoc lua scripts/book.lua "$lang" "$tmp/$lang.json"

  pandoc "$tmp/$lang.json" -f json -o "$base.epub" \
    --metadata title="$title" --metadata author="$author" --metadata lang="$lang" \
    --metadata rights="CC BY-NC-SA 4.0" \
    --epub-cover-image="$lang/cover.jpg" --css scripts/book.css \
    --toc --toc-depth=3 --split-level=1 --resource-path=.

  ebook-convert "$base.epub" "$base.pdf" \
    --paper-size a4 --pdf-page-numbers --pdf-add-toc \
    --pdf-page-margin-left 50 --pdf-page-margin-right 50 \
    --pdf-page-margin-top 50 --pdf-page-margin-bottom 50 \
    --pdf-serif-family "Cambria" --pdf-sans-family "Calibri" --pdf-mono-family "Consolas" \
    --pdf-default-font-size 16 --pdf-mono-font-size 13 >/dev/null

  ebook-convert "$base.epub" "$base.mobi" --mobi-file-type both >/dev/null

  if [ -x "$SEVENZIP" ] || command -v 7z >/dev/null; then
    for ext in epub pdf mobi; do
      rm -f "$base.$ext.7z"
      (cd download && "$SEVENZIP" a -t7z -mx=9 "${lang}_book.$ext.7z" "${lang}_book.$ext" >/dev/null)
    done
  fi
  ls -l "$base".*
done
