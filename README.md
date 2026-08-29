# Audiobookshelf Sorter

Audiobookshelf Sorter is a bash script. It reads all audio files in an input directory. It then copies the files into an output directory. The structure of the output directory comes from the metadata of each file. If two files go to the same destination, the script asks you what to do.

## Features

The script has these functions:

- It finds audio files in the input directory and in all subdirectories.
- It reads the author, the series, and the book title with `ffprobe`. It keeps multi-value tags and `Last, First` tags intact.
- It makes filenames that are safe for Windows and for Linux. It removes dots and spaces at the end of a name. It also defuses the reserved device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9).
- It sends files of less than 100 MB to `unsorted/`. It sorts larger files by metadata.
- It finds conflicts and lets you resolve each one.
- It has a dry-run mode. This mode makes a report and copies no files.
- It shows one progress bar for all files that it found.

## Prerequisites

The script needs these two items:

- Bash 4.0 or later.
- [ffmpeg](https://ffmpeg.org/), for the `ffprobe` command.

Install ffmpeg with the package manager of your system:

- Debian and Ubuntu: `sudo apt install ffmpeg`
- macOS: `brew install ffmpeg`
- Arch: `sudo pacman -S ffmpeg`

`jq` and `python3` are optional. If one of them is available, the script uses it to parse the JSON metadata. If neither is available, the script uses `sed` and `grep`.

## Usage

```bash
./sort.sh --input <directory> --output <directory> [--dry-run]
```

### Parameters

| Option | Required | Description |
| --- | --- | --- |
| `--input <dir>` | Yes | The directory that contains the audiobook files to sort |
| `--output <dir>` | Yes | The destination directory for the sorted files |
| `--dry-run` | No | Makes the report `dry-run.txt` and copies no files |
| `-h, --help` | No | Shows the usage information and stops |

### Environment variables

| Variable | Default | Description |
| --- | --- | --- |
| `SORT_SIZE_THRESHOLD` | `104857600` | The size limit in bytes. The script sends smaller files to `unsorted/`. The tests use this variable. |

### Examples

To sort audiobooks from `/media/books` into `/media/organized`, operate this command:
```bash
./sort.sh --input /media/books --output /media/organized
```

To see the result before you copy the files, operate this command:
```bash
./sort.sh --input ./mybooks --output ./sorted --dry-run
```

## Output Structure

```
output/
├── unsorted/                     # Files of less than 100 MB (input path kept)
│   ├── subfolder/
│   │   └── short_chapter.mp3
├── Author Name/
│   └── Book Series/
│       └── Book Title/
│           └── audiobook.m4b
├── unsupported/                  # Files with no metadata, or ffprobe errors
│   ├── chapter1.mp3
│   └── subfolder/
│       └── corrupted.flac
└── dry-run.txt                   # Dry-run mode only
```

## Conflict Resolution

A conflict occurs when two source files have the same destination path. The script records each conflict. At the end of the run, the script shows each conflict to you.

For each conflict, make one of these three selections:

- **[A]** — Keep the first file. The script copied this file already.
- **[B]** — Replace the first file with the second file.
- **[C]** — Move the two files to `unsupported/`.

In dry-run mode, the script writes the conflicts to `dry-run.txt`. It asks you no questions.

## Supported Formats

mp3, m4b, m4a, ogg, oga, opus, flac, aac, wma, wav, aiff, aif, ape, wv, asf, ac3, amr, au, mid, midi, mp2, mp4, pcm, ra, thd, voc

## Tests

To operate the test harness, run this command:

```bash
tests/run_tests.sh
```

The harness has unit tests for the helper functions of `sort.sh`. It also has
dry-run integration tests that build fixtures with ffmpeg. If ffmpeg is absent,
the integration tests skip themselves.

## Changelog

`CHANGELOG.md` records the notable changes of each version.

## License

This project uses the MIT license. Read `LICENSE.md` for the full text.

`THIRD-PARTY-NOTICES.md` names the external programs that the scripts call.
