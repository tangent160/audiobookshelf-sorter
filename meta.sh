#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# meta.sh — Display extracted metadata for a single audio file
# =============================================================================

usage() {
  cat <<EOF
Usage: $(basename "$0") <audio-file>

Display all metadata extracted from an audio file using ffprobe.

EXAMPLES:
  $(basename "$0") ./book.m4b
EOF
}

if [[ $# -ne 1 ]]; then
  echo "Error: exactly one argument required." >&2
  usage >&2
  exit 1
fi

FILE="$1"

if [[ ! -f "$FILE" ]]; then
  echo "Error: file does not exist: $FILE" >&2
  exit 1
fi

if ! command -v ffprobe &>/dev/null; then
  echo "Error: ffprobe is required but not found. Install ffmpeg." >&2
  exit 1
fi

FPPROBE_TIMEOUT=30

# ---------------------------------------------------------------------------
# Extract a metadata tag from ffprobe JSON output, trying multiple key names.
# ---------------------------------------------------------------------------

_extract_tag() {
  local json_str="$1"
  shift
  local keys=("$@")
  local result=""

  for key in "${keys[@]}"; do
    local val=""
    if command -v jq &>/dev/null; then
      val=$(echo "$json_str" | jq -r ".format.tags.\"$key\" // empty" 2>/dev/null) || true
    else
      val=$(echo "$json_str" | sed -n "s/^[[:space:]]*\"${key}\"[[:space:]]*:[[:space:]]*\"\(.*\)\"[[:space:]]*,\{0,1\}[[:space:]]*/\1/p" | head -1) || true
    fi

    if [[ -n "$val" ]]; then
      echo "$val"
      return 0
    fi
  done

  return 1
}

# ---------------------------------------------------------------------------
# Gather all metadata
# ---------------------------------------------------------------------------

echo "File          : $FILE"
echo "Size          : $(stat -c%s "$FILE") bytes ($(numfmt --to=iec "$(stat -c%s "$FILE")"))"
echo ""

# --- Format tags ---
JSON=$(timeout "$FPPROBE_TIMEOUT" ffprobe -v quiet -show_entries format_tags -of json "$FILE" 2>&1) || {
  echo "Error: ffprobe failed to read format tags." >&2
  exit 1
}

if ! echo "$JSON" | grep -q '"tags"'; then
  echo "No metadata found in file."
  exit 0
fi

# --- Author ---
AUTHOR=$(_extract_tag "$JSON" "artist" "Artist" "ARTIST" "author" "Author" "AUTHOR" "album_artist" "Album_Artist" "ALBUMARTIST" "aART") || AUTHOR="(none)"

# --- Series ---
SERIES=$(_extract_tag "$JSON" "grouping" "Grouping" "GROUPING" "series" "Series" "SERIES" "album" "Album" "ALBUM" "show" "Show" "title_sort") || SERIES="(none)"

# --- Title ---
TITLE=$(_extract_tag "$JSON" "title" "Title" "TITLE" "track_title" "content_description") || TITLE="(none)"

# --- Disc number ---
DISC=$(_extract_tag "$JSON" "disc_number" "Disc_Number" "DISC_NUMBER" "disc") || DISC="(none)"

# --- Track total ---
TRACK_TOTAL=$(_extract_tag "$JSON" "track_total" "Track_Total" "TRACKTOTAL" "totaltracks") || TRACK_TOTAL="(none)"

echo "--- Metadata ---"
printf "%-15s %s\n" "Author:" "$AUTHOR"
printf "%-15s %s\n" "Series:"  "$SERIES"
printf "%-15s %s\n" "Title:"   "$TITLE"
printf "%-15s %s\n" "Disc:"    "$DISC"
printf "%-15s %s\n" "TrackTotal:" "$TRACK_TOTAL"
echo ""

# --- Audio info ---
DURATION=$(timeout "$FPPROBE_TIMEOUT" ffprobe -v quiet -show_entries format=duration -of csv=p=0 "$FILE" 2>&1) || {
  echo "Error: ffprobe failed to read duration." >&2
  exit 1
}

# Convert duration to HH:MM:SS
if [[ "$DURATION" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
  SECS=${DURATION%%.*}
  HOURS=$((SECS / 3600))
  MINS=$(( (SECS % 3600) / 60 ))
  REMAINING=$((SECS % 60))
  FMT_DUR=$(printf "%02d:%02d:%02d" "$HOURS" "$MINS" "$REMAINING")
else
  FMT_DUR="${DURATION} (parse error)"
fi

# Check for audio stream
STREAM_JSON=$(timeout "$FPPROBE_TIMEOUT" ffprobe -v quiet -show_entries stream=codec_type,codec_name,sample_rate,channels -of json "$FILE" 2>&1) || true

HAS_AUDIO="false"
AUDIO_CODEC=""
SAMPLE_RATE=""
CHANNELS=""

if command -v jq &>/dev/null; then
  AUDIO_STREAM=$(echo "$STREAM_JSON" | jq -r '.streams[] | select(.codec_type == "audio")' 2>/dev/null) || true
  if [[ -n "$AUDIO_STREAM" ]]; then
    HAS_AUDIO="true"
    AUDIO_CODEC=$(echo "$AUDIO_STREAM" | jq -r '.codec_name // "unknown"' 2>/dev/null) || true
    SAMPLE_RATE=$(echo "$AUDIO_STREAM" | jq -r '.sample_rate // "unknown"' 2>/dev/null) || true
    CHANNELS=$(echo "$AUDIO_STREAM" | jq -r '.channels // "unknown"' 2>/dev/null) || true
  fi
else
  if echo "$STREAM_JSON" | grep -q '"codec_type"[[:space:]]*:[[:space:]]*"audio"'; then
    HAS_AUDIO="true"
  fi
fi

echo "--- Audio Info ---"
printf "%-15s %s\n" "Duration:"    "$FMT_DUR ($DURATION s)"
printf "%-15s %s\n" "HasAudio:"    "$HAS_AUDIO"
if [[ "$HAS_AUDIO" == "true" ]]; then
  printf "%-15s %s\n" "Codec:"       "$AUDIO_CODEC"
  printf "%-15s %s\n" "SampleRate:"  "$SAMPLE_RATE Hz"
  printf "%-15s %s\n" "Channels:"    "$CHANNELS"
fi
echo ""

# --- Full raw tags (for debugging) ---
echo "--- Raw Tags ---"
if command -v jq &>/dev/null; then
  echo "$JSON" | jq -r '.format.tags // {} | to_entries[] | "\"\(.key)\": \(.value)"' 2>/dev/null || echo "(unable to parse)"
else
  echo "$JSON" | grep -oP '"[a-zA-Z_]+"[[:space:]]*:[[:space:]]*"[^"]*"' || echo "(unable to parse)"
fi
