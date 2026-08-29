# Third-Party Notices

This project contains no third-party code. It is one set of bash scripts. The
scripts call external programs that you install on your system. The project
does not distribute these programs, and it does not copy their source code or
their binaries.

As a result, this project has no required attribution notice. The list that
follows is for information only. It names the programs that the scripts call.

## Runtime programs

| Program | Role | License |
| --- | --- | --- |
| [ffmpeg](https://ffmpeg.org/) (`ffprobe`) | Required. It reads the metadata and the audio stream information. | LGPL-2.1-or-later, or GPL-2.0-or-later. The license depends on the build. |
| [jq](https://jqlang.org/) | Optional. It parses the JSON output of ffprobe. | MIT |
| [Python](https://www.python.org/) (`python3`) | Optional. It parses the JSON output of ffprobe when jq is absent. | PSF License |
| [GNU Coreutils](https://www.gnu.org/software/coreutils/) (`stat`, `numfmt`, `timeout`) | Required. Standard system commands. | GPL-3.0-or-later |
| [GNU Bash](https://www.gnu.org/software/bash/) | Required. Version 4.0 or later. | GPL-3.0-or-later |

If you distribute a bundle that includes one of these programs with this
project, obey the license of that program. Include the notice files that the
license requires.
