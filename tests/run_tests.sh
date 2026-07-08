#!/usr/bin/env bash
# =============================================================================
# Test harness for sort.sh
#
# Two kinds of tests:
#   1. Unit tests   — pure helper functions are extracted from sort.sh and
#                     exercised directly (sanitize_filename, harden_ntfs_component,
#                     _extract_tag).
#   2. Integration  — real fixtures are generated with ffmpeg and routed through
#                     `sort.sh --dry-run`, asserting the contents of dry-run.txt.
#                     The 100 MB metadata threshold is lowered via the
#                     SORT_SIZE_THRESHOLD env var so tiny fixtures still exercise
#                     the metadata / conflict / unsupported paths.
#
# Usage: tests/run_tests.sh
# Requires: bash 4+, ffprobe/ffmpeg (skips integration tests if ffmpeg absent).
# =============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SORT="$SCRIPT_DIR/../sort.sh"

PASS=0
FAIL=0

assert_eq() { # $1=actual $2=expected $3=label
  if [[ "$1" == "$2" ]]; then
    (( PASS++ ))
  else
    (( FAIL++ ))
    printf 'FAIL: %s\n      expected: [%s]\n      actual:   [%s]\n' "$3" "$2" "$1"
  fi
}

assert_contains() { # $1=haystack $2=needle $3=label
  if [[ "$1" == *"$2"* ]]; then
    (( PASS++ ))
  else
    (( FAIL++ ))
    printf 'FAIL: %s\n      expected to contain: [%s]\n      in:\n%s\n' "$3" "$2" "$1"
  fi
}

assert_not_contains() { # $1=haystack $2=needle $3=label
  if [[ "$1" != *"$2"* ]]; then
    (( PASS++ ))
  else
    (( FAIL++ ))
    printf 'FAIL: %s\n      expected NOT to contain: [%s]\n      in:\n%s\n' "$3" "$2" "$1"
  fi
}

# Pull a single function definition out of sort.sh so it can be sourced without
# running the script's main body. Assumes one-line `name() {` ... top-level `}`.
extract_fn() {
  awk -v fn="$1" 'index($0, fn"() {")==1 {p=1} p{print} p && $0=="}"{exit}' "$SORT"
}

# ---------------------------------------------------------------------------
# Unit tests
# ---------------------------------------------------------------------------

eval "$(extract_fn sanitize_filename)"
eval "$(extract_fn harden_ntfs_component)"
eval "$(extract_fn _extract_tag)"

echo "== sanitize_filename (HiFi_NTFS) =="
san() { sanitize_filename "$1"; printf '%s' "$SANITIZED_RESULT"; }
assert_eq "$(san '/')"    $'\xe2\x88\x95' "forward slash -> U+2215"
assert_eq "$(san 'a\b')"  'ab'            "backslash removed"
assert_eq "$(san '<')"    $'\xef\xbc\x9c' "less-than -> U+FF1C"
assert_eq "$(san '>')"    $'\xef\xbc\x9e' "greater-than -> U+FF1E"
assert_eq "$(san ':')"    '_'             "colon -> underscore"
assert_eq "$(san '*')"    $'\xe2\x9c\xb1' "asterisk -> U+2731"
assert_eq "$(san '?')"    $'\xef\xbc\x9f' "question mark -> U+FF1F"
assert_eq "$(san '|')"    $'\xe2\x8f\x90' "pipe -> U+23D0"
assert_eq "$(san '"a')"   $'\xe2\x80\x9ca' "open quote at start"
assert_eq "$(san 'a"')"   $'a\xe2\x80\x9d' "close quote at end"
assert_eq "$(san 'a"b')"  $'a\xef\xbc\x82b' "other quote between alnum"
assert_eq "$(san $'ctl\x01x')" 'ctl_x'    "control char -> underscore"

echo "== harden_ntfs_component =="
hrd() { harden_ntfs_component "$1"; printf '%s' "$HARDENED_RESULT"; }
assert_eq "$(hrd 'Book Title. ')" 'Book Title' "trailing dot+space stripped"
assert_eq "$(hrd 'Series...')"    'Series'     "trailing dots stripped"
assert_eq "$(hrd 'CON')"          'CON_'       "reserved CON defused"
assert_eq "$(hrd 'con')"          'con_'       "reserved lowercase defused"
assert_eq "$(hrd 'COM3')"         'COM3_'      "reserved COM3 defused"
assert_eq "$(hrd 'PRN.txt')"      'PRN.txt_'   "reserved with extension defused"
assert_eq "$(hrd 'Console')"      'Console'    "non-reserved prefix left intact"
assert_eq "$(hrd '..  ')"         '_'          "empty component -> underscore"

