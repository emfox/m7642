#!/bin/sh
# Build the ftd2xx stand-in DLL (32-bit, because ISP_Tool.exe is 32-bit PE).
set -eu
cd "$(dirname "$0")"
i686-w64-mingw32-gcc -shared -O2 -Wall -o ftd2xx.dll ftd2xx.c \
	-Wl,--kill-at -static-libgcc
echo "built: $(ls -l ftd2xx.dll | awk '{print $5}') bytes"
i686-w64-mingw32-objdump -p ftd2xx.dll | sed -n '/Export Address Table/,/^$/p' | head -25
