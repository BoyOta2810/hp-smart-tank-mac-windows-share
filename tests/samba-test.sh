#!/bin/bash
# SPDX-License-Identifier: MIT
# Sends jobs from winspool.py to a throwaway Samba print server and compares the bytes that arrive.
# Linux, as root (for example in a container), with samba and impacket installed. Nothing is really printed.
#   PYTHON=/path/to/venv/bin/python tests/samba-test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; PY=${PYTHON:-python3}
W=$(mktemp -d); chmod 755 "$W"; fails=0
trap 'kill "$(cat "$W/pid/smbd.pid" 2>/dev/null)" 2>/dev/null; rm -rf "$W"' EXIT
mkdir -p "$W"/{p,l,s,c,pid,n,spool}; chmod 1777 "$W/spool"
echo 'test:' > "$W/printcap"
cat > "$W/lpq" </dev/null
cat > "$W/smb.conf" <<EOF
[global]
 workgroup=WORKGROUP
 smb ports=4456
 bind interfaces only=yes
 interfaces=lo
 rpc start on demand helpers=yes
 private dir=$W/p
 lock directory=$W/l
 state directory=$W/s
 cache directory=$W/c
 pid directory=$W/pid
 ncalrpc dir=$W/n
 log file=$W/log
 printing=bsd
 printcap name=$W/printcap
 load printers=no
 print command=cat %s >> $W/out.prn; rm %s
 lpq command=cat $W/lpq
 lpq cache time=1
 admin users=root
[Test Printer]
 path=$W/spool
 printer name=test
 printable=yes
 guest ok=no
EOF
printf 'pw1\npw1\n' | smbpasswd -c "$W/smb.conf" -s -a root >/dev/null || exit 1

export WINSPOOL_TEST_PORT=4456 DEVICE_URI='winspool://127.0.0.1/Test%20Printer?datatype=XPS_PASS' AUTH_USERNAME=root AUTH_PASSWORD=pw1
job() { "$PY" "$HERE/../backend/winspool.py" 1 me 'Test page' "$1" '' "${@:2}" 2>>"$W/err"; }
check() { if [ "$2" = "$3" ]; then echo "pass  $1"; else echo "FAIL  $1 (wanted $2, got $3)"; fails=$((fails + 1)); fi; }

head -c 6000001 /dev/urandom > "$W/big"
( sleep 12; smbd -D -s "$W/smb.conf" -l "$W" ) &
job 1 < "$W/big";                          check "waits for a PC that is off, then prints" 0 $?
sleep 1; cmp -s "$W/big" "$W/out.prn";     check "6 MB job arrives unchanged" 0 $?
rm -f "$W/out.prn"
job 2 "$W/big";                            check "file with two copies" 0 $?
sleep 1; cat "$W/big" "$W/big" | cmp -s - "$W/out.prn"; check "both copies arrive unchanged" 0 $?
job 1 < /dev/null;                         check "empty job is refused" 1 $?
AUTH_PASSWORD=wrong job 1 < "$W/big";      check "wrong password asks for the login again" 2 $?
( unset AUTH_USERNAME; job 1 < "$W/big" ); check "missing login asks for it" 2 $?
grep -q 'STATE: +offline-report' "$W/err"; check "offline state is reported" 0 $?
grep -qE 'pw1|wrong' "$W/err";             check "password is not logged" 1 $?
[ "$fails" = 0 ] || tail -20 "$W/err"
exit "$fails"
