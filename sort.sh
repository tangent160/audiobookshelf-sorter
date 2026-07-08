#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# audiobookshelf-sorter
#
# Sorts audio files into an Author / Series / Title directory tree using
# metadata extracted by ffprobe.  Files smaller than 100 MB are copied to
# an "unsorted" folder without metadata extraction (fast path).  Larger
# files are inspected and routed by metadata, or placed in "unsupported".
# =============================================================================

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Sort audiobook files from an input directory into an organized output structure.

OPTIONS:
  --input <directory>    Required. Input directory containing audiobook files.
  --output <directory>   Required. Output directory for sorted files.
  --dry-run              Optional flag. Generate dry-run.txt instead of copying files.
  -h, --help             Show this help message and exit.

EXAMPLES:
  $(basename "$0") --input /path/to/books --output /path/to/organized
  $(basename "$0") --input ./mybooks --output ./sorted --dry-run
EOF
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------

INPUT_DIR=""
OUTPUT_DIR=""
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input)
      INPUT_DIR="$2"
      shift 2
      ;;
    --output)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

# ---------------------------------------------------------------------------
# Validate required arguments and resolve paths
# ---------------------------------------------------------------------------

if [[ -z "$INPUT_DIR" || -z "$OUTPUT_DIR" ]]; then
  echo "Error: --input and --output are required." >&2
  usage >&2
  exit 1
fi

if [[ ! -d "$INPUT_DIR" ]]; then
  echo "Error: Input directory does not exist: $INPUT_DIR" >&2
  exit 1
fi

INPUT_DIR="$(realpath "$INPUT_DIR")"

if [[ -d "$OUTPUT_DIR" ]]; then
  OUTPUT_DIR="$(realpath "$OUTPUT_DIR")"
else
  parent="$(dirname "$OUTPUT_DIR")"
  if [[ ! -d "$parent" ]]; then
    echo "Error: Parent of output directory does not exist: $parent" >&2
    exit 1
  fi
  OUTPUT_DIR="$(cd "$parent" && pwd)/$(basename "$OUTPUT_DIR")"
fi

if ! command -v ffprobe &>/dev/null; then
  echo "Error: ffprobe is required but not found. Install ffmpeg." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------

# Timeout for each ffprobe invocation (seconds). Prevents hanging on corrupted files.
FFPROBE_TIMEOUT=30

# Character-replacement pass — implements the HiFi_NTFS preset. Routes each
# special character to a safe Unicode substitute so that filenames remain
# readable on NTFS while avoiding path-separator and reserved-character issues.
sanitize_filename() {
  SANITIZED_RESULT=""

  if [[ -z "${1:-}" ]]; then
    return 0
  fi

  local input="$1"
  local ctrl_pattern=$'[\x01-\x1f\x7f]'
  len=${#input}
  i=0

  while (( i < len )); do
    char="${input:i:1}"

    case "$char" in
      '/')
        SANITIZED_RESULT+=$'\xe2\x88\x95'   # U+2215 DIVISION SLASH
        ;;
      '\')
        # Remove backslash entirely (HiFi_NTFS FilenameBackSlash -> "")
        ;;
      '"')
        prev_char=""
        next_char=""
        if (( i > 0 )); then
          prev_char="${input:i-1:1}"
        fi
        if (( i + 1 < len )); then
          next_char="${input:i+1:1}"
        fi

        is_prev_alnum=false
        is_next_alnum=false
        if [[ -n "$prev_char" ]]; then
          [[ "$prev_char" =~ [a-zA-Z0-9] ]] && is_prev_alnum=true
        fi
        if [[ -n "$next_char" ]]; then
          [[ "$next_char" =~ [a-zA-Z0-9] ]] && is_next_alnum=true
        fi

        # Quote open/close/other selection based on surrounding characters:
        # Open quote:  at beginning (no prev), OR (prev is non-alnum AND next is alnum)
        if [[ -z "$prev_char" ]] || { ! $is_prev_alnum && $is_next_alnum; }; then
          SANITIZED_RESULT+=$'\xe2\x80\x9c'   # U+201C LEFT DOUBLE QUOTATION MARK
        # Close quote: at end (no next), OR (next is non-alnum AND prev is alnum)
        elif [[ -z "$next_char" ]] || { ! $is_next_alnum && $is_prev_alnum; }; then
          SANITIZED_RESULT+=$'\xe2\x80\x9d'   # U+201D RIGHT DOUBLE QUOTATION MARK
        else
          SANITIZED_RESULT+=$'\xef\xbc\x82'  # U+FF02 FULLWIDTH QUOTATION MARK
        fi
        ;;
      '<')
        SANITIZED_RESULT+=$'\xef\xbc\x9c'   # U+FF1C FULLWIDTH LESS THAN
        ;;
      '>')
        SANITIZED_RESULT+=$'\xef\xbc\x9e'   # U+FF1E FULLWIDTH GREATER THAN
        ;;
      ':')
        SANITIZED_RESULT+="_"
        ;;
      '*')
        SANITIZED_RESULT+=$'\xe2\x9c\xb1'   # U+2731 HEAVY ASTERISK
        ;;
      '?')
        SANITIZED_RESULT+=$'\xef\xbc\x9f'   # U+FF1F FULLWIDTH QUESTION MARK
        ;;
      '|')
        SANITIZED_RESULT+=$'\xe2\x8f\x90'   # U+23D0 VERTICAL LINE EXTENSION
        ;;
      *)
        # Check for control characters (including \r, null bytes, etc.)
        if [[ "$char" =~ $ctrl_pattern ]]; then
          SANITIZED_RESULT+="_"
        else
          SANITIZED_RESULT+="$char"
        fi
        ;;
    esac

    (( i++ )) || true
  done
}

