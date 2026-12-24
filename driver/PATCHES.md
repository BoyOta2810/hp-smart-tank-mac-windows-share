# Changes to HP's sources

`hpcups/` is the `hpcups` CUPS filter from **HPLIP 3.25.8** (`prnt/hpcups/`), plus three helper files from the same release. It was taken from [HP_Smart_Tank_500_MacOS](https://github.com/maximiliangrishin-collab/HP_Smart_Tank_500_MacOS), whose author ported it to macOS, and then compared with HP's own release. HP's licence headers are unchanged; see `COPYING.hplip`.

Changes made by that project:

| Change | Why |
|---|---|
| Added a `Makefile` | HPLIP's own build system does not target macOS |
| Built with `-DDISABLE_IMAGEPROCESSOR` | leaves out a closed x86 Linux library that only some laser printers use |
| D-Bus left undefined | it serves only HPLIP's Linux tray app |
| `common/utils.{c,h}` renamed to `hplip_utils.{c,h}`, includes updated | macOS file systems ignore case, and `utils.h` collides with hpcups' `Utils.h` |
| `io/hpmud/hpmud.h` copied | needed by `dbuscomm.h` |
| `genJPEGStrips.cpp`: `<malloc.h>` replaced by `<stdlib.h>` | `<malloc.h>` does not exist on macOS |
| `genPCLm.cpp`: path of the `utils.h` include | flat source folder |
| PPD: `*ColorModel RGB` asks for `cupsColorSpace 1` instead of `17` | black disappeared from colour prints |

Changes made here:

| Change | Why |
|---|---|
| Install folder is `/Library/Printers/HPSmartTankShared` (Makefile and PPD) | so the two projects can be installed side by side |
| Makefile comments translated to English | |
| PPD run through `clean_ppd.py` | drops rules for paper sizes that are not offered and sizes listed twice, sets the default to A4, shortens the name |

## Files without a licence header

Some small headers and tables in `hpcups/` have no header of their own; they come from the same HPLIP release and are covered by `COPYING.hplip`. `jccolor.c`, `jdatadbf.c` and `jinclude.h` are from the Independent JPEG Group's libjpeg (copyright Thomas G. Lane, and Dorian Goldstein for `jdatadbf.c`).
