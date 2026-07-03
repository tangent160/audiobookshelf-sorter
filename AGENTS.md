# audiobookshelf-sorter

A single-bash-script tool that sorts audiobooks by metadata extracted via `ffprobe`. No build step, no tests, no linter.

## Running the script

```bash
./sort.sh --input <dir> --output <dir> [--dry-run]
```

Requires Bash 4.0+ (uses `declare -A` associative arrays) and `ffprobe` (from `ffmpeg`).

## File roles

| File | Purpose |
| --- | --- |
| `sort.sh` | The only executable. All logic lives here (~682 lines). |
| `ReplacementCharacters.cs` | **Not compiled.** C# reference spec for the character-replacement model. Bash implementation in `sanitize_filename()` at sort.sh:109 must match its `HiFi_NTFS` preset. |
| `todo.md` / `todo.md.template` | Structured task tracker with `[TODO-NNN]` IDs. Follows a strict table format — do not rename fields or change structure when adding entries. |

## Modifying the script

There is no linter, type checker, or test suite. Validate changes manually:
1. Dry-run first: `./sort.sh --input <test_dir> --output /tmp/test_out --dry-run`
2. Inspect `/tmp/test_out/dry-run.txt` for expected routing and conflict detection

Key functions (approximate line numbers):
- `sanitize_filename()` :109 — character replacement, must stay in sync with `ReplacementCharacters.cs`
- `_extract_tag()` :194 — ffprobe JSON parsing (jq preferred, sed fallback)
- `extract_metadata()` :229 — author/series/title extraction
- `extract_audio_info()` :252 — duration, audio stream validation, disc/track info
- `build_target_path()` :296 — constructs `Author/Series/Title/dest`
- `record_conflict()` / `check_conflict()` :331/:339 — TARGET_MAP-based duplicate detection
- `update_progress()` :378 — overall file progress bar
- `copy_with_progress()` :397 — per-file copy progress with background size polling

## Todo list conventions

`todo.md` uses a strict format: each task is `[TODO-NNN]` with fields (ID, Name, Status, Priority, Dependencies, Blocks, Blockers, Description, Implementation Notes). New groups go at the bottom. Use `todo.md.template` for structure reference. Do not reorder completed todos.
