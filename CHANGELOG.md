# Changelog

All notable changes to this project are recorded in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
This project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## How to use this file

The user makes the releases. The user starts the version bumps.

Put each new change under `## [Unreleased]`, in one of these groups: `Added`,
`Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`. At a release, rename
the `Unreleased` heading to the new version and the date. Then add a new empty
`Unreleased` section at the top.

## [Unreleased]

### Added

- `sort.sh`. It sorts audio files into an `Author/Series/Title` tree from the
  metadata that `ffprobe` reads.
- Dry-run mode. It writes the report `dry-run.txt` and copies no files.
- Conflict detection for two source files with one destination path. The user
  resolves each conflict at the end of the run.
- Filename sanitization for the HiFi_NTFS preset. It also hardens each path
  component and defuses the reserved device names.
- A fast path for files of less than 100 MB. These files go to `unsorted/`.
  The environment variable `SORT_SIZE_THRESHOLD` changes this limit.
- A route to `unsupported/` for files with no metadata and for ffprobe errors.
- One progress bar for the count of files.
- `tests/run_tests.sh`. It has unit tests for the helper functions and dry-run
  integration tests with ffmpeg fixtures.
- Project documentation: `README.md`, `CLAUDE.md`, `LICENSE.md`,
  `THIRD-PARTY-NOTICES.md`, and this file.
