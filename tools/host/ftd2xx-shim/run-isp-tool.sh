#!/bin/sh
# Run the vendor's ISP_Tool.exe against our ftd2xx stand-in instead of an FTDI board.
#
#   ./run-isp-tool.sh --log           # only decode/log what the tool sends (no bus access)
#   ./run-isp-tool.sh --i2c /dev/i2c-18
#
# The D2XX calls are __stdcall here by default: ISP_Tool.exe is Delphi, and a
# cdecl build dies with EAccessViolation as soon as FT_ListDevices returns.
# Use --cdecl only to confirm that.
#
# Requires: wine (32-bit) and the extracted package under ../.. (mt9652-isp).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=${MSTAR_ISP_PKG:-$HOME/coding/m7642-build/mt9652-isp/MT9652 常用工具及文档/ISP烧录}

mode=log
bus=/dev/i2c-18
conv=stdcall
while [ $# -gt 0 ]; do
	case "$1" in
	--log) mode=log; shift ;;
	--i2c) mode=i2c; bus=$2; shift 2 ;;
	--stdcall) conv=stdcall; shift ;;
	--cdecl) conv=cdecl; shift ;;
	*) echo "usage: $0 [--log | --i2c /dev/i2c-N] [--cdecl|--stdcall]" >&2; exit 2 ;;
	esac
done

[ -d "$PKG" ] || { echo "package dir not found: $PKG" >&2; exit 1; }
WORK=${MSTAR_ISP_WORK:-$HOME/coding/m7642-build/isp-tool-run}
mkdir -p "$WORK"
cp -f "$PKG/ISP_Tool.exe" "$WORK/" 2>/dev/null || true
if [ "$conv" = stdcall ]; then
	cp -f "$HERE/ftd2xx-stdcall.dll" "$WORK/ftd2xx.dll"
else
	cp -f "$HERE/ftd2xx.dll" "$WORK/ftd2xx.dll"
fi
rm -f "$WORK/ftd2xx-shim.log"

export MSTAR_SHIM_DESC=${MSTAR_SHIM_DESC:-Mstar USB Debug Tool A}
export MSTAR_SHIM_MODE=$mode
export MSTAR_SHIM_BUS=$bus
export MSTAR_SHIM_LOG="$WORK/ftd2xx-shim.log"

echo "mode=$mode conv=$conv bus=$bus"
echo "work=$WORK"
command -v wine >/dev/null || { echo "wine not installed -- install it or run this on a Windows box (see README.md)" >&2; exit 1; }
# A valid COM1 keeps the tool off the LPT path, which faults inside Wine; the
# bridge also captures anything it writes there.
pkill -f "isp-pty-bridge.py" 2>/dev/null || true
python3 "$HERE/isp-pty-bridge.py" --link /tmp/isp-com1 --log "$WORK/isp-pty.log" \
	>/dev/null 2>&1 &
BRIDGE=$!
trap 'kill $BRIDGE 2>/dev/null || true' EXIT INT TERM
sleep 1
mkdir -p "$HOME/.wine/dosdevices"
rm -f "$HOME/.wine/dosdevices/com1"
ln -s /tmp/isp-com1 "$HOME/.wine/dosdevices/com1"

cd "$WORK"
python3 "$HERE/set-isp-json.py" "$WORK/isp_tool.json" 2
exec wine ISP_Tool.exe
