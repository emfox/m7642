#!/usr/bin/env python3
"""Nudge ISP_Tool's settings file before a run.

SpiFlashType defaults to "SPI", which makes the tool probe for a SPI flash chip
ID at startup; with our stand-in returning 0xFF it can never identify one and
keeps complaining ("detected: UNKNOWN4400", "Can't Find the Device Type !!").  The
device only has an eMMC, and the tool has a dedicated eMMC flow, so set that.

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

cfg.setdefault("ISPTool", {})["SpiFlashType"] = "eMMC"
if port is not None:
    cfg.setdefault("SpiProgram", {})["Port Index(0-1:LPT, 2-9:COM)"] = port
json.dump(cfg, open(path, "w"), indent="\t")
print("%s: SpiFlashType=eMMC%s" % (path, "" if port is None else ", Port Index=%d" % port))