echo "== _extract_tag (multi-value / fallback) =="
J='{"format":{"tags":{"artist":"Author A, Author B","title":"Hello, World","name2":"Sanderson, Brandon","spaced":"  Trim Me  ","ARTIST":"Fallback"}}}'
assert_eq "$(_extract_tag "$J" artist)"       'Author A, Author B' "comma multi-value kept intact"
assert_eq "$(_extract_tag "$J" title)"        'Hello, World'       "comma in title not split"
assert_eq "$(_extract_tag "$J" name2)"        'Sanderson, Brandon' "Last, First kept intact"
assert_eq "$(_extract_tag "$J" spaced)"       'Trim Me'            "surrounding whitespace trimmed"
assert_eq "$(_extract_tag "$J" missing ARTIST)" 'Fallback'         "falls back to next key"
assert_eq "$(_extract_tag "$J" nope)"         ''                   "missing key -> empty"

# ---------------------------------------------------------------------------
# Integration tests (dry-run routing)
# ---------------------------------------------------------------------------

if ! command -v ffmpeg &>/dev/null; then
  echo "== integration: SKIPPED (ffmpeg not found) =="
else
  echo "== integration (dry-run routing) =="
  mk() { # $1=path $2=artist $3=series $4=title  (empty arg => omit tag)
    local args=(-v error -f lavfi -i "sine=frequency=440:duration=1")
    [[ -n "$2" ]] && args+=(-metadata "artist=$2")
    [[ -n "$3" ]] && args+=(-metadata "series=$3")
    [[ -n "$4" ]] && args+=(-metadata "title=$4")
    mkdir -p "$(dirname "$1")"
    ffmpeg "${args[@]}" "$1" -y &>/dev/null
  }

  # (A) Small file, default threshold -> unsorted (preserves relative path).
  IN=$(mktemp -d); OUT=$(mktemp -d)
  mk "$IN/sub/small.mp3" "" "" ""
  "$SORT" --input "$IN" --output "$OUT" --dry-run &>/dev/null
  A=$(cat "$OUT/dry-run.txt")
  assert_contains "$A" "unsorted/sub/small.mp3" "(A) small file routed to unsorted"

  # (B) Metadata routing with threshold lowered so the tiny file is "large".
  IN=$(mktemp -d); OUT=$(mktemp -d)
  mk "$IN/book.mp3" "Brandon Sanderson" "Mistborn" "The Final Empire"
  SORT_SIZE_THRESHOLD=1 "$SORT" --input "$IN" --output "$OUT" --dry-run &>/dev/null
  B=$(cat "$OUT/dry-run.txt")
  assert_contains "$B" "Brandon Sanderson/Mistborn/The Final Empire/book.mp3" "(B) sorted by metadata"

  # (C) Two identically-tagged files with the same basename -> conflict.
  IN=$(mktemp -d); OUT=$(mktemp -d)
  mk "$IN/d1/dup.mp3" "Author X" "Series Y" "Title Z"
  mk "$IN/d2/dup.mp3" "Author X" "Series Y" "Title Z"
  SORT_SIZE_THRESHOLD=1 "$SORT" --input "$IN" --output "$OUT" --dry-run &>/dev/null
  C=$(cat "$OUT/dry-run.txt")
  assert_contains "$C" "Author X/Series Y/Title Z/dup.mp3" "(C) conflict target listed"
  # Source ordering depends on find() traversal, so assert on both independently.
  assert_contains "$C" "d1/dup.mp3" "(C) conflicting source d1 listed"
  assert_contains "$C" "d2/dup.mp3" "(C) conflicting source d2 listed"

  # (D) Audio file missing required tags -> unsupported.
  IN=$(mktemp -d); OUT=$(mktemp -d)
  mk "$IN/notags.mp3" "" "" "Only A Title"   # no artist/series
  SORT_SIZE_THRESHOLD=1 "$SORT" --input "$IN" --output "$OUT" --dry-run &>/dev/null
  D=$(cat "$OUT/dry-run.txt")
  assert_contains "$D" "unsupported/notags.mp3" "(D) missing-metadata file -> unsupported"
fi

# ---------------------------------------------------------------------------
echo ""
echo "-----------------------------------"
echo "Passed: $PASS   Failed: $FAIL"
[[ $FAIL -eq 0 ]] && { echo "ALL TESTS PASSED"; exit 0; } || { echo "SOME TESTS FAILED"; exit 1; }
