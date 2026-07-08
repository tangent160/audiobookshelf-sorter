# audiobookshelf-sorter

A single-bash-script tool that sorts audiobooks by metadata extracted via `ffprobe`. No build step and no linter; a bash test harness lives in `tests/run_tests.sh`.

## Running the script

```bash
./sort.sh --input <dir> --output <dir> [--dry-run]
```

Requires Bash 4.0+ (uses `declare -A` associative arrays) and `ffprobe` (from `ffmpeg`).

## File roles

| File | Purpose |
| --- | --- |
| `sort.sh` | The main executable. All sorting logic lives here. |
| `tests/run_tests.sh` | Test harness: unit tests (helpers extracted from `sort.sh`) + ffmpeg-fixture dry-run integration tests. |
| `todo.md` / `todo.md.template` | Structured task tracker with `[TODO-NNN]` IDs. Follows a strict table format — do not rename fields or change structure when adding entries. |

## Modifying the script

There is no linter or type checker. Validate changes with the test harness and,
for anything unusual, a manual dry-run:
1. Run the tests: `tests/run_tests.sh` (unit tests for the pure helpers plus
   ffmpeg-fixture dry-run integration tests; integration tests self-skip if
   ffmpeg is absent). The metadata/conflict/unsupported paths are exercised with
   tiny fixtures by lowering the size threshold via `SORT_SIZE_THRESHOLD` (bytes).
2. Manual dry-run: `./sort.sh --input <test_dir> --output /tmp/test_out --dry-run`
   then inspect `/tmp/test_out/dry-run.txt` for expected routing and conflicts.

Key functions:
- `sanitize_filename()` — character replacement implementing the HiFi_NTFS preset
- `harden_ntfs_component()` — post-sanitize hardening of a path component: strips trailing dots/spaces and defuses reserved device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9)
- `_extract_tag()` — ffprobe JSON parsing; tries `jq`, then `python3`, then a `sed`/`grep` fallback. Returns the first matching key's value verbatim (values are not comma-split, so multi-author / "Last, First" names stay intact)
- `extract_metadata()` — author/series/title extraction
- `extract_audio_info()` — duration and audio-stream validation
- `build_target_path()` — constructs `Author/Series/Title/dest` (sanitized + NTFS-hardened)
- `record_conflict()` / `check_conflict()` — TARGET_MAP-based duplicate detection
- `update_progress()` — overall file-count progress bar
- `copy_file()` — copies a single file to an explicit path or into a directory

## Todo list conventions

`todo.md` uses a strict format: each task is `[TODO-NNN]` with fields (ID, Name, Status, Priority, Dependencies, Blocks, Blockers, Description, Implementation Notes). New groups go at the bottom. Use `todo.md.template` for structure reference. Do not reorder completed todos.
