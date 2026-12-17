#!/usr/bin/env bash
# Rebuild only after editing the source SVGs. The viewer embeds the
# premultiplied PNG and does not need librsvg or ImageMagick at runtime.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rsvg-convert -o "$tmp/cards.png" office_cards.svg
rsvg-convert -o "$tmp/icons.png" office_icons.svg
rsvg-convert -o "$tmp/ranks.png" office_ranks.svg
magick "$tmp/icons.png" -size 1024x8 xc:none "$tmp/cards.png" xc:none "$tmp/ranks.png" \
    -append -channel RGB -fx 'u*u.a' +channel -strip -depth 8 "PNG32:$tmp/office.png"
test "$(magick identify -format '%wx%h' "$tmp/office.png")" = 1024x272
mv "$tmp/office.png" office.rgba
