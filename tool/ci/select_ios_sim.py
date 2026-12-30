#!/usr/bin/env python3
"""Deterministic Xcode-SDK-matched iOS Simulator selector (Ref #313).

Why this exists:
- On GitHub's `macos-15` (`20261215.0925.1`) image, default `Xcode 16.4` builds
  against `iphonesimulator18.5`, while the image also ships `iOS 18.5`, `18.6`,
  `26.0`, `26.1`, and `26.2` runtimes.
- The previous inline `cands.sort(reverse=True)` selector always picked the
  newest bleeding-edge runtime (`iOS 26.2` / `iPhone 16e`). Diagnostic Run
  52661699679 proved `iOS 26.2` alone drove the VM to load average `637.22`,
  `16.6 MB` free RAM, 251 runtime processes, and timed out `bootstatus -b` at
  `254.42s` (vs `240s` budget) on `Status=4 Waiting on System App`.
- This helper strictly prefers simulators matching the active Xcode
  `iphonesimulator` SDK version (`major.minor`, then same `major`), never
  blindly jumping to a higher major runtime when a matching one is installed.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from typing import Any, Dict, List, Optional, Tuple

_VERSION_RE = re.compile(r"(\d+)\.(\d+)")
_RUNTIME_NUMS_RE = re.compile(r"(\d+)")


def parse_sdk_version(raw: str) -> Optional[Tuple[int, int]]:
    m = _VERSION_RE.search(raw or "")
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2)))


def parse_runtime_version(runtime_id: str) -> Optional[Tuple[int, int]]:
    if "iOS" not in runtime_id:
        return None
    nums = [int(n) for n in _RUNTIME_NUMS_RE.findall(runtime_id)]
    if not nums:
        return None
    major = nums[0]
    minor = nums[1] if len(nums) > 1 else 0
    return (major, minor)


def model_preference_rank(name: str) -> Tuple[int, str]:
    """Lower rank is better. Keeps standard modern iPhone viewport for layout E2E."""
    n = name.strip()
    if n == "iPhone 16":
        return (0, n)
    if n == "iPhone 16e":
        return (1, n)
    if n == "iPhone 15":
        return (2, n)
    if n == "iPhone 14":
        return (3, n)
    if "Pro Max" in n or "Plus" in n:
        return (6, n)
    if "Pro" in n:
        return (4, n)
    if "SE" in n:
        return (7, n)
    return (5, n)


def detect_sdk_version() -> Optional[Tuple[int, int]]:
    env_override = os.environ.get("IOS_SIM_PREFERRED_VERSION", "").strip()
    if env_override:
        parsed = parse_sdk_version(env_override)
        if parsed is not None:
            return parsed
    try:
        out = subprocess.check_output(
            ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        return parse_sdk_version(out)
    except Exception:
        return None


def select_simulator(
    devices_payload: Dict[str, Any],
    sdk_version: Optional[Tuple[int, int]],
) -> Tuple[Optional[Dict[str, Any]], List[str]]:
    """Select best available iPhone simulator and return (record, log_lines)."""
    devices_by_rt = devices_payload.get("devices") or {}
    candidates: List[Dict[str, Any]] = []
    runtime_counts: Dict[str, int] = {}

    for rt, xs in devices_by_rt.items():
        rt_ver = parse_runtime_version(rt)
        if rt_ver is None:
            continue
        if not isinstance(xs, list):
            continue
        avail_iphones = [
            x for x in xs
            if isinstance(x, dict)
            and x.get("isAvailable")
            and "iPhone" in str(x.get("name", ""))
            and x.get("udid")
        ]
        if avail_iphones:
            runtime_counts[f"{rt_ver[0]}.{rt_ver[1]}"] = len(avail_iphones)
        for x in avail_iphones:
            booted = x.get("state") == "Booted"
            name = str(x.get("name", ""))
            if sdk_version is not None:
                if rt_ver == sdk_version:
                    tier = 4 if booted else 3
                    ver_key = (0, 0)
                elif rt_ver[0] == sdk_version[0]:
                    tier = 2 if booted else 1
                    # Prefer closest minor to active SDK; on tie prefer newer minor.
                    ver_key = (abs(rt_ver[1] - sdk_version[1]), -rt_ver[1])
                else:
                    tier = 0
                    # Fallback when no runtime matches SDK major: pick lightest/lowest runtime,
                    # not the heaviest bleeding-edge major (e.g. avoid iOS 26.2 over 26.0).
                    ver_key = (rt_ver[0], rt_ver[1])
            else:
                tier = 2 if booted else 1
                ver_key = (rt_ver[0], rt_ver[1])

            model_rank, model_name = model_preference_rank(name)
            sort_key = (-tier, ver_key, model_rank, model_name, str(x["udid"]))
            candidates.append(
                {
                    "udid": str(x["udid"]),
                    "name": name,
                    "state": str(x.get("state", "")),
                    "runtime": rt,
                    "runtime_version": f"{rt_ver[0]}.{rt_ver[1]}",
                    "tier": tier,
                    "sort_key": sort_key,
                }
            )

    logs = [
        f"[SIM_SELECT] active_sdk={f'{sdk_version[0]}.{sdk_version[1]}' if sdk_version else 'unknown'}",
        f"[SIM_SELECT] available_iphone_runtimes={json.dumps(dict(sorted(runtime_counts.items())))}",
    ]
    if not candidates:
        logs.append("[SIM_SELECT] ERROR: no available iPhone simulators found")
        return None, logs

    candidates.sort(key=lambda c: c["sort_key"])
    chosen = dict(candidates[0])
    chosen.pop("sort_key", None)
    if sdk_version is not None and chosen["tier"] == 0:
        logs.append(
            f"[SIM_SELECT] WARNING: no runtime matches SDK major {sdk_version[0]}; "
            f"falling back to lowest available runtime iOS {chosen['runtime_version']}"
        )
    logs.append(
        f"[SIM_SELECT] selected udid={chosen['udid']} name={chosen['name']!r} "
        f"runtime=iOS {chosen['runtime_version']} state={chosen['state']} tier={chosen['tier']}"
    )
    return chosen, logs


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Select SDK-matched iOS Simulator")
    parser.add_argument(
        "--devices-json",
        default="",
        help="Optional path to `xcrun simctl list devices available -j` JSON (default: run xcrun)",
    )
    parser.add_argument(
        "--sdk-version",
        default="",
        help="Optional explicit iphonesimulator SDK version (e.g. 18.5)",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print full selected simulator JSON instead of bare UDID",
    )
    args = parser.parse_args(argv)

    if args.devices_json:
        with open(args.devices_json, "r", encoding="utf-8") as fh:
            payload = json.load(fh)
    else:
        raw = subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "available", "-j"],
            text=True,
        )
        payload = json.loads(raw)

    sdk_ver = parse_sdk_version(args.sdk_version) if args.sdk_version else detect_sdk_version()
    chosen, logs = select_simulator(payload, sdk_ver)
    for ln in logs:
        sys.stderr.write(f"{ln}\n")
    if chosen is None:
        return 1
    if args.json:
        print(json.dumps(chosen))
    else:
        print(chosen["udid"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
