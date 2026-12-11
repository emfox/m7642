#!/bin/sh
# run-isp-tool-com.sh -- run ISP_Tool with its COM port pointed at a pty, so the
#                        I2C it bit-bangs can be captured (and replayed).
#
# Why: the tool's own settings (isp_tool.json) show Port Index 0-1 = LPT,
# 2-9 = COM.  The LPT path executes a privileged 'out' and dies under Wine; the
# COM path just writes bytes to a file, and Wine maps com1 to whatever
# ~/.wine/dosdevices/com1 points at.
#
#   ./run-isp-tool-com.sh               # capture only
#   ./run-isp-tool-com.sh --bus 18      # capture and replay to /dev/i2c-18
#
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=${MSTAR_ISP_PKG:-$HOME/coding/m7642-build/mt9652-isp/MT9652 常用工具及文档/ISP烧录}
WORK=${MSTAR_ISP_WORK:-$HOME/coding/m7642-build/isp-tool-run}
LINK=${MSTAR_ISP_PTY:-/tmp/isp-com1}

bus=""
while [ $# -gt 0 ]; do
	case "$1" in
	--bus) bus=$2; shift 2 ;;
	*) echo "usage: $0 [--bus /dev/i2c-N]" >&2; exit 2 ;;
	esac
done

mkdir -p "$WORK"
[ -f "$WORK/ISP_Tool.exe" ] || cp -f "$PKG/ISP_Tool.exe" "$WORK/" 2>/dev/null || true

# Port Index 2 == COM1.  The tool rewrites this file on exit, so set it each run.
python3 - "$WORK/isp_tool.json" <<'PY'
import json, os, sys
p = sys.argv[1]
cfg = {}
if os.path.exists(p):
    try:
        cfg = json.load(open(p))
    except Exception:
        cfg = {}
cfg.setdefault("SpiProgram", {})["Port Index(0-1:LPT, 2-9:COM)"] = 2
json.dump(cfg, open(p, "w"), indent="\t")
print("isp_tool.json: Port Index = 2 (COM1)")
PY

pkill -f "isp-pty-bridge.py" 2>/dev/null || true
sleep 0.3
: > "$WORK/isp-pty.log"
# stdout stays on the terminal so the RX lines are visible live
python3 "$HERE/isp-pty-bridge.py" --link "$LINK" --log "$WORK/isp-pty.log" \
	${bus:+--bus "$bus"} 2>"$WORK/bridge.err" &
BRIDGE=$!
sleep 1

mkdir -p "$HOME/.wine/dosdevices"
rm -f "$HOME/.wine/dosdevices/com1"
ln -s "$LINK" "$HOME/.wine/dosdevices/com1"
echo "com1 -> $LINK"
echo "bridge pid $BRIDGE, log $WORK/isp-pty.log"

command -v wine >/dev/null || { echo "wine missing" >&2; exit 1; }
cd "$WORK"

# The COM path does not involve the ftd2xx stand-in at all, and leaving it in
# place makes the tool poll it and floods the terminal.  Move it aside.
if [ -f ftd2xx.dll ]; then
	mv -f ftd2xx.dll ftd2xx.dll.disabled
	echo "ftd2xx.dll moved aside (not used on the COM path)"
fi

trap 'kill $BRIDGE 2>/dev/null || true; [ -f ftd2xx.dll.disabled ] && mv -f ftd2xx.dll.disabled ftd2xx.dll' EXIT INT TERM
wine ISP_Tool.exe 2>"$WORK/wine.err"
