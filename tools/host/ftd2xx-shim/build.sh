#!/bin/sh
# Build the ftd2xx stand-in (32-bit, ISP_Tool.exe is 32-bit PE).
# Two calling conventions are produced because the Delphi side may declare the
# D2XX functions either way; a mismatch shows up as an EAccessViolation.
set -eu
cd "$(dirname "$0")"
CC=i686-w64-mingw32-gcc
FLAGS="-shared -O2 -Wall -static-libgcc -Wl,--kill-at"
$CC $FLAGS -o ftd2xx.dll ftd2xx.c
$CC $FLAGS -DFTAPI=__stdcall -o ftd2xx-stdcall.dll ftd2xx.c
for f in ftd2xx.dll ftd2xx-stdcall.dll; do
	printf '%-22s %6s bytes  exports: %s\n' "$f" "$(stat -c %s $f)" \
		"$(i686-w64-mingw32-objdump -p $f | sed -n '/Ordinal\/Name Pointer/,/^$/p' | grep -c FT_)"
done
