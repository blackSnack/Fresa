#!/usr/bin/env python3
"""POSIX process lifecycle primitives for iOS Simulator E2E & rehearsal harnesses.

Subcommands:
  start-bg        Start a background process in its own process group and record its PGID to a PID file.
  stop-pidfile    Stop a PID-file-tracked process/group with bounded grace and SIGKILL escalation.
  reap-simctl-io  Reap orphaned `simctl io <UDID>` processes scoped strictly to one Simulator UDID.
  dump-diag       Print compact, bounded post-failure diagnostics without invoking hanging Xcode tools.

Stdlib-only; portable across macOS (BSD ps) and Linux (procps ps).
"""

from __future__ import annotations

import argparse
import datetime
import errno
import os
import signal
import subprocess
import sys
import tempfile
import time
from typing import Dict, List, Optional, Set, Tuple


POLL_INTERVAL_SEC = 0.05


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _log(msg: str) -> None:
    sys.stderr.write(f"{msg}\n")
    sys.stderr.flush()


def _atomic_write_text(path: str, content: str) -> None:
    parent = os.path.dirname(os.path.abspath(path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".ci_pid_", dir=parent)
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


def _remove_file_quietly(path: str) -> None:
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    except OSError:
        pass


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        return exc.errno != errno.ESRCH


def _pgid_alive(pgid: int) -> bool:
    if pgid <= 0:
        return False
    try:
        os.killpg(pgid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        return exc.errno != errno.ESRCH


def _is_zombie(pid: int) -> bool:
    """Return True if `pid` is in zombie state (best-effort via `ps`)."""
    try:
        out = subprocess.check_output(
            ["ps", "-o", "stat=", "-p", str(pid)],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=3,
        ).strip()
        return bool(out) and out.startswith("Z")
    except Exception:
        return False


def _send_target_signal(pid: int, sig: int, use_pgid: bool) -> bool:
    try:
        if use_pgid:
            os.killpg(pid, sig)
        else:
            os.kill(pid, sig)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        if exc.errno == errno.ESRCH:
            return False
        return True


def _target_alive(pid: int, use_pgid: bool) -> bool:
    if use_pgid:
        if not _pgid_alive(pid):
            return False
        if (not _pid_alive(pid)) or _is_zombie(pid):
            for _row_pid, row_pgid, _ppid, stat, _args in _list_processes():
                if row_pgid == pid and not stat.startswith("Z"):
                    return True
            return False
        return True
    if not _pid_alive(pid):
        return False
    return not _is_zombie(pid)


def _list_processes() -> List[Tuple[int, int, int, str, str]]:
    """Return list of (pid, pgid, ppid, stat, args) via portable BSD/GNU `ps`."""
    try:
        out = subprocess.check_output(
            ["ps", "-ww", "-eo", "pid=,pgid=,ppid=,stat=,args="],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        )
    except Exception:
        return []

    rows: List[Tuple[int, int, int, str, str]] = []
    for raw_line in out.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split(None, 4)
        if len(parts) < 5:
            continue
        try:
            pid = int(parts[0])
            pgid = int(parts[1])
            ppid = int(parts[2])
        except ValueError:
            continue
        stat = parts[3]
        args = parts[4]
        rows.append((pid, pgid, ppid, stat, args))
    return rows


def _ancestor_pids_and_pgids(
    rows: List[Tuple[int, int, int, str, str]],
) -> Tuple[Set[int], Set[int]]:
    by_pid: Dict[int, Tuple[int, int]] = {
        pid: (pgid, ppid) for pid, pgid, ppid, _stat, _args in rows
    }
    anc_pids: Set[int] = set()
    anc_pgids: Set[int] = set()
    cur = os.getpid()
    while cur > 1 and cur not in anc_pids:
        anc_pids.add(cur)
        info = by_pid.get(cur)
        if info is None:
            break
        pgid, ppid = info
        anc_pgids.add(pgid)
        if ppid == cur:
            break
        cur = ppid
    anc_pgids.add(os.getpgrp())
    return anc_pids, anc_pgids


def _parse_signal(name: str) -> int:
    key = name.strip().upper()
    if key.startswith("SIG"):
        key = key[3:]
    mapping = {
        "INT": signal.SIGINT,
        "TERM": signal.SIGTERM,
        "KILL": signal.SIGKILL,
        "HUP": signal.SIGHUP,
    }
    if key not in mapping:
        raise ValueError(f"Unsupported signal: {name}")
    return mapping[key]


def _wait_until_dead(pid: int, use_pgid: bool, timeout_sec: float) -> bool:
    deadline = time.monotonic() + max(0.0, timeout_sec)
    while time.monotonic() < deadline:
        if not _target_alive(pid, use_pgid):
            return True
        remaining = deadline - time.monotonic()
        if remaining > 0:
            time.sleep(min(POLL_INTERVAL_SEC, remaining))
    return not _target_alive(pid, use_pgid)


def _stop_target(
    pid: int,
    use_pgid: bool,
    initial_signal: int,
    grace_sec: float,
    term_grace_sec: float,
    kill_wait_sec: float,
    label: str,
) -> bool:
    """Stop `pid` (or `-pid` if `use_pgid`). Return True if dead when finished."""
    if not _target_alive(pid, use_pgid):
        return True

    _send_target_signal(pid, initial_signal, use_pgid)
    if _wait_until_dead(pid, use_pgid, grace_sec):
        return True

    if initial_signal != signal.SIGTERM:
        _log(
            f"[E2E_REAP] label={label} pid={pid} pgid_mode={use_pgid}: "
            f"alive after signal {initial_signal} ({grace_sec:.1f}s); escalating to SIGTERM"
        )
        _send_target_signal(pid, signal.SIGTERM, use_pgid)
        if _wait_until_dead(pid, use_pgid, term_grace_sec):
            return True

    _log(
        f"[E2E_REAP] label={label} pid={pid} pgid_mode={use_pgid}: "
        f"still alive; escalating to SIGKILL"
    )
    _send_target_signal(pid, signal.SIGKILL, use_pgid)
    dead = _wait_until_dead(pid, use_pgid, kill_wait_sec)
    if not dead:
        _log(f"[E2E_REAP] label={label} pid={pid}: WARNING still alive after SIGKILL")
    return dead


def cmd_start_bg(args: argparse.Namespace) -> int:
    cmd = list(args.command)
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        _log("[E2E_BG] ERROR: missing command after --")
        return 2

    log_dir = os.path.dirname(os.path.abspath(args.log_file))
    if log_dir:
        os.makedirs(log_dir, exist_ok=True)

    with open(args.log_file, "ab") as log_fh:
        try:
            proc = subprocess.Popen(
                cmd,
                stdin=subprocess.DEVNULL,
                stdout=log_fh,
                stderr=subprocess.STDOUT,
                start_new_session=True,
                close_fds=True,
            )
        except FileNotFoundError as exc:
            _log(f"[E2E_BG] ERROR name={args.name}: command not found: {cmd[0]} ({exc})")
            return 127
        except PermissionError as exc:
            _log(f"[E2E_BG] ERROR name={args.name}: permission denied: {cmd[0]} ({exc})")
            return 126

    _atomic_write_text(args.pid_file, f"{proc.pid}\n")
    sys.stdout.write(f"{proc.pid}\n")
    sys.stdout.flush()
    return 0


def cmd_stop_pidfile(args: argparse.Namespace) -> int:
    pid_file = args.pid_file
    if not os.path.exists(pid_file):
        return 0

    try:
        raw = open(pid_file, encoding="utf-8").read().strip()
        pid = int(raw)
    except Exception:
        _remove_file_quietly(pid_file)
        return 0

    sig = _parse_signal(args.signal)
    # Only signal the process group when `pid` is actually a group leader and not our own group.
    rows = _list_processes()
    anc_pids, anc_pgids = _ancestor_pids_and_pgids(rows)
    if pid in anc_pids:
        _log(f"[E2E_REAP] refusing to kill ancestor pid={pid} from {pid_file}")
        _remove_file_quietly(pid_file)
        return 0

    use_pgid = (pid not in anc_pgids) and _pgid_alive(pid)
    dead = _stop_target(
        pid=pid,
        use_pgid=use_pgid,
        initial_signal=sig,
        grace_sec=args.grace,
        term_grace_sec=args.term_grace,
        kill_wait_sec=args.kill_wait,
        label=os.path.basename(pid_file),
    )
    _remove_file_quietly(pid_file)
    return 0 if dead else 1


def _matches_simctl_io_udid(cmdline: str, udid: str) -> bool:
    tokens = cmdline.split()
    if len(tokens) < 3:
        return False
    # Never match our own harness helper invocations.
    for tok in tokens:
        base = os.path.basename(tok)
        if base in ("proc_ops.py", "ios_e2e_harness.sh"):
            return False
    for idx in range(len(tokens) - 2):
        if (
            os.path.basename(tokens[idx]) == "simctl"
            and tokens[idx + 1] == "io"
            and tokens[idx + 2] == udid
        ):
            return True
    return False


def cmd_reap_simctl_io(args: argparse.Namespace) -> int:
    udid = args.udid.strip()
    if not udid:
        _log("[E2E_REAP] ERROR: empty UDID")
        return 2

    rows = _list_processes()
    anc_pids, anc_pgids = _ancestor_pids_and_pgids(rows)

    matches: List[Tuple[int, int, str]] = []
    for pid, pgid, _ppid, stat, cmdline in rows:
        if pid in anc_pids or stat.startswith("Z"):
            continue
        if _matches_simctl_io_udid(cmdline, udid):
            matches.append((pid, pgid, cmdline))

    if not matches:
        sys.stdout.write(f"[E2E_REAP] udid={udid} reaped=0\n")
        sys.stdout.flush()
        return 0

    all_dead = True
    for pid, pgid, _cmdline in matches:
        use_pgid = (pid == pgid) and (pgid not in anc_pgids)
        dead = _stop_target(
            pid=pid,
            use_pgid=use_pgid,
            initial_signal=signal.SIGTERM,
            grace_sec=args.grace,
            term_grace_sec=0.0,
            kill_wait_sec=args.kill_wait,
            label=f"simctl_io_{udid}",
        )
        if not dead:
            all_dead = False

    sys.stdout.write(f"[E2E_REAP] udid={udid} reaped={len(matches)}\n")
    sys.stdout.flush()
    return 0 if all_dead else 1


def _tail_text_file(path: str, max_lines: int, max_bytes: int = 16384) -> List[str]:
    try:
        with open(path, "rb") as fh:
            fh.seek(0, os.SEEK_END)
            size = fh.tell()
            fh.seek(max(0, size - max_bytes))
            raw = fh.read()
        if b"\x00" in raw:
            return ["<binary log omitted>"]
        lines = raw.decode("utf-8", errors="replace").splitlines()
        return lines[-max_lines:]
    except OSError as exc:
        return [f"<unreadable: {exc}>"]


def cmd_dump_diag(args: argparse.Namespace) -> int:
    state_dir = args.state_dir
    out_dir = args.out_dir
    udid = (args.udid or "").strip()

    lines: List[str] = []
    lines.append(f"[E2E_DIAG] === Bounded Failure Diagnostics ({_utc_now()}) ===")

    last_stage = "unknown"
    if state_dir:
        stage_file = os.path.join(state_dir, "last_stage.txt")
        if os.path.isfile(stage_file):
            try:
                last_stage = open(stage_file, encoding="utf-8").read().strip() or "unknown"
            except OSError:
                last_stage = "unreadable"
    lines.append(f"[E2E_DIAG] last_stage={last_stage}")

    # Tracked PID files
    if state_dir and os.path.isdir(state_dir):
        pid_files = sorted(
            f for f in os.listdir(state_dir) if f.endswith(".pid")
        )
        if pid_files:
            lines.append("[E2E_DIAG] tracked_pids:")
            for name in pid_files[: args.max_files]:
                full = os.path.join(state_dir, name)
                try:
                    pid_val = int(open(full, encoding="utf-8").read().strip())
                    alive = _pid_alive(pid_val) and not _is_zombie(pid_val)
                    pg_alive = _pgid_alive(pid_val)
                    lines.append(
                        f"  - {name}: pid={pid_val} alive={alive} pgid_alive={pg_alive}"
                    )
                except Exception:
                    lines.append(f"  - {name}: invalid_pid_file")
        else:
            lines.append("[E2E_DIAG] tracked_pids: none")

    # Active simctl io processes for UDID
    if udid:
        rows = _list_processes()
        anc_pids, _ = _ancestor_pids_and_pgids(rows)
        active_simctl = [
            (pid, pgid, cmdline)
            for pid, pgid, _ppid, stat, cmdline in rows
            if pid not in anc_pids
            and not stat.startswith("Z")
            and _matches_simctl_io_udid(cmdline, udid)
        ]
        lines.append(
            f"[E2E_DIAG] active_simctl_io(udid={udid}): count={len(active_simctl)}"
        )
        for pid, pgid, cmdline in active_simctl[:20]:
            lines.append(f"  - pid={pid} pgid={pgid} cmd={cmdline[:200]}")

    # Preserved artifact inventory
    if out_dir and os.path.isdir(out_dir):
        entries: List[Tuple[str, int]] = []
        for name in sorted(os.listdir(out_dir)):
            full = os.path.join(out_dir, name)
            if os.path.isfile(full):
                try:
                    entries.append((name, os.path.getsize(full)))
                except OSError:
                    entries.append((name, -1))
        lines.append(
            f"[E2E_DIAG] artifacts(out_dir={out_dir}): total_files={len(entries)}"
        )
        for name, size in entries[: args.max_files]:
            lines.append(f"  - {name} ({size} bytes)")
        if len(entries) > args.max_files:
            lines.append(f"  ... ({len(entries) - args.max_files} more files omitted)")

    # Bounded tail of tracked logs in state_dir
    if state_dir and os.path.isdir(state_dir) and args.tail_lines > 0:
        log_files = sorted(
            f for f in os.listdir(state_dir) if f.endswith(".log")
        )
        for name in log_files[:10]:
            full = os.path.join(state_dir, name)
            tail = _tail_text_file(full, args.tail_lines)
            if tail:
                lines.append(f"[E2E_DIAG] log_tail({name}, last {len(tail)} lines):")
                for tline in tail:
                    lines.append(f"  | {tline[:300]}")

    lines.append("[E2E_DIAG] === End Diagnostics ===")
    sys.stdout.write("\n".join(lines) + "\n")
    sys.stdout.flush()
    return 0


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="proc_ops.py")
    sub = parser.add_subparsers(dest="subcmd", required=True)

    p_start = sub.add_parser("start-bg")
    p_start.add_argument("--name", required=True)
    p_start.add_argument("--pid-file", required=True)
    p_start.add_argument("--log-file", required=True)
    p_start.add_argument("command", nargs=argparse.REMAINDER)

    p_stop = sub.add_parser("stop-pidfile")
    p_stop.add_argument("--pid-file", required=True)
    p_stop.add_argument("--grace", type=float, default=5.0)
    p_stop.add_argument("--term-grace", type=float, default=2.0)
    p_stop.add_argument("--kill-wait", type=float, default=5.0)
    p_stop.add_argument("--signal", default="TERM")

    p_reap = sub.add_parser("reap-simctl-io")
    p_reap.add_argument("--udid", required=True)
    p_reap.add_argument("--grace", type=float, default=5.0)
    p_reap.add_argument("--kill-wait", type=float, default=5.0)

    p_diag = sub.add_parser("dump-diag")
    p_diag.add_argument("--out-dir", default="")
    p_diag.add_argument("--udid", default="")
    p_diag.add_argument("--state-dir", default="")
    p_diag.add_argument("--max-files", type=int, default=50)
    p_diag.add_argument("--tail-lines", type=int, default=20)

    return parser


def main(argv: List[str]) -> int:
    if os.name != "posix":
        _log("[E2E_PROC] ERROR: POSIX operating system required.")
        return 2

    parser = _build_parser()
    args = parser.parse_args(argv)
    if args.subcmd == "start-bg":
        return cmd_start_bg(args)
    if args.subcmd == "stop-pidfile":
        return cmd_stop_pidfile(args)
    if args.subcmd == "reap-simctl-io":
        return cmd_reap_simctl_io(args)
    if args.subcmd == "dump-diag":
        return cmd_dump_diag(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
