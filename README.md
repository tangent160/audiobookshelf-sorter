# Audiobookshelf Sorter

A bash script that recursively scans an input directory for audio files, sorts them into an organized output structure based on metadata, and handles conflicts interactively.

## Features

- Recursive discovery of supported audio file formats
- Metadata extraction via `ffprobe` (author, series, book title); multi-value or `Last, First` tags are kept intact rather than mangled
- Cross-platform filename sanitization (Windows + Linux safe), including NTFS hardening: trailing dots/spaces are stripped and reserved device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9) are defused
- Size-based routing: files < 100 MB go to `unsorted/`, larger files are sorted by metadata
- Conflict detection with interactive resolution
- Dry-run mode generating a report instead of copying files
- Overall progress bar across all discovered files

## Prerequisites

- Bash 4.0+
- [ffmpeg](https://ffmpeg.org/) (specifically `ffprobe`) — installed via system package manager:
  - Debian/Ubuntu: `sudo apt install ffmpeg`
  - macOS: `brew install ffmpeg`
  - Arch: `sudo pacman -S ffmpeg`

Optional: `jq` or `python3` are used for more robust metadata (JSON) parsing if available; the script falls back to `sed`/`grep` otherwise.

## Usage

```bash
./sort.sh --input <directory> --output <directory> [--dry-run]
```

### Parameters

| Option | Required | Description |
| --- | --- | --- |
| `--input <dir>` | Yes | Directory containing audiobook files to sort |
| `--output <dir>` | Yes | Destination directory for organized output |
| `--dry-run` | No | Generate `dry-run.txt` report without copying files |
| `-h, --help` | No | Show usage information and exit |

### Examples

Sort audiobooks from `/media/books` to `/media/organized`:
```bash
./sort.sh --input /media/books --output /media/organized
```

Preview what would happen without copying anything:
```bash
./sort.sh --input ./mybooks --output ./sorted --dry-run
```

## Output Structure

```
output/
├── unsorted/                     # Files <100 MB (path preserved from input)
│   ├── subfolder/
│   │   └── short_chapter.mp3
├── Author Name/
│   └── Book Series/
│       └── Book Title/
│           └── audiobook.m4b
├── unsupported/                  # Files missing metadata or ffprobe failures
│   ├── chapter1.mp3
│   └── subfolder/
│       └── corrupted.flac
└── dry-run.txt                   # Only in dry-run mode
```

## Conflict Resolution

If two source files would copy to the same destination path, a conflict is recorded. At the end of processing, each conflict is presented interactively:

- **[A]** — Keep the first file (already copied)
- **[B]** — Replace with the second file
- **[C]** — Move both files to `unsupported/`

In dry-run mode, conflicts are listed in `dry-run.txt` instead of prompting.

## Supported Formats

mp3, m4b, m4a, ogg, oga, opus, flac, aac, wma, wav, aiff, aif, ape, wv, asf, ac3, amr, au, mid, midi, mp2, mp4, pcm, ra, thd, voc