# Harden a single path component for NTFS/Windows. Windows silently strips
# trailing dots and spaces from names and forbids reserved device names
# (CON, PRN, AUX, NUL, COM1-9, LPT1-9), any of which would cause path
# mismatches or unusable folders on an NTFS share. Operates on an already
# char-sanitized component; result is returned in HARDENED_RESULT.
harden_ntfs_component() {
  local name="$1"

  # Strip all trailing spaces and dots.
  while [[ "$name" == *[.\ ] ]]; do
    name="${name%[.\ ]}"
  done

  # Guard reserved device names (case-insensitive), matched on the base name
  # before any extension. Append an underscore to defuse the reservation.
  local base="${name%%.*}"
  case "${base^^}" in
    CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])
      name="${name}_"
      ;;
  esac

  # Never emit an empty component.
  if [[ -z "$name" ]]; then
    name="_"
  fi

  HARDENED_RESULT="$name"
}

# Extract a metadata tag from ffprobe JSON output, trying multiple key names.
# Returns the first non-empty value found, whitespace-trimmed and used as-is.
# The value is intentionally NOT split on commas: these values form single path
# components, so a multi-author "Author A, Author B" or a "Last, First" name
# stays intact rather than being mangled into an "Author A___Author B" folder.
_extract_tag() {
  local json_str="$1"
  shift
  local keys=("$@")
  local result=""

  for key in "${keys[@]}"; do
    local val=""
    if command -v jq &>/dev/null; then
      val=$(echo "$json_str" | jq -r ".format.tags.\"$key\" // empty" 2>/dev/null) || true
    elif command -v python3 &>/dev/null; then
      # Proper JSON parse: handles escaped quotes, unicode escapes, and
      # values that would confuse a line-based regex.
      val=$(printf '%s' "$json_str" | python3 -c '
import sys, json
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
tags = (data.get("format") or {}).get("tags") or {}
val = tags.get(sys.argv[1])
if val is not None:
    sys.stdout.write(str(val))
' "$key" 2>/dev/null) || true
    else
      # Last-resort sed fallback. ffprobe with `-of json` pretty-prints one
      # tag per line as:  "key": "value",  (value may contain escaped quotes).
      # Prefilter to lines that literally contain the key, then anchor the
      # match at end-of-line so a greedy capture stops at the real closing
      # quote, and finally unescape common JSON escape sequences.
      val=$(printf '%s\n' "$json_str" \
        | grep -F "\"${key}\"" \
        | sed -n "s/^[[:space:]]*\"${key}\"[[:space:]]*:[[:space:]]*\"\(.*\)\"[[:space:]]*,\{0,1\}[[:space:]]*\$/\1/p" \
        | head -1) || true
      if [[ -n "$val" ]]; then
        val=${val//\\\"/\"}   # \"  -> "
        val=${val//\\\//\/}   # \/  -> /
        val=${val//\\\\/\\}   # \\  -> \
      fi
    fi

    if [[ -n "$val" ]]; then
      # Trim surrounding whitespace and return the first key that yields a value.
      local trimmed="${val#"${val%%[![:space:]]*}"}"
      trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
      if [[ -n "$trimmed" ]]; then
        result="$trimmed"
        break
      fi
    fi
  done

  echo "$result"
}

# Extract author, series, and title from audio metadata.
# Populates global variables META_AUTHOR, META_SERIES, META_TITLE.
extract_metadata() {
  local file="$1"
  META_AUTHOR=""
  META_SERIES=""
  META_TITLE=""

  local json_output
  json_output=$(timeout "$FFPROBE_TIMEOUT" ffprobe -v quiet -show_entries format_tags -of json "$file" 2>&1) || return 1

  if ! echo "$json_output" | grep -q '"tags"'; then
    return 1
  fi

  META_AUTHOR=$(_extract_tag "$json_output" "artist" "Artist" "ARTIST")
  META_SERIES=$(_extract_tag "$json_output" "series" "Series" "SERIES")
  META_TITLE=$(_extract_tag "$json_output" "title" "Title" "TITLE")

  return 0
}

# Extract duration and audio-stream presence.
# Populates global variables META_DURATION, META_HAS_AUDIO_STREAM.
extract_audio_info() {
  local file="$1"
  META_DURATION=""
  META_HAS_AUDIO_STREAM="false"

  local duration_output
  duration_output=$(timeout "$FFPROBE_TIMEOUT" ffprobe -v quiet -show_entries format=duration -of csv=p=0 "$file" 2>&1) || return 1
  META_DURATION="$duration_output"

  if [[ -z "$META_DURATION" ]] || ! [[ "$META_DURATION" =~ ^[0-9] ]]; then
    return 1
  fi

  local stream_output
  stream_output=$(timeout "$FFPROBE_TIMEOUT" ffprobe -v quiet -show_entries stream=codec_type -of json "$file" 2>&1) || return 1

  if command -v jq &>/dev/null; then
    local has_audio
    has_audio=$(echo "$stream_output" | jq -r '[.streams[].codec_type // empty] | map(select(. == "audio")) | length' 2>/dev/null) || true
    if [[ "${has_audio:-0}" -gt 0 ]] 2>/dev/null; then
      META_HAS_AUDIO_STREAM="true"
    fi
  else
    if echo "$stream_output" | grep -q '"codec_type"[[:space:]]*:[[:space:]]*"audio"'; then
      META_HAS_AUDIO_STREAM="true"
    fi
  fi

  return 0
}

# Build the target directory path: Output/Author/Series/Title/
# Returns 1 if any of author, series, or title is missing.
# Populates global variables TARGET_DIR and TARGET_FILE.
build_target_path() {
  local file="$1"

  # Return failure if required metadata fields are empty (whitespace-only counts as empty).
  if [[ -z "${META_AUTHOR// /}" ]] || [[ -z "${META_SERIES// /}" ]] || [[ -z "${META_TITLE// /}" ]]; then
    return 1
  fi

  local sanitized_author=""
  local sanitized_series=""
  local sanitized_title=""

  local trimmed_author="${META_AUTHOR#"${META_AUTHOR%%[![:space:]]*}"}"
  trimmed_author="${trimmed_author%"${trimmed_author##*[![:space:]]}"}"

  local trimmed_series="${META_SERIES#"${META_SERIES%%[![:space:]]*}"}"
  trimmed_series="${trimmed_series%"${trimmed_series##*[![:space:]]}"}"

  local trimmed_title="${META_TITLE#"${META_TITLE%%[![:space:]]*}"}"
  trimmed_title="${trimmed_title%"${trimmed_title##*[![:space:]]}"}"

  sanitize_filename "$trimmed_author"
  harden_ntfs_component "$SANITIZED_RESULT"
  sanitized_author="$HARDENED_RESULT"

  sanitize_filename "$trimmed_series"
  harden_ntfs_component "$SANITIZED_RESULT"
  sanitized_series="$HARDENED_RESULT"

  sanitize_filename "$trimmed_title"
  harden_ntfs_component "$SANITIZED_RESULT"
  sanitized_title="$HARDENED_RESULT"

  TARGET_DIR="$OUTPUT_DIR/$sanitized_author/$sanitized_series/$sanitized_title"
  if [[ "$DRY_RUN" != "true" ]]; then
    mkdir -p "$TARGET_DIR"
  fi

  TARGET_FILE="$TARGET_DIR/$(basename "$file")"

  return 0
}

# ---------------------------------------------------------------------------
# Conflict tracking (via TARGET_MAP associative array)
# ---------------------------------------------------------------------------

record_conflict() {
  local src_a="$1"
  local src_b="$2"
  local tgt="$3"
  # Append tab-separated conflict record: original_src\tnew_src\ttarget_path
  printf '%s\t%s\t%s\n' "$src_a" "$src_b" "$tgt" >> "$CONFLICT_FILE"
}

check_conflict() {
  local srcfile="$1"
  local tgtpath="$2"

  if [[ -n "${TARGET_MAP[$tgtpath]+x}" ]]; then
    record_conflict "${TARGET_MAP[$tgtpath]}" "$srcfile" "$tgtpath"
    return 1
  fi

  TARGET_MAP["$tgtpath"]="$srcfile"
  return 0
}

# ---------------------------------------------------------------------------
# Main: discover audio files and initialize state
# ---------------------------------------------------------------------------

mapfile -t AUDIO_FILES < <(find "$INPUT_DIR" -type f \( -iname "*.mp3" -o -iname "*.m4b" -o -iname "*.m4a" -o -iname "*.ogg" -o -iname "*.oga" -o -iname "*.opus" -o -iname "*.flac" -o -iname "*.aac" -o -iname "*.wma" -o -iname "*.wav" -o -iname "*.aiff" -o -iname "*.aif" -o -iname "*.ape" -o -iname "*.wv" -o -iname "*.asf" -o -iname "*.ac3" -o -iname "*.amr" -o -iname "*.au" -o -iname "*.mid" -o -iname "*.midi" -o -iname "*.mp2" -o -iname "*.mp4" -o -iname "*.pcm" -o -iname "*.ra" -o -iname "*.thd" -o -iname "*.voc" \))

TOTAL_FILES=${#AUDIO_FILES[@]}

if [[ $TOTAL_FILES -eq 0 ]]; then
  echo "No supported audio files found in $INPUT_DIR" >&2
  exit 0
fi

echo ""
echo "Audiobookshelf Sorter"
echo "===================="
echo "  Input     : $INPUT_DIR"
echo "  Output    : $OUTPUT_DIR"
echo "  Dry-run   : $DRY_RUN"
echo "  Files     : $TOTAL_FILES"
echo ""

# ---------------------------------------------------------------------------
# Progress UI helpers
# ---------------------------------------------------------------------------

# Render the overall file-count progress bar (redrawn in place, newline at 100%).
update_progress() {
  local current="$1"
  local total="$2"
  local pct=$(( current * 100 / total ))
  local filled=$(( current * 30 / total ))
  local empty=$(( 30 - filled ))
  local bar=""
  for (( i = 0; i < filled; i++ )); do bar+="#"; done
  for (( i = 0; i < empty; i++ )); do bar+="."; done
  if (( pct >= 100 )); then
    printf "\r[%s] %3d%% (%d/%d files)\n" "$bar" "$pct" "$current" "$total"
  else
    printf "\r[%s] %3d%% (%d/%d files)" "$bar" "$pct" "$current" "$total"
  fi
}

# Copy a single file. Either to an explicit destination path (3rd arg) or into
# a destination directory (2nd arg). Named for historical reasons — there is no
# per-file progress bar; overall progress is shown by update_progress().
copy_file() {
  local src="$1"
  local dest="$2"
  local explicit_dest="${3:-}"

  if [[ -n "$explicit_dest" ]]; then
    cp "$src" "$explicit_dest"
  else
    cp "$src" "$dest/"
  fi
}

# ---------------------------------------------------------------------------
# Constants and runtime state initialization
# ---------------------------------------------------------------------------

# Size threshold (default 100 MB): files below skip metadata extraction and go
# to "unsorted". Overridable via SORT_SIZE_THRESHOLD (bytes), mainly for tests.
THRESHOLD="${SORT_SIZE_THRESHOLD:-104857600}"
UNSORTED_COUNT=0
LARGE_FILES=()
PROCESSED_COUNT=0

# Maps each target path -> source file that claimed it. Used for duplicate detection.
declare -A TARGET_MAP
# Temp directory cleaned up on exit. Holds conflict log, sorted/unsupported tracking files.
SORT_TMPDIR=$(mktemp -d)
trap 'rm -rf "$SORT_TMPDIR"' EXIT
CONFLICT_FILE="$SORT_TMPDIR/conflicts.tsv"
CONFLICT_COUNT=0

SORTED_LIST="$SORT_TMPDIR/sorted.txt"
UNSUPPORTED_LIST="$SORT_TMPDIR/unsupported.txt"
touch "$SORTED_LIST" "$UNSUPPORTED_LIST"

# ---------------------------------------------------------------------------
# Phase 1: Quick pass — route small files (<100 MB) to "unsorted"
# ---------------------------------------------------------------------------

for file in "${AUDIO_FILES[@]}"; do
  FILE_SIZE=$(stat -c%s "$file")

  if (( FILE_SIZE < THRESHOLD )); then
    REL_PATH="${file#"$INPUT_DIR"/}"
    REL_DIR="$(dirname "$REL_PATH")"
    TARGET_DIR="$OUTPUT_DIR/unsorted/$REL_DIR"
    if [[ "$DRY_RUN" != "true" ]]; then
      mkdir -p "$TARGET_DIR"
    fi
    if check_conflict "$file" "$TARGET_DIR/$(basename "$file")"; then
      if [[ "$DRY_RUN" != "true" ]]; then
        copy_file "$file" "$TARGET_DIR"
      else
        echo "unsorted/$REL_PATH" >> "$SORTED_LIST"
      fi
      (( UNSORTED_COUNT++ )) || true
    else
      (( CONFLICT_COUNT++ )) || true
    fi
    (( PROCESSED_COUNT++ )) || true
    update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
   else
     LARGE_FILES+=("$file")
   fi
 done

if [[ "$DRY_RUN" != "true" ]]; then
  mkdir -p "$OUTPUT_DIR"
fi

UNSUPPORTED_COUNT=0
METADATA_OK_COUNT=0

if [[ ${#LARGE_FILES[@]} -eq 0 ]]; then
  echo "No large files (>=100MB) to process metadata."
else
  for file in "${LARGE_FILES[@]}"; do
    extract_metadata "$file" || {
    REL_PATH="${file#"$INPUT_DIR"/}"
    echo "$REL_PATH -> unsupported/$REL_PATH" >> "$UNSUPPORTED_LIST"
    if [[ "$DRY_RUN" != "true" ]]; then
      UNSUPP_DIR="$OUTPUT_DIR/unsupported/$(dirname "$REL_PATH")"
      mkdir -p "$UNSUPP_DIR"
      copy_file "$file" "$UNSUPP_DIR"
    fi
    (( UNSUPPORTED_COUNT++ )) || true
    (( PROCESSED_COUNT++ )) || true
    update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
    continue
  }

  extract_audio_info "$file" || {
    REL_PATH="${file#"$INPUT_DIR"/}"
    echo "$REL_PATH -> unsupported/$REL_PATH" >> "$UNSUPPORTED_LIST"
    if [[ "$DRY_RUN" != "true" ]]; then
      UNSUPP_DIR="$OUTPUT_DIR/unsupported/$(dirname "$REL_PATH")"
      mkdir -p "$UNSUPP_DIR"
      copy_file "$file" "$UNSUPP_DIR"
    fi
    (( UNSUPPORTED_COUNT++ )) || true
    (( PROCESSED_COUNT++ )) || true
    update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
    continue
  }

  if [[ "$META_HAS_AUDIO_STREAM" != "true" ]]; then
    REL_PATH="${file#"$INPUT_DIR"/}"
    echo "$REL_PATH -> unsupported/$REL_PATH" >> "$UNSUPPORTED_LIST"
    if [[ "$DRY_RUN" != "true" ]]; then
      UNSUPP_DIR="$OUTPUT_DIR/unsupported/$(dirname "$REL_PATH")"
      mkdir -p "$UNSUPP_DIR"
      copy_file "$file" "$UNSUPP_DIR"
    fi
    (( UNSUPPORTED_COUNT++ )) || true
    (( PROCESSED_COUNT++ )) || true
    update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
    continue
  fi

  if ! build_target_path "$file"; then
    REL_PATH="${file#"$INPUT_DIR"/}"
    echo "$REL_PATH -> unsupported/$REL_PATH" >> "$UNSUPPORTED_LIST"
    if [[ "$DRY_RUN" != "true" ]]; then
      UNSUPP_DIR="$OUTPUT_DIR/unsupported/$(dirname "$REL_PATH")"
      mkdir -p "$UNSUPP_DIR"
      copy_file "$file" "$UNSUPP_DIR"
    fi
    (( UNSUPPORTED_COUNT++ )) || true
    (( PROCESSED_COUNT++ )) || true
    update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
    continue
  fi

  if check_conflict "$file" "$TARGET_FILE"; then
    if [[ "$DRY_RUN" != "true" ]]; then
      copy_file "$file" "$(dirname "$TARGET_FILE")" "$TARGET_FILE"
    else
      echo "${TARGET_FILE#"$OUTPUT_DIR"/}" >> "$SORTED_LIST"
    fi
    (( METADATA_OK_COUNT++ )) || true
  else
    (( CONFLICT_COUNT++ )) || true
  fi
  (( PROCESSED_COUNT++ )) || true
  update_progress "$PROCESSED_COUNT" "$TOTAL_FILES"
  done
fi

if [[ "$DRY_RUN" != "true" ]] && [[ -s "$CONFLICT_FILE" ]]; then
  echo ""
  echo "=== Conflict Resolution ==="
  while IFS=$'\t' read -r ca cb ct; do
    ra="${ca#"$INPUT_DIR"/}"
    rb="${cb#"$INPUT_DIR"/}"
    rc="${ct#"$OUTPUT_DIR"/}"

    echo ""
    echo "Conflict detected!"
    echo "Target: $rc"
    echo "  [A] Use: $ra  (already copied)"
    echo "  [B] Use: $rb  (replace with this one)"
    echo "  [C] Move both to unsupported folder"
    printf "Enter choice [A/B/C]: "
    while true; do
      read -r CHOICE
      case "$CHOICE" in
        A|a)
          break
          ;;
        B|b)
          rm -f "$ct"
          copy_file "$cb" "$(dirname "$ct")" "$ct"
          TARGET_MAP["$ct"]="$cb"
          if [[ "$ct" == "$OUTPUT_DIR/unsorted/"* ]]; then
            (( UNSORTED_COUNT++ )) || true
          else
            (( METADATA_OK_COUNT++ )) || true
          fi
          break
          ;;
        C|c)
          local_unsupp_a="$OUTPUT_DIR/unsupported/$(dirname "$ra")"
          mkdir -p "$local_unsupp_a"
          if [[ -f "$ct" ]]; then
            rm -f "$ct"
          fi
          copy_file "$ca" "$local_unsupp_a"

          rel_b="${cb#"$INPUT_DIR"/}"
          local_unsupp_b="$OUTPUT_DIR/unsupported/$(dirname "$rel_b")"
          mkdir -p "$local_unsupp_b"
          copy_file "$cb" "$local_unsupp_b"
          unset "TARGET_MAP[$ct]"
          (( UNSUPPORTED_COUNT+=2 )) || true
          break
          ;;
        *)
          printf "Invalid choice. Enter [A/B/C]: "
          ;;
      esac
    done
  done < "$CONFLICT_FILE"
  echo ""
fi

echo ""
echo "=== Summary ==="
echo "  Sorted (metadata) : $METADATA_OK_COUNT"
echo "  Unsorted (<100MB): $UNSORTED_COUNT"
echo "  Unsupported       : $UNSUPPORTED_COUNT"
echo "  Conflicts         : $CONFLICT_COUNT"
echo ""

if [[ "$DRY_RUN" == "true" ]]; then
  mkdir -p "$OUTPUT_DIR"
  DRYRUN_FILE="$OUTPUT_DIR/dry-run.txt"
  {
    echo "=== Sorted Files ==="
    if [[ -s "$SORTED_LIST" ]]; then
      sort "$SORTED_LIST"
    fi
    echo ""
    echo "=== Unsupported ==="
    if [[ -s "$UNSUPPORTED_LIST" ]]; then
      sort "$UNSUPPORTED_LIST"
    fi
    echo ""
    echo "=== Conflicts ==="
    if [[ -s "$CONFLICT_FILE" ]]; then
      while IFS=$'\t' read -r ca cb ct; do
        ra="${ca#"$INPUT_DIR"/}"
        rb="${cb#"$INPUT_DIR"/}"
        rc="${ct#"$OUTPUT_DIR"/}"
        echo "$ra and $rb -> $rc"
      done < "$CONFLICT_FILE" | sort
    fi
  } > "$DRYRUN_FILE"
  echo "Dry-run complete. See $DRYRUN_FILE for details."
fi
