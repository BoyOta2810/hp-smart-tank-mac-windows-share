#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Removes everything install.sh put on the Mac.
set -uo pipefail
DEST=/Library/Printers/HPSmartTankShared
BACKEND=/usr/libexec/cups/backend/winspool
QUEUE=HP_Smart_Tank_Shared
echo "Removing the shared HP Smart Tank printer (your Mac password is needed)."
sudo -v || exit 1
if lpstat -p "$QUEUE" >/dev/null 2>&1; then sudo lpadmin -x "$QUEUE"; fi
if grep -qs "$DEST" "$BACKEND"; then sudo rm -f "$BACKEND"; fi
sudo rm -rf "$DEST"
echo "Done."
