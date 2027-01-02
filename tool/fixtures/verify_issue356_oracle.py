#!/usr/bin/env python3
"""Parse and strictly validate the single `[E356_ORACLE]` JSON line from #356 E2E logs."""

from __future__ import annotations

import argparse
import json
import pathlib
import sys


EXPECTED_TONES = {
    "alpha": 440.0,
    "partialHead": 440.0,
    "partialTail": 880.0,
    "track2": 660.0,
    "delayed": 440.0,
}

REQUIRED_TRUE_FLAGS = (
    "silenceRejected",
    "truncatedRejected",
    "realDbSwapRejected",
    "restoredDbVerified",
)


def parse_and_validate_log(log_text: str) -> dict[str, object]:
    matches: list[str] = []
    for raw_line in log_text.splitlines():
        line = raw_line.strip()
        if line.startswith("[E356_ORACLE] "):
            matches.append(line[len("[E356_ORACLE] ") :].strip())
    if len(matches) != 1:
        raise ValueError(
            f"Expected exactly 1 [E356_ORACLE] JSON line, found {len(matches)}"
        )

    payload = json.loads(matches[0])
    if not isinstance(payload, dict):
        raise ValueError("Oracle payload must be a JSON object")

    for key, expected_hz in EXPECTED_TONES.items():
        entry = payload.get(key)
        if not isinstance(entry, dict):
            raise ValueError(f"Missing tone object for {key!r}")
        hz = entry.get("hz")
        if hz != expected_hz:
            raise ValueError(f"{key}.hz expected {expected_hz}, got {hz!r}")
        for num_field in ("rms", "power", "samples", "bytes", "playedMs"):
            val = entry.get(num_field)
            if not isinstance(val, (int, float)) or isinstance(val, bool) or val <= 0:
                raise ValueError(f"{key}.{num_field} must be > 0, got {val!r}")
        ratio = entry.get("ratio")
        if ratio != "inf":
            if (
                not isinstance(ratio, (int, float))
                or isinstance(ratio, bool)
                or ratio < 10.0
            ):
                raise ValueError(f"{key}.ratio must be >= 10.0 or 'inf', got {ratio!r}")

    if payload.get("gapScheduled") is not False:
        raise ValueError(
            f"gapScheduled must be strictly false, got {payload.get('gapScheduled')!r}"
        )

    for flag in REQUIRED_TRUE_FLAGS:
        if payload.get(flag) is not True:
            raise ValueError(f"{flag} must be strictly true, got {payload.get(flag)!r}")

    return payload


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", required=True, help="Path to flutter test output log")
    parser.add_argument("--out-json", required=True, help="Path to write validated JSON")
    parser.add_argument("--provenance", default="{}", help="Optional JSON string metadata")
    args = parser.parse_args()

    log_path = pathlib.Path(args.log)
    if not log_path.is_file():
        print(f"FAIL: missing log file {log_path}", file=sys.stderr)
        return 1

    log_text = log_path.read_text(encoding="utf-8", errors="replace")
    oracle = parse_and_validate_log(log_text)
    prov = json.loads(args.provenance) if args.provenance else {}
    out = {
        "status": "PASS",
        "provenance": prov,
        "oracle": oracle,
    }
    out_path = pathlib.Path(args.out_json)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
