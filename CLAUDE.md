# audiobookshelf-sorter

This project is one bash script. The script sorts audiobooks by the metadata that `ffprobe` reads. The project has no build step and no linter. The test harness is `tests/run_tests.sh`.

## Running the script

```bash
./sort.sh --input <dir> --output <dir> [--dry-run]
```

The script needs Bash 4.0 or later, because it uses `declare -A` associative arrays. It also needs `ffprobe`, from `ffmpeg`.

## File roles

| File | Purpose |
| --- | --- |
| `sort.sh` | The main executable. All sorting logic is in this file. |
| `tests/run_tests.sh` | The test harness. It has unit tests for helpers from `sort.sh`, and dry-run integration tests with ffmpeg fixtures. |
| `todo.md` and `todo.md.template` | The task tracker. Each task has a `[TODO-NNN]` ID. The table format is strict. Do not rename the fields. Do not change the structure when you add an entry. |
| `CHANGELOG.md` | The change record. Keep a Changelog format. |
| `LICENSE.md` | The MIT license. |
| `THIRD-PARTY-NOTICES.md` | The external programs that the scripts call. This project bundles no third-party code. |

Note: `todo.md` is in `.gitignore`. `todo.md.template` is in the repository.

## Modifying the script

The project has no linter and no type checker. Make sure that your changes are correct with the test harness. For an unusual change, also do a manual dry-run.

1. Operate the tests: `tests/run_tests.sh`. The unit tests examine the pure helpers.
2. The integration tests use ffmpeg fixtures. If ffmpeg is absent, these tests skip themselves.
3. To exercise the metadata path, the conflict path, and the unsupported path, decrease the size threshold. Set `SORT_SIZE_THRESHOLD` in bytes.
4. To do a manual dry-run, operate `./sort.sh --input <test_dir> --output /tmp/test_out --dry-run`.
5. Read `/tmp/test_out/dry-run.txt`. Make sure that the routing and the conflicts are correct.

Key functions:

- `sanitize_filename()` — It replaces characters for the HiFi_NTFS preset.
- `harden_ntfs_component()` — It hardens one path component after sanitize_filename(). It removes dots and spaces at the end. It also defuses the reserved device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9).
- `_extract_tag()` — It parses the ffprobe JSON. It tries `jq`, then `python3`, then a `sed` and `grep` fallback. It returns the value of the first key that matches, without a change. It does not split values at commas, thus multi-author names and "Last, First" names stay intact.
- `extract_metadata()` — It extracts the author, the series, and the title.
- `extract_audio_info()` — It gets the duration and validates the audio stream.
- `build_target_path()` — It builds the path `Author/Series/Title/dest`. The path is sanitized and NTFS-hardened.
- `record_conflict()` and `check_conflict()` — They find duplicates with TARGET_MAP.
- `update_progress()` — It shows the progress bar for the count of files.
- `copy_file()` — It copies one file to an explicit path, or into a directory.

## Changelog conventions

`CHANGELOG.md` uses the Keep a Changelog format. Put each new change under
`## [Unreleased]`, in one of these groups: `Added`, `Changed`, `Deprecated`,
`Removed`, `Fixed`, `Security`. Do not make a version heading. Do not set a
release date. The user makes the releases and starts the version bumps.

## Git

Do not commit. Do not stage. Leave the changes in the working tree. The user
stages, commits, and pushes.

## Todo list conventions

The format of `todo.md` is strict. Each task is `[TODO-NNN]`. Each task has these fields: ID, Name, Status, Priority, Dependencies, Blocks, Blockers, Description, Implementation Notes. Put a new group at the bottom. Use `todo.md.template` as the structure reference. Do not change the order of the completed todos.
