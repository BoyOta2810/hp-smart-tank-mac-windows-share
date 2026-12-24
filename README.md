# HP Smart Tank 520/540 on a Mac, through a Windows PC

The HP Smart Tank 520 and 540 connect by USB only, and HP has no Mac driver for them on current macOS. If the printer is plugged into a **Windows PC that shares it on the network**, this project lets a Mac print to it from any app with Cmd+P.

It prints only. It does not scan.

If the printer is plugged **straight into your Mac**, use [HP_Smart_Tank_500_MacOS](https://github.com/maximiliangrishin-collab/HP_Smart_Tank_500_MacOS) instead. It handles USB and scanning, and this project is built on it.

> Not made, checked or supported by HP. HP and Smart Tank are trademarks of HP. Use at your own risk.

## What has been tested

The driver is installed and printing on one setup: **one HP Smart Tank 520, shared from one Windows PC, printing from one Apple silicon Mac on macOS 26.3.1**. Text, Cyrillic, colour and several pages printed there.

That Mac used an installer package made for that one PC. `install.sh` installs the same driver for any PC. The Smart Tank 540, Intel Macs and other macOS versions are untested.

If you try it, please open an issue and say what happened, whether it worked or not.

## Install

On the Windows PC:

1. Install HP's normal Windows driver and check that the PC itself can print.
2. Share the printer: *Settings > Bluetooth & devices > Printers & scanners >* your printer *> Printer properties > Sharing*. Note the **share name** there.
3. Make sure you have a Windows account with a password. The Mac signs in with it.

On the Mac:

1. Download this repository (*Code > Download ZIP*) and unzip it.
2. Open Terminal, type `cd ` with a space after it, drag the unzipped folder in and press Return.
3. Run this with your PC's name and the printer's share name:

   ```bash
   ./install.sh --host OFFICE-PC --share "HP Smart Tank 520_540 series"
   ```

   If the Mac can't find the PC by name, try `OFFICE-PC.local` or the PC's IP address.
4. Open `Test page.pdf`, press Cmd+P, choose **HP Smart Tank (OFFICE-PC)** and enter the Windows name and password when the Mac asks.

The installer needs Apple's free Command Line Tools and offers to install them. It downloads libjpeg, impacket and PyInstaller, builds everything on your Mac, and asks for your Mac password only at the end. `--paper A4` or `--paper Letter` sets the paper size, and `--build-only` builds without installing.

To remove everything, run `./uninstall.sh`.

## If it doesn't print

- **"Waiting for ... to be switched on"**: the Mac can't reach the PC. Check that the PC is awake, on the same network, and that file and printer sharing is on in Windows.
- **It keeps asking for a password**: use the account's real password. A Windows Hello PIN does not work. For a Microsoft account, use its email address and password.
- **The job disappears and nothing prints**: open an issue with the last lines of `/var/log/cups/error_log`. Check them for names you'd rather not publish.
- **Text looks blurred**: the queue prints in *Best* quality by default. Check that the document isn't a low-resolution scan.

## Why macOS's own Windows printing didn't work

macOS can already send jobs to a shared Windows printer, and here Windows accepted them, but nothing came out.

Windows labels each job with a data type. macOS's jobs arrive labelled `RAW`. [Microsoft says](https://learn.microsoft.com/en-us/previous-versions/troubleshoot/windows/win32/v4-print-driver-raw-mode-pcl-postscript) that newer "v4" Windows printer drivers need ready-made printer data to be labelled `XPS_PASS`. The same page that vanished as `RAW` printed as `XPS_PASS`, so the PC's HP driver is very probably a v4 one.

macOS has no setting for that label, so this project adds its own connection type:

```
app > macOS > hpcups (HP's filter: page to printer language) > winspool (this project: sends it as XPS_PASS) > Windows PC > printer
```

`winspool` speaks the Windows print protocol (MS-RPRN) over an encrypted connection. macOS keeps the Windows password and passes it along for each job; `winspool` never stores or logs it.

`winspool` doesn't depend on the printer model, so it may help with other shared printers that swallow Mac jobs. That is untested.

## What's here

| Path | What it is | Licence |
|---|---|---|
| `backend/winspool.py` | sends jobs to the Windows PC | MIT |
| `driver/hpcups/` | HP's print filter from HPLIP 3.25.8, ported to macOS | HP's own, per file: BSD, MIT or GPL |
| `driver/HP-Smart-Tank-520.ppd` | paper sizes, quality and colour options | from HPLIP |
| `install.sh`, `uninstall.sh`, everything else | | GPL-2.0-or-later |
| `tests/samba-test.sh` | checks `winspool` against a Samba print server on Linux | MIT |

`driver/PATCHES.md` lists every change to HP's code.

## Credits

- **HP**, for [HPLIP](https://sourceforge.net/projects/hplip/), whose open-source `hpcups` filter does the real printing work.
- **[maximiliangrishin-collab](https://github.com/maximiliangrishin-collab/HP_Smart_Tank_500_MacOS)**, who ported `hpcups` to macOS for this printer, fixed black disappearing from colour prints, and wrote the installer that `install.sh` is based on.
- **The Independent JPEG Group**, for libjpeg. This software is based in part on the work of the Independent JPEG Group.
- **[Impacket](https://github.com/fortra/impacket)**, which `winspool` uses to talk to Windows. This product includes software developed by SecureAuth Corporation (https://www.secureauth.com/) and Fortra (https://www.fortra.com).
- The code and this page were written with Claude, Anthropic's AI model.
