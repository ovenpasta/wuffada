#!/bin/sh
# Optional: runs upstream's C and the Ada parse_number_f64 over the
# parse-number-fxx-test-data corpus and compares them.  Not part of
# strconv_tests (the corpus is several hundred megabytes).
#
#   git clone --depth 1 https://github.com/nigeltao/parse-number-fxx-test-data DATA
#   (cd ada && alr exec -- gprbuild -P wuffs_strconv_tests.gpr -XWUFFS_PROFILE=release)
#   ada/tests_strconv/corpus/run_corpus.sh DATA [path/to/wuffs]
#
# Prints, per file and for each of C and Ada: lines, mismatches with the
# corpus' expected f64, and the digest of all results; fails if the C and
# Ada outputs differ.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
data=$1
wuffs=${2:-$here/../../../wuffs}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cc -std=c99 -O2 -DWUFFS_C_FILE="\"$wuffs/release/c/wuffs-unsupported-snapshot.c\"" \
  -o "$tmp/corpus" "$here/corpus.c" -lm
cd "$data/data"
"$tmp/corpus" *.txt > "$tmp/c.txt" || true
ls *.txt | "$here/../../bin/strconv_corpus" > "$tmp/ada.txt" || true
echo "C:"; cat "$tmp/c.txt"
echo "Ada:"; cat "$tmp/ada.txt"
if cmp -s "$tmp/c.txt" "$tmp/ada.txt"; then
  echo "C and Ada agree on every line"
else
  echo "C and Ada DIFFER" >&2
  exit 1
fi
