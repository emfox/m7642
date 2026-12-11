#!/usr/bin/env python3
"""Nudge ISP_Tool's settings file before a run.

SpiFlashType: leave it at "SPI".

Two behaviours were measured:
  "SPI"  -- the tool probes for a SPI flash chip ID, our stand-in answers 0xFF, so
            it shows "detected: UNKNOWN4400 / Can't Find the Device Type !!" but
            starts normally and the UI is usable.
  "eMMC" -- those dialogs disappear, but the eMMC flow queries the device during
            startup and dies at 0x004cbc3b (read of address 0x1) because the
            stand-in has not answered with real data yet.
So SPI is the safe default until the shim can actually perform I2C; switch to
eMMC once it does (then the probe finds an eMMC and the dialogs go away by
themselves).

Port Index: 0-1 = LPT, 2-9 = COM.  The USB path is selected in the GUI's Config
dialog instead (it is not persisted in this file).
"""
import json
import os
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "isp_tool.json"
port = int(sys.argv[2]) if len(sys.argv) > 2 else None

cfg = {}
if os.path.exists(path):
    try:
        cfg = json.load(open(path))
    except Exception:
        cfg = {}

cfg.setdefault("ISPTool", {})["SpiFlashType"] = "SPI"
if port is not None:
    cfg.setdefault("SpiProgram", {})["Port Index(0-1:LPT, 2-9:COM)"] = port
json.dump(cfg, open(path, "w"), indent="\t")
print("%s: SpiFlashType=eMMC%s" % (path, "" if port is None else ", Port Index=%d" % port))
