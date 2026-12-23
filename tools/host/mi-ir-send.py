#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Send a Mi Home cloud IR key using the *current* virtual-remote DID.

Xiaomi cloud returns brand-paired IR remotes under a speaker via
/v2/irdevice/controllers.  The DID of such a remote is not stable: regenerating
the remote in Mi Home or rebooting the parent speaker creates a new DID and
retires the old one.  mihome-ctl's cached mi-ir.json then points at the retired
remote: the cloud either answers `-6 no permit` or accepts the click but nothing
is emitted.

This helper never trusts the cache.  It asks the cloud for the current
controller list, picks the remote by name, reads its current keys and sends the
requested key with the current controller_id.  On a cloud error it refreshes
once and retries, because the DID can rotate between the query and the click.
"""

from __future__ import annotations

import argparse
import glob
import os
import sys
import time

# Find the mihome-ctl package without assuming which Python the CLI uses.
_home = os.path.expanduser("~")
for _site in glob.glob(os.path.join(_home, ".local/share/uv/tools/mihome-ctl/lib/python*/site-packages")):
    if _site not in sys.path:
        sys.path.insert(0, _site)

try:
    from mihome_ctl.config import StateDir
    from mihome_ctl.session import new_connector
    from mihome_ctl.core.cloudapi import api, fetch_devices
except ImportError as exc:  # pragma: no cover - depends on host setup
    print(f"ERROR: cannot import mihome_ctl ({exc})", file=sys.stderr)
    sys.exit(2)

REGION = os.environ.get("MIHOME_REGION", "cn")


def controllers(conn, parent):
    resp = api(conn, REGION, "/v2/irdevice/controllers", {"parent_id": parent})
    if not isinstance(resp, dict) or resp.get("code") != 0:
        return None, resp
    result = resp.get("result") or {}
    return result.get("controllers") or [], resp


def find_parents(conn, remote_name):
    """Return speaker DIDs whose current controller list contains remote_name."""
    parents = []
    devices = fetch_devices(conn, [REGION])
    for did, info in devices.items():
        model = info.get("model") or ""
        if not model.startswith("xiaomi.wifispeaker."):
            continue
        rows, _ = controllers(conn, did)
        if rows and any(
            isinstance(r, dict) and str(r.get("name", "")) == remote_name
            for r in rows
        ):
            parents.append(did)
    return parents


def find_remote(conn, parent, remote_name):
    rows, resp = controllers(conn, parent)
    if rows is None:
        return None, None, resp
    for row in rows:
        if isinstance(row, dict) and str(row.get("name", "")) == remote_name:
            return str(row.get("did")), row, resp
    return None, None, resp


def find_key(keys, key_name):
    q = key_name.upper()
    exact = None
    for item in keys:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name", "")).upper()
        display = str(item.get("display_name", "")).upper()
        if q == name:
            exact = item
            break
        if exact is None and q in (name + display):
            exact = item
    return exact


def send_once(conn, parent, remote_name, key_name, repeat):
    did, row, resp = find_remote(conn, parent, remote_name)
    if not did:
        return False, {"error": "remote not found under parent", "parent": parent,
                       "remote": remote_name, "response": resp}

    info = api(conn, REGION, "/v2/irdevice/controller/info", {"did": did})
    result = (info or {}).get("result") if isinstance(info, dict) else None
    controller_id = 0
    if isinstance(result, dict):
        try:
            controller_id = int(result.get("controller_id") or 0)
        except (TypeError, ValueError):
            controller_id = 0

    keys_resp = api(conn, REGION, "/v2/irdevice/controller/keys", {"did": did})
    keys = []
    if isinstance(keys_resp, dict) and isinstance(keys_resp.get("result"), dict):
        keys = keys_resp["result"].get("keys") or []
    key = find_key(keys, key_name)
    if key is None:
        return False, {"error": "key not found", "did": did, "key": key_name}

    payload = {"did": did, "key_id": int(key["id"])}
    if controller_id:
        payload["controller_id"] = controller_id

    last = None
    for attempt in range(max(1, repeat)):
        r = api(conn, REGION, "/v2/irdevice/controller/key/click", payload)
        last = r
        if isinstance(r, dict) and r.get("code") == 0:
            if attempt + 1 < max(1, repeat):
                time.sleep(0.15)
            continue
        return False, {"error": "cloud rejected click", "attempt": attempt,
                       "did": did, "controller_id": controller_id, "key": key_name,
                       "response": r}

    return True, {"did": did, "controller_id": controller_id, "key": key_name,
                  "payload": payload, "response": last}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--remote", default=os.environ.get("REMOTE", "电视"))
    ap.add_argument("--key", default=os.environ.get("KEY", "POWER"))
    ap.add_argument("--parent", default=os.environ.get("MIHOME_IR_PARENT", ""))
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    state = StateDir.resolve()
    conn, _ = new_connector(state)

    parents = [args.parent] if args.parent else find_parents(conn, args.remote)
    if not parents:
        print(f"ERROR: no speaker controller named {args.remote!r}", file=sys.stderr)
        return 2

    last = None
    for parent in parents:
        for attempt in range(2):  # refresh-and-retry once if the DID rotated
            ok, detail = send_once(conn, parent, args.remote, args.key, args.repeat)
            last = detail
            if ok:
                detail["parent"] = parent
                if args.json:
                    print(json.dumps(detail, ensure_ascii=False))
                else:
                    print(f"ir-send: {args.key} -> {args.remote} "
                          f"(did {detail['did']}, parent {parent}) ok")
                return 0
            # A retired DID usually shows up as -6/no permit or "remote not found";
            # re-read the controller list on the next attempt.
            if attempt == 0:
                time.sleep(0.5)

    if args.json:
        print(json.dumps(last or {}, ensure_ascii=False))
    else:
        print(f"ir-send: FAILED {args.key} -> {args.remote}: {last}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
