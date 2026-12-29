#!/usr/bin/env python3
"""Portable POSIX process-group timeout & cleanup supervisor for CI harnesses.

Runs a target command in its own POSIX session/process group (`start_new_session=True`)
with a hard wall-clock budget. On timeout, incoming SIGINT/SIGTERM, or lingering
grandchildren after child exit, sends SIGTERM to the entire process group, waits a
bounded grace period, and escalates to SIGKILL until zero processes remain in the group.

Stdlib-only; works identically on macOS and Linux CI runners without GNU coreutils.
"""

from __future__ import annotations

import argparse
import errno
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
from typing import Any, Dict, List, Optional, Tuple


DEFAULT_GRACE_SEC = 5.0
DEFAULT_KILL_WAIT_SEC = 5.0
DEFAULT_TIMEOUT_EXIT_CODE = 124
POLL_INTERVAL_SEC = 0.05


def _log(msg: str) -> None:
    sys.stderr.write(f"{msg}\n")
    sys.stderr.flush()


def _atomic_write_text(path: str, content: str) -> None:
    parent = os.path.dirname(os.path.abspath(path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".ci_tmp_", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(content)
        os.replace(tmp_path, path)
    except BaseException:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def _remove_file_quietly(path: Optional[str]) -> None:
    if not path:
        return
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    except OSError:
        pass


def _pgid_has_survivors(pgid: int) -> bool:
    """Return True if at least one process still exists in process group `pgid`."""
    try:
        os.killpg(pgid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        if exc.errno == errno.ESRCH:
            return False
        return True


def _send_pgid_signal(pgid: int, sig: int) -> bool:
    """Send `sig` to process group `pgid`. Return False if the group no longer exists."""
    try:
        os.killpg(pgid, sig)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        if exc.errno == errno.ESRCH:
            return False
        return True


def _reap_process_group(
    proc: subprocess.Popen[bytes],
    pgid: int,
    grace_sec: float,
    kill_wait_sec: float,
    label: str,
    reason: str,
) -> Tuple[bool, bool]:
    """Terminate process group `pgid` with SIGTERM -> bounded grace -> SIGKILL.

    Returns (escalated_sigkill, survivors_after_reap).
    """
    # Reap direct child first in case it already exited as a zombie.
    proc.poll()
    if proc.poll() is not None and not _pgid_has_survivors(pgid):
        return (False, False)

    _log(
        f"[CI_TIMEOUT] label={label} reason={reason} pgid={pgid}: "
        f"sending SIGTERM (grace={grace_sec:.2f}s)"
    )
    _send_pgid_signal(pgid, signal.SIGTERM)

    grace_deadline = time.monotonic() + max(0.0, grace_sec)
    while time.monotonic() < grace_deadline:
        proc.poll()
        if proc.poll() is not None and not _pgid_has_survivors(pgid):
            return (False, False)
        remaining = grace_deadline - time.monotonic()
        if remaining > 0:
            time.sleep(min(POLL_INTERVAL_SEC, remaining))

    proc.poll()
    if proc.poll() is not None and not _pgid_has_survivors(pgid):
        return (False, False)

    _log(
        f"[CI_TIMEOUT] label={label} reason={reason} pgid={pgid}: "
        f"still alive after {grace_sec:.2f}s grace; escalating to SIGKILL"
    )
    _send_pgid_signal(pgid, signal.SIGKILL)

    kill_deadline = time.monotonic() + max(0.5, kill_wait_sec)
    while time.monotonic() < kill_deadline:
        proc.poll()
        if proc.poll() is not None and not _pgid_has_survivors(pgid):
            return (True, False)
        remaining = kill_deadline - time.monotonic()
        if remaining > 0:
            time.sleep(min(POLL_INTERVAL_SEC, remaining))

    proc.poll()
    survivors = (proc.poll() is None) or _pgid_has_survivors(pgid)
    if survivors:
        _log(
            f"[CI_TIMEOUT] label={label} pgid={pgid}: "
            f"WARNING survivors still detected after SIGKILL wait ({kill_wait_sec:.2f}s)"
        )
    return (True, survivors)


def _write_summary(path: Optional[str], payload: Dict[str, Any]) -> None:
    if not path:
        return
    try:
        _atomic_write_text(path, json.dumps(payload, indent=2, sort_keys=True) + "\n")
    except OSError as exc:
        _log(f"[CI_TIMEOUT] WARNING failed to write summary json {path}: {exc}")


def _parse_args(argv: List[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="run_with_timeout.py",
        description="Run a command in its own POSIX process group with bounded timeout and reaping.",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        required=True,
        help="Hard wall-clock budget in seconds (> 0).",
    )
    parser.add_argument(
        "--grace",
        type=float,
        default=DEFAULT_GRACE_SEC,
        help=f"Grace period in seconds between SIGTERM and SIGKILL (default: {DEFAULT_GRACE_SEC}).",
    )
    parser.add_argument(
        "--kill-wait",
        type=float,
        default=DEFAULT_KILL_WAIT_SEC,
        help=f"Bounded wait in seconds after SIGKILL for OS reaping (default: {DEFAULT_KILL_WAIT_SEC}).",
    )
    parser.add_argument(
        "--timeout-exit-code",
        type=int,
        default=DEFAULT_TIMEOUT_EXIT_CODE,
        help=f"Exit code returned when command times out (default: {DEFAULT_TIMEOUT_EXIT_CODE}).",
    )
    parser.add_argument(
        "--pid-file",
        default=None,
        help="Optional file path to record child PGID while running; removed cleanly on exit.",
    )
    parser.add_argument(
        "--summary-json",
        default=None,
        help="Optional path to write a structured JSON execution summary.",
    )
    parser.add_argument(
        "--label",
        default="cmd",
        help="Short diagnostic label included in stderr logs and summary JSON.",
    )
    parser.add_argument(
        "--reap-on-exit",
        dest="reap_on_exit",
        action="store_true",
        default=True,
        help="Reap any lingering grandchildren in the process group after direct child exits (default: on).",
    )
    parser.add_argument(
        "--no-reap-on-exit",
        dest="reap_on_exit",
        action="store_false",
        help="Do not reap lingering grandchildren after direct child exits normally.",
    )
    parser.add_argument(
        "command",
        nargs=argparse.REMAINDER,
        help="Command and arguments to run (precede with --).",
    )
    args = parser.parse_args(argv)
    cmd = list(args.command)
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        parser.error("missing command to execute (pass `-- <command> [args...]`)")
    if args.timeout <= 0:
        parser.error("--timeout must be > 0")
    if args.grace < 0:
        parser.error("--grace must be >= 0")
    if args.kill_wait <= 0:
        parser.error("--kill-wait must be > 0")
    if not (1 <= args.timeout_exit_code <= 255):
        parser.error("--timeout-exit-code must be between 1 and 255")
    args.command = cmd
    return args


def main(argv: List[str]) -> int:
    if os.name != "posix":
        _log("[CI_TIMEOUT] ERROR: POSIX operating system required for process-group reaping.")
        return 2

    args = _parse_args(argv)
    started_at = time.monotonic()

    signal_state: Dict[str, Optional[int]] = {"signum": None}

    def _handle_signal(signum: int, _frame: Any) -> None:
        if signal_state["signum"] is None:
            signal_state["signum"] = signum

    prev_int = signal.signal(signal.SIGINT, _handle_signal)
    prev_term = signal.signal(signal.SIGTERM, _handle_signal)

    proc: Optional[subprocess.Popen[bytes]] = None
    pgid: Optional[int] = None
    status = "error"
    exit_code = 1
    escalated_sigkill = False
    survivors_after_reap = False

    try:
        try:
            proc = subprocess.Popen(
                args.command,
                start_new_session=True,
            )
        except FileNotFoundError as exc:
            _log(f"[CI_TIMEOUT] label={args.label} command not found: {args.command[0]} ({exc})")
            status = "not_found"
            exit_code = 127
            return exit_code
        except PermissionError as exc:
            _log(f"[CI_TIMEOUT] label={args.label} permission denied: {args.command[0]} ({exc})")
            status = "permission_denied"
            exit_code = 126
            return exit_code

        pgid = proc.pid
        if args.pid_file:
            _atomic_write_text(args.pid_file, f"{pgid}\n")

        deadline = started_at + args.timeout
        while True:
            rc = proc.poll()
            if rc is not None:
                if args.reap_on_exit and _pgid_has_survivors(pgid):
                    escalated_sigkill, survivors_after_reap = _reap_process_group(
                        proc=proc,
                        pgid=pgid,
                        grace_sec=args.grace,
                        kill_wait_sec=args.kill_wait,
                        label=args.label,
                        reason="lingering_process_group_after_exit",
                    )
                if rc >= 0:
                    exit_code = rc
                else:
                    exit_code = 128 + (-rc)
                status = "ok" if exit_code == 0 else "failed"
                break

            if signal_state["signum"] is not None:
                sig = signal_state["signum"]
                assert sig is not None
                escalated_sigkill, survivors_after_reap = _reap_process_group(
                    proc=proc,
                    pgid=pgid,
                    grace_sec=args.grace,
                    kill_wait_sec=args.kill_wait,
                    label=args.label,
                    reason=f"received_signal_{sig}",
                )
                status = "signaled"
                exit_code = 128 + sig
                break

            now = time.monotonic()
            if now >= deadline:
                elapsed = now - started_at
                _log(
                    f"[CI_TIMEOUT] label={args.label} timed out after {elapsed:.2f}s "
                    f"(budget={args.timeout:.2f}s, pgid={pgid})"
                )
                escalated_sigkill, survivors_after_reap = _reap_process_group(
                    proc=proc,
                    pgid=pgid,
                    grace_sec=args.grace,
                    kill_wait_sec=args.kill_wait,
                    label=args.label,
                    reason="timeout",
                )
                status = "timeout"
                exit_code = args.timeout_exit_code
                break

            time.sleep(min(POLL_INTERVAL_SEC, max(0.005, deadline - now)))

        return exit_code
    finally:
        # Last-resort safeguard if an unexpected exception interrupted monitoring.
        if proc is not None and pgid is not None:
            proc.poll()
            if proc.poll() is None or _pgid_has_survivors(pgid):
                _send_pgid_signal(pgid, signal.SIGKILL)
                try:
                    proc.wait(timeout=1.0)
                except subprocess.TimeoutExpired:
                    pass
                survivors_after_reap = _pgid_has_survivors(pgid)

        _remove_file_quietly(args.pid_file)
        elapsed_sec = round(time.monotonic() - started_at, 3)
        _write_summary(
            args.summary_json,
            {
                "label": args.label,
                "command": args.command,
                "status": status,
                "exit_code": exit_code,
                "elapsed_sec": elapsed_sec,
                "timeout_sec": args.timeout,
                "grace_sec": args.grace,
                "pgid": pgid,
                "escalated_sigkill": escalated_sigkill,
                "survivors_after_reap": survivors_after_reap,
            },
        )
        signal.signal(signal.SIGINT, prev_int)
        signal.signal(signal.SIGTERM, prev_term)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
