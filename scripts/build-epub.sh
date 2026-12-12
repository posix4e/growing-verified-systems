#!/usr/bin/env bash
# Build dist/book.epub from the chapters listed in book.json, in order.
# Usage: scripts/build-epub.sh [version-label]
set -euo pipefail
cd "$(dirname "$0")/.."

label="${1:-$(date -u +%Y-%m-%d)}"
title="$(jq -r .title book.json)"
subtitle="$(jq -r '.subtitle // empty' book.json)"
files=()
while IFS= read -r f; do files+=("$f"); done < <(jq -r '.chapters[].file' book.json)

mkdir -p dist
# Kindle names personal documents by EPUB title; put the version in it so
# successive deliveries are easy to tell apart (and to delete old ones).
pandoc "${files[@]}" \
  --from markdown \
  --to epub3 \
  --toc --toc-depth=2 \
  --split-level=1 \
  --resource-path=.:chapters \
  --metadata title="$title ($label)" \
  --metadata subtitle="$subtitle" \
  --metadata author="posix4e" \
  --metadata lang=en-US \
  --output dist/book.epub

echo "Built dist/book.epub ($title, $label)"
