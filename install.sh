#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Builds and installs a Mac print queue for an HP Smart Tank 520/540 that is
# plugged into a Windows PC and shared from there.
#
#   ./install.sh --host OFFICE-PC --share "HP Smart Tank 520_540 series"
#
#   --host NAME        name or IP address of the Windows PC
#   --share NAME       share name of the printer on that PC
#   --paper A4|Letter  default paper size (default: from the Mac's region)
#   --build-only       build everything into ./build and install nothing
#
# The libjpeg and hpcups build steps follow install.sh of
# https://github.com/maximiliangrishin-collab/HP_Smart_Tank_500_MacOS
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
DEST=/Library/Printers/HPSmartTankShared
BACKEND=/usr/libexec/cups/backend/winspool
QUEUE=HP_Smart_Tank_Shared
JPEG_V=9f
JPEG_URL="https://www.ijg.org/files/jpegsrc.v$JPEG_V.tar.gz"
JPEG_SHA=04705c110cb2469caa79fb71fba3d7bf834914706e9641a4589485c1f832565b

step() { printf '\n==> %s\n' "$*"; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'; }

HOST=""; SHARE=""; PAPER=""; BUILD_ONLY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --host|--share|--paper)
      [ $# -ge 2 ] || die "$1 needs a value"
      case "$1" in --host) HOST=$2 ;; --share) SHARE=$2 ;; --paper) PAPER=$2 ;; esac
      shift ;;
    --build-only) BUILD_ONLY=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done

# ---------------------------------------------------------------- checks
[ "$(uname -s)" = Darwin ] || die "this installer is for macOS"
[ "$(id -u)" -ne 0 ] || die "run it as your normal user, without sudo (it asks for the password itself)"
if [ "$BUILD_ONLY" = 0 ]; then
  if [ -z "$HOST" ] || [ -z "$SHARE" ]; then usage >&2; die "--host and --share are both needed"; fi
  case "$HOST" in *[!A-Za-z0-9._-]*) die "--host must be a plain computer name or IPv4 address, for example OFFICE-PC" ;; esac
  case "$SHARE" in */*|*\\*) die "--share must be only the printer's share name, without slashes" ;; esac
fi
if [ -z "$PAPER" ]; then
  region=$(defaults read -g AppleLocale 2>/dev/null || echo en_US)
  region=${region%%@*}; region=${region##*_}
  case "$region" in US|CA|MX|PH|CL|CO|VE|GT|PR|CR|SV|NI|PA|DO) PAPER=Letter ;; *) PAPER=A4 ;; esac
fi
case "$PAPER" in A4|Letter) ;; *) die "--paper must be A4 or Letter" ;; esac
if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null || true
  die "Apple's Command Line Tools are needed. Finish the installation in the window that opened, then run this again."
fi
if [ "$BUILD_ONLY" = 0 ] && [ -e "$BACKEND" ] && ! grep -q "$DEST" "$BACKEND"; then
  die "$BACKEND already exists and belongs to something else. Remove that first."
fi
JOBS=$(sysctl -n hw.ncpu)
echo "macOS $(sw_vers -productVersion), $(uname -m), $(python3 --version)"
mkdir -p "$BUILD"

# ---------------------------------------------------------------- build
step "Building libjpeg $JPEG_V"
J="$BUILD/jpeg"
if [ ! -f "$J/lib/libjpeg.a" ] || [ ! -f "$J/include/jpegint.h" ]; then
  tgz="$BUILD/jpegsrc.v$JPEG_V.tar.gz"
  [ -f "$tgz" ] || curl -fsSL --retry 3 -o "$tgz" "$JPEG_URL" || die "download failed: $JPEG_URL"
  [ "$(shasum -a 256 "$tgz" | cut -d' ' -f1)" = "$JPEG_SHA" ] || { rm -f "$tgz"; die "checksum mismatch for $JPEG_URL"; }
  rm -rf "$BUILD/jpeg-$JPEG_V"; tar xzf "$tgz" -C "$BUILD"
  # Built in a temporary folder and copied, because libjpeg's configure does not accept spaces in paths.
  T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
  cp -R "$BUILD/jpeg-$JPEG_V" "$T/src"
  ( cd "$T/src" && ./configure --prefix="$T/out" --disable-shared -q CFLAGS="-O2 -w" >/dev/null \
    && make -s -j"$JOBS" >/dev/null && make -s install >/dev/null ) || die "libjpeg did not build"
  cp "$T/src/jpegint.h" "$T/out/include/"   # needed by hpcups, not installed by libjpeg
  rm -rf "$J"; cp -R "$T/out" "$J"
fi

step "Building HP's hpcups filter"
rm -rf "$BUILD/hpcups"; cp -R "$ROOT/driver/hpcups" "$BUILD/hpcups"
make -s -C "$BUILD/hpcups" -j"$JOBS" CC=clang CXX=clang++ JPEG=../jpeg JPEG_LIB=../jpeg/lib/libjpeg.a >/dev/null \
  || die "hpcups did not build"
file "$BUILD/hpcups/hpcups"

step "Building the Windows printing backend"
if [ ! -x "$BUILD/venv/bin/python" ]; then python3 -m venv "$BUILD/venv"; fi
"$BUILD/venv/bin/python" -m pip install -q --disable-pip-version-check -r "$ROOT/backend/requirements.txt"
( cd "$BUILD" && venv/bin/python -m PyInstaller --noconfirm --log-level ERROR --onedir --name winspool \
    --distpath dist --workpath work --specpath work "$ROOT/backend/winspool.py" ) || die "the backend did not build"
"$BUILD/dist/winspool/winspool" >/dev/null || die "the built backend does not start"

if [ "$BUILD_ONLY" = 1 ]; then step "Built into $BUILD. Nothing was installed."; exit 0; fi

# ---------------------------------------------------------------- install
step "Installing (your Mac password is needed)"
sudo -v
URI="winspool://$HOST/$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$SHARE")?datatype=XPS_PASS"
sudo rm -rf "$DEST"
sudo install -d -o root -g wheel -m 755 "$DEST"
sudo install -o root -g wheel -m 755 "$BUILD/hpcups/hpcups" "$DEST/hpcups"
sudo install -o root -g wheel -m 644 "$ROOT/driver/HP-Smart-Tank-520.ppd" "$DEST/HP-Smart-Tank-520.ppd"
sudo cp -R "$BUILD/dist/winspool" "$DEST/winspool"
sudo chown -R root:wheel "$DEST"; sudo chmod -R go-w,a+rX "$DEST"
printf '#!/bin/sh\nexec %s/winspool/winspool "$@"\n' "$DEST" > "$BUILD/winspool.sh"
sudo install -o root -g wheel -m 755 "$BUILD/winspool.sh" "$BACKEND"
sudo lpadmin -p "$QUEUE" -D "HP Smart Tank ($HOST)" -L "Shared from $HOST" -v "$URI" \
  -P "$DEST/HP-Smart-Tank-520.ppd" -o printer-is-shared=false -o auth-info-required=username,password \
  -o "PageSize=$PAPER" -o OutputMode=Best -E
sudo cupsenable "$QUEUE"; sudo cupsaccept "$QUEUE"

step "Done"
cat <<EOF
Open "Test page.pdf", press Cmd+P and choose "HP Smart Tank ($HOST)".
The Mac then asks for a name and password: use a Windows account on $HOST.
EOF
