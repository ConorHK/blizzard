# shellcheck shell=bash
kindle="${KINDLE_DIR:-/run/media/$USER/Kindle}/documents"

if [ $# -eq 0 ]; then
  echo "usage: kindle-send BOOK.epub..." >&2
  exit 1
fi

if [ ! -d "$kindle" ]; then
  echo "Kindle not mounted at $kindle" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for epub in "$@"; do
  name=$(basename "${epub%.*}")
  echo "converting: $name"
  ebook-convert "$epub" "$tmp/$name.azw3" >/dev/null
  cp "$tmp/$name.azw3" "$kindle/"
done

sync
echo "copied $# book(s) to $kindle"
