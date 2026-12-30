#!/usr/bin/env python3
"""Deterministic iOS Simulator launch + official `flutter drive --use-existing-app` runner.

Why this exists (Run 52665211345 root-cause analysis against Flutter 3.50.3):
- On `macos-15-intel` (iOS 18.5), `flutter drive --use-application-binary=Runner.app`
  calls `IOSSimulator.startApp()` (`flutter_tools/lib/src/ios/simulators.dart:542`),
  which passes `--disable-vm-service-publication` (`device.dart:1234`, disabling mDNS)
  and waits SOLELY on a single `xcrun simctl spawn <UDID> log stream --style json`
  subprocess started right before `simctl launch` with no readiness barrier.
- In Run 52665211345, A.1 spent 159s before VM Service connected (test itself: 6s)
  and exited with `lingering_process_group_after_exit`; A.2 and B.1 both showed a
  white `Runner.app` launch screen and hung silently for 300s until our SIGTERM
  killed `log stream`, producing the *symptom* message:
  `Error waiting for a debug connection: The log reader failed unexpectedly`
  `Application failed to start on attempt: 1`.
- This helper replaces the opaque 300s black box with separate, bounded, observable
  phases using Flutter's official `--use-existing-app=<vm_service_uri>` flag
  (`flutter_tools/lib/src/commands/drive.dart:84, 373-394`):
    1. Terminate stale bundle + reap stale `simctl spawn <UDID> log stream` processes
       scoped strictly to `<UDID>`.
    2. Bounded `xcrun simctl install` with exact `install_sec` measurement.
    3. Launch via `xcrun simctl launch --console-pty` with Flutter 3.50.3's exact
       simulator debug flags (preserving auth tokens; NO `--disable-service-auth-codes`),
       capturing direct process stdout via PTY while polling bounded `log show --last 2m`
       as fallback, and verifying real TCP reachability of the discovered port.
    4. At most 1 clean bounded relaunch if attempt 1 fails to expose a reachable VM URI,
       recording structured per-attempt diagnostics and `DiagnosticReports` hits.
    5. Run `flutter drive --no-pub --use-existing-app=<uri>` with bounded timeout and
       full process-group cleanup.

Stdlib-only; portable for unit testing on POSIX/Windows (PTY execution requires POSIX).
"""

from __future__ import annotations

import argparse
import datetime
import errno
import json
import os
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Sequence, Set, Tuple
from urllib.parse import urlparse


# Matches Flutter 3.50.3 `kVMServiceMessageRegExp` (`lib/src/vmservice.dart:48`).
VM_SERVICE_URI_RE = re.compile(
    r"The Dart VM service is listening on ((?:http|//)[a-zA-Z0-9:/=_\-\.\[\]]+)"
)

# Matches loopback VM Service HTTP/WS URLs with an auth token path segment so
# logs, stdout_tail, and summary errors never leak session auth tokens.
LOOPBACK_VM_URI_TOKEN_RE = re.compile(
    r"\b((?:https?|wss?)://(?:127\.0\.0\.1|localhost|\[::1\]):\d+)/([A-Za-z0-9._~+=-]+)(/ws\b|/)?"
)

MAX_ALLOWED_ATTEMPTS = 2

# Exact simulator debug launch flags from `DebuggingOptions.getIOSLaunchArguments`
# (`flutter_tools/lib/src/device.dart:1229-1266`) when invoked by `flutter drive`
# (`commands/drive.dart:231`: `startPausedDefault => true`).
DEFAULT_SIM_LAUNCH_ARGS: Tuple[str, ...] = (
    "--enable-dart-profiling",
    "--disable-vm-service-publication",
    "--start-paused",
    "--enable-checked-mode",
    "--verify-entry-points",
)

DEFAULT_BUNDLE_ID = "app.echospeak.echoApp"
DEFAULT_DRIVER = "test_driver/integration_test.dart"


def parse_vm_service_uri(text: str) -> Optional[str]:
    """Extract and normalize the first Dart VM Service URI from log/stdout text."""
    match = VM_SERVICE_URI_RE.search(text or "")
    if not match:
        return None
    raw = match.group(1).strip()
    if raw.startswith("//"):
        raw = f"http:{raw}"
    parsed = urlparse(raw)
    if parsed.scheme not in ("http", "https") or not parsed.hostname or not parsed.port:
        return None
    return raw


def redact_vm_service_uri(uri: str) -> str:
    """Keep scheme/host/port for logs while redacting the auth token path segment."""
    parsed = urlparse(uri)
    if not parsed.hostname or not parsed.port:
        return "<invalid>"
    has_token = bool(parsed.path.strip("/"))
    suffix = "/<redacted>/" if has_token else "/"
    return f"{parsed.scheme}://{parsed.hostname}:{parsed.port}{suffix}"


def redact_text_vm_service_uris(text: str) -> str:
    """Redact loopback VM Service auth tokens embedded in arbitrary log/error text."""
    if not text:
        return text

    def _repl(match: re.Match[str]) -> str:
        prefix = match.group(1)
        token = match.group(2)
        suffix = match.group(3) or ""
        if token == "<redacted>":
            return match.group(0)
        return f"{prefix}/<redacted>{suffix}"

    return LOOPBACK_VM_URI_TOKEN_RE.sub(_repl, text)


def _parse_log_timestamp_epoch(raw: Any) -> Optional[float]:
    """Parse macOS `log show --style json` timestamp strings into UTC epoch seconds."""
    if not isinstance(raw, str):
        return None
    s = raw.strip()
    if not s:
        return None
    # Normalize macOS "+0000" / "-0700" timezone offsets to "+00:00" for Python 3.9+ fromisoformat.
    if len(s) >= 5 and (s[-5] in "+-") and s[-4:].isdigit():
        s = f"{s[:-2]}:{s[-2:]}"
    if s.endswith("Z"):
        s = f"{s[:-1]}+00:00"
    if " " in s and "T" not in s:
        s = s.replace(" ", "T", 1)
    try:
        dt = datetime.datetime.fromisoformat(s)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    return dt.timestamp()


def _format_log_show_start(epoch_sec: float) -> str:
    dt = datetime.datetime.fromtimestamp(epoch_sec, tz=datetime.timezone.utc)
    return dt.strftime("%Y-%m-%d %H:%M:%S+0000")


def parse_log_show_vm_service_uri(
    stdout_text: str,
    *,
    min_timestamp_epoch: Optional[float] = None,
    rejected_uris: Optional[Set[str]] = None,
) -> Optional[str]:
    """Parse `xcrun simctl spawn <udid> log show --style json` output for a fresh VM URI.

    When `min_timestamp_epoch` is set, strictly requires JSON entries with parseable
    timestamps `>= min_timestamp_epoch` (fail-closed: never accepts untimestamped or
    pre-launch lines, preventing stale VM URI reuse from prior suites).
    """
    rejected = rejected_uris or set()
    stripped = (stdout_text or "").strip()
    if stripped.startswith("["):
        try:
            items = json.loads(stripped)
        except json.JSONDecodeError:
            return None if min_timestamp_epoch is not None else _scan_plain_lines(stdout_text, rejected)
        if isinstance(items, list):
            for item in reversed(items):
                if not isinstance(item, dict):
                    continue
                if min_timestamp_epoch is not None:
                    ev_epoch = _parse_log_timestamp_epoch(item.get("timestamp"))
                    if ev_epoch is None or ev_epoch < min_timestamp_epoch:
                        continue
                msg = str(item.get("eventMessage") or "")
                uri = parse_vm_service_uri(msg)
                if uri and uri not in rejected:
                    return uri
        return None

    # Fail closed if a launch cutoff timestamp is active and output is not JSON.
    if min_timestamp_epoch is not None:
        return None
    return _scan_plain_lines(stdout_text, rejected)


def _scan_plain_lines(text: str, rejected: Set[str]) -> Optional[str]:
    for line in reversed((text or "").splitlines()):
        uri = parse_vm_service_uri(line)
        if uri and uri not in rejected:
            return uri
    return None


def matches_stale_sim_log_stream(cmdline: str, udid: str) -> bool:
    """Return True iff `cmdline` is a `simctl spawn <udid> log stream` process."""
    target_udid = (udid or "").strip()
    if not target_udid:
        return False
    tokens = cmdline.split()
    if len(tokens) < 5:
        return False
    for tok in tokens:
        base = os.path.basename(tok)
        if base in ("ios_sim_drive.py", "proc_ops.py", "ios_e2e_harness.sh"):
            return False
    for idx in range(len(tokens) - 4):
        if (
            os.path.basename(tokens[idx]) == "simctl"
            and tokens[idx + 1] == "spawn"
            and tokens[idx + 2] == target_udid
            and tokens[idx + 3] == "log"
            and tokens[idx + 4] == "stream"
        ):
            return True
    return False


def build_sim_launch_command(
    udid: str,
    bundle_id: str,
    launch_args: Sequence[str] = DEFAULT_SIM_LAUNCH_ARGS,
    xcrun_bin: str = "xcrun",
) -> List[str]:
    return [xcrun_bin, "simctl", "launch", "--console-pty", udid, bundle_id, *launch_args]


def build_log_stream_command(
    udid: str,
    app_name: str = "Runner",
    xcrun_bin: str = "xcrun",
) -> List[str]:
    predicate = (
        f'eventType = logEvent AND processImagePath ENDSWITH "{app_name}" '
        'AND eventMessage CONTAINS "Dart VM service"'
    )
    return [
        xcrun_bin,
        "simctl",
        "spawn",
        udid,
        "log",
        "stream",
        "--style",
        "compact",
        "--predicate",
        predicate,
    ]


def build_log_show_command(
    udid: str,
    app_name: str = "Runner",
    since_epoch: Optional[float] = None,
    xcrun_bin: str = "xcrun",
) -> List[str]:
    predicate = (
        f'eventType = logEvent AND processImagePath ENDSWITH "{app_name}" '
        'AND eventMessage CONTAINS "Dart VM service"'
    )
    time_args = (
        ["--start", _format_log_show_start(since_epoch)]
        if since_epoch is not None
        else ["--last", "10s"]
    )
    return [
        xcrun_bin,
        "simctl",
        "spawn",
        udid,
        "log",
        "show",
        *time_args,
        "--style",
        "json",
        "--predicate",
        predicate,
    ]


def resolve_dart_bin(flutter_bin: str = "flutter", dart_bin: str = "") -> str:
    """Resolve the Dart SDK binary matching `flutter_bin` (or explicit `dart_bin`)."""
    explicit = (dart_bin or "").strip()
    if explicit:
        return explicit
    resolved_flutter = (
        flutter_bin if (os.path.sep in flutter_bin or (os.altsep and os.altsep in flutter_bin)) else shutil.which(flutter_bin)
    )
    if resolved_flutter:
        bin_dir = os.path.dirname(resolved_flutter)
        for name in ("dart", "dart.exe"):
            candidate = os.path.join(bin_dir, name)
            if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
                return candidate
    return shutil.which("dart") or "dart"


def build_direct_driver_command(
    driver: str = DEFAULT_DRIVER,
    dart_bin: str = "dart",
) -> List[str]:
    """Run the host driver directly with `VM_SERVICE_URL` in env.

    Supports three driver artifacts:
    - Standalone AOT native binary (`dart compile exe`, zero Dart/Flutter SDK required)
    - Precompiled Dart kernel snapshot (`.dill`)
    - Source `.dart` file

    Avoids Flutter 3.50.3 `flutter drive --use-existing-app`, whose
    `reuseApplication()` leaves `_applicationPackage == null`, spawns an
    unfiltered `xcrun simctl spawn <udid> log stream` (flooding APSDaemon /
    mobileassetd noise), never cancels that subscription, and hangs/leaks the
    process group even after `Leaving the application running.` (observed in
    CI 52677738638 Group B.1: `All tests passed!` at 00:54, timed out at 148.5s).
    """
    low = str(driver).lower()
    if low.endswith(".dart") or low.endswith(".dill"):
        return [dart_bin, driver]
    return [driver]


def check_tcp_reachable(uri: str, timeout_sec: float = 1.5) -> bool:
    """Confirm the discovered VM Service loopback port actually accepts TCP connections."""
    parsed = urlparse(uri)
    host = parsed.hostname
    port = parsed.port
    if not host or not port:
        return False
    try:
        with socket.create_connection((host, port), timeout=timeout_sec):
            return True
    except OSError:
        return False


def _atomic_write_json(path: str, payload: Dict[str, Any]) -> None:
    parent = os.path.dirname(os.path.abspath(path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".ios_sim_drive_", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(payload, fh, indent=2, sort_keys=True)
            fh.write("\n")
        os.replace(tmp_path, path)
    except BaseException:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def _log_stderr(msg: str) -> None:
    sys.stderr.write(f"{msg}\n")
    sys.stderr.flush()


def _list_posix_processes() -> List[Tuple[int, int, str, str]]:
    try:
        out = subprocess.check_output(
            ["ps", "-ww", "-eo", "pid=,pgid=,stat=,args="],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        )
    except Exception:
        return []
    rows: List[Tuple[int, int, str, str]] = []
    for raw in out.splitlines():
        parts = raw.strip().split(None, 3)
        if len(parts) < 4:
            continue
        try:
            pid, pgid = int(parts[0]), int(parts[1])
        except ValueError:
            continue
        rows.append((pid, pgid, parts[2], parts[3]))
    return rows


def _send_pgid_signal(pgid: int, sig: int) -> None:
    if os.name != "posix" or pgid <= 0:
        return
    try:
        os.killpg(pgid, sig)
    except OSError:
        pass


def _pgid_alive(pgid: int) -> bool:
    if os.name != "posix" or pgid <= 0:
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


def _reap_proc_group(proc: Any, grace_sec: float = 5.0) -> None:
    if proc is None:
        return
    pid = getattr(proc, "pid", None)
    if os.name == "posix" and isinstance(pid, int) and pid > 0:
        _send_pgid_signal(pid, signal.SIGTERM)
        deadline = time.monotonic() + max(0.0, grace_sec)
        while time.monotonic() < deadline:
            if hasattr(proc, "poll"):
                proc.poll()
            if not _pgid_alive(pid):
                return
            time.sleep(0.05)
        _send_pgid_signal(pid, signal.SIGKILL)
        if hasattr(proc, "wait"):
            try:
                proc.wait(timeout=3.0)
            except Exception:
                pass
    else:
        try:
            proc.terminate()
            proc.wait(timeout=grace_sec)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass


def _find_recent_crash_reports(app_name: str, since_epoch: float) -> List[str]:
    diag_dir = os.path.expanduser("~/Library/Logs/DiagnosticReports")
    if not os.path.isdir(diag_dir):
        return []
    hits: List[str] = []
    try:
        for entry in sorted(os.listdir(diag_dir)):
            if not (entry.endswith(".ips") or entry.endswith(".crash")):
                continue
            if app_name.lower() not in entry.lower():
                continue
            full = os.path.join(diag_dir, entry)
            try:
                if os.path.getmtime(full) >= since_epoch - 2.0:
                    hits.append(entry)
            except OSError:
                continue
    except OSError:
        return []
    return hits[:10]


@dataclass
class AttemptResult:
    attempt: int
    status: str  # "ok" | "timeout" | "exited_early" | "unreachable_port" | "error"
    elapsed_sec: float = 0.0
    vm_service_uri: Optional[str] = None
    discovery_source: str = "none"  # "console_pty" | "log_show" | "none"
    tcp_reachable: bool = False
    exit_code: Optional[int] = None
    stdout_tail: List[str] = field(default_factory=list)
    crash_reports: List[str] = field(default_factory=list)
    pre_kill_screenshot: Optional[str] = None
    pre_kill_ps: List[str] = field(default_factory=list)
    pre_kill_diag_sec: Optional[float] = None
    pre_kill_launch_alive: Optional[bool] = None
    error: Optional[str] = None

    def to_public_dict(self) -> Dict[str, Any]:
        return {
            "attempt": self.attempt,
            "status": self.status,
            "elapsed_sec": round(self.elapsed_sec, 3),
            "vm_service_uri_redacted": (
                redact_vm_service_uri(self.vm_service_uri) if self.vm_service_uri else None
            ),
            "discovery_source": self.discovery_source,
            "tcp_reachable": self.tcp_reachable,
            "exit_code": self.exit_code,
            "stdout_tail": [redact_text_vm_service_uris(ln) for ln in self.stdout_tail[-40:]],
            "crash_reports": self.crash_reports,
            "pre_kill_screenshot": self.pre_kill_screenshot,
            "pre_kill_ps": [redact_text_vm_service_uris(ln) for ln in self.pre_kill_ps[:30]],
            "pre_kill_diag_sec": (
                round(self.pre_kill_diag_sec, 3) if self.pre_kill_diag_sec is not None else None
            ),
            "pre_kill_launch_alive": self.pre_kill_launch_alive,
            "error": redact_text_vm_service_uris(self.error) if self.error else None,
        }


class SimOps:
    """Injectable OS operations boundary so discovery/retry/fail-closed logic is unit-testable."""

    def reap_stale_log_streams(self, udid: str) -> int:
        if os.name != "posix":
            return 0
        rows = _list_posix_processes()
        my_pid = os.getpid()
        reaped = 0
        for pid, _pgid, stat, cmdline in rows:
            if pid == my_pid or stat.startswith("Z"):
                continue
            if matches_stale_sim_log_stream(cmdline, udid):
                try:
                    os.kill(pid, signal.SIGTERM)
                    reaped += 1
                except OSError:
                    pass
        if reaped:
            time.sleep(0.3)
        return reaped

    def is_app_installed(
        self,
        udid: str,
        bundle_id: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 15.0,
    ) -> bool:
        try:
            res = subprocess.run(
                [xcrun_bin, "simctl", "get_app_container", udid, bundle_id],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=max(0.5, min(20.0, timeout_sec)),
            )
            return res.returncode == 0
        except Exception:
            return False

    def get_app_data_container(
        self,
        udid: str,
        bundle_id: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 30.0,
    ) -> Optional[str]:
        per_try = max(1.0, min(30.0, timeout_sec))
        for attempt in range(2):
            try:
                res = subprocess.run(
                    [xcrun_bin, "simctl", "get_app_container", udid, bundle_id, "data"],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    text=True,
                    timeout=per_try,
                )
                if res.returncode == 0:
                    path = (res.stdout or "").strip()
                    if path and os.path.isdir(path):
                        return path
            except Exception:
                pass
            if attempt == 0:
                time.sleep(2.0)
        return None

    def write_suite_selector_files(
        self,
        udid: str,
        bundle_id: str,
        suite_name: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 15.0,
    ) -> List[str]:
        data_dir = self.get_app_data_container(
            udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=timeout_sec
        )
        if not data_dir:
            return []
        written: List[str] = []
        for sub in ("tmp", "Documents"):
            target_dir = os.path.join(data_dir, sub)
            try:
                os.makedirs(target_dir, exist_ok=True)
                fpath = os.path.join(target_dir, "echo_ci_suite.txt")
                with open(fpath, "w", encoding="utf-8", newline="\n") as fh:
                    fh.write(f"{suite_name.strip()}\n")
                written.append(fpath)
            except OSError:
                continue
        return written

    def remove_suite_selector_files(self, paths: Sequence[str]) -> None:
        for p in paths:
            try:
                os.unlink(p)
            except OSError:
                pass

    def get_app_size_bytes(self, app_path: str) -> Optional[int]:
        if not app_path or not os.path.exists(app_path):
            return None
        total = 0
        try:
            for root, _dirs, files in os.walk(app_path):
                for fn in files:
                    fp = os.path.join(root, fn)
                    try:
                        total += os.lstat(fp).st_size
                    except OSError:
                        continue
            return total
        except OSError:
            return None

    def terminate_app(
        self,
        udid: str,
        bundle_id: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 5.0,
    ) -> int:
        try:
            res = subprocess.run(
                [xcrun_bin, "simctl", "terminate", udid, bundle_id],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=max(0.5, min(15.0, timeout_sec)),
            )
            return res.returncode
        except Exception:
            return -1

    def install_app(
        self,
        udid: str,
        app_path: str,
        timeout_sec: float,
        xcrun_bin: str = "xcrun",
    ) -> Tuple[int, float, str]:
        t0 = time.monotonic()
        try:
            res = subprocess.run(
                [xcrun_bin, "simctl", "install", udid, app_path],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=timeout_sec,
            )
            return res.returncode, time.monotonic() - t0, (res.stdout or "").strip()
        except subprocess.TimeoutExpired:
            return 124, time.monotonic() - t0, f"simctl install timed out after {timeout_sec:.1f}s"

    def launch_console_session(
        self,
        cmd: List[str],
        env: Optional[Dict[str, str]] = None,
    ) -> Tuple[Any, Callable[[float], List[str]], Callable[[], None]]:
        """Launch `simctl launch --console-pty` attached to a real POSIX PTY.

        Returns (proc, drain_lines(timeout_sec), close_fn).
        """
        if os.name != "posix":
            raise RuntimeError("PTY launch requires POSIX (macOS CI runner).")
        import pty

        master_fd, slave_fd = pty.openpty()
        popen_kwargs: Dict[str, Any] = {
            "stdin": subprocess.DEVNULL,
            "stdout": slave_fd,
            "stderr": slave_fd,
            "start_new_session": True,
            "close_fds": True,
        }
        if env is not None:
            popen_kwargs["env"] = env
        proc = subprocess.Popen(cmd, **popen_kwargs)
        os.close(slave_fd)
        buf = bytearray()

        def drain_lines(timeout_sec: float) -> List[str]:
            lines: List[str] = []
            try:
                ready, _, _ = select.select([master_fd], [], [], max(0.0, timeout_sec))
            except (OSError, ValueError):
                return lines
            if not ready:
                return lines
            try:
                chunk = os.read(master_fd, 65536)
            except OSError:
                return lines
            if not chunk:
                return lines
            buf.extend(chunk)
            while b"\n" in buf:
                raw_line, rest = buf.split(b"\n", 1)
                del buf[:]
                buf.extend(rest)
                lines.append(raw_line.decode("utf-8", errors="replace").rstrip("\r"))
            return lines

        def close_fn() -> None:
            _reap_proc_group(proc, grace_sec=2.0)
            try:
                os.close(master_fd)
            except OSError:
                pass

        return proc, drain_lines, close_fn

    def start_log_stream_session(
        self,
        udid: str,
        app_name: str = "Runner",
        xcrun_bin: str = "xcrun",
    ) -> Optional[Tuple[subprocess.Popen, Callable[[], List[str]], Callable[[], None]]]:
        if os.name != "posix":
            return None
        cmd = build_log_stream_command(udid, app_name=app_name, xcrun_bin=xcrun_bin)
        try:
            proc = subprocess.Popen(
                cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
                close_fds=True,
            )
        except Exception:
            return None
        fd = proc.stdout.fileno() if proc.stdout is not None else -1
        buf = bytearray()

        def drain_stream() -> List[str]:
            lines: List[str] = []
            if fd < 0:
                return lines
            while True:
                try:
                    ready, _, _ = select.select([fd], [], [], 0.0)
                except (OSError, ValueError):
                    break
                if not ready:
                    break
                try:
                    chunk = os.read(fd, 16384)
                except OSError:
                    break
                if not chunk:
                    break
                buf.extend(chunk)
                while b"\n" in buf:
                    raw_line, rest = buf.split(b"\n", 1)
                    del buf[:]
                    buf.extend(rest)
                    lines.append(raw_line.decode("utf-8", errors="replace").rstrip("\r"))
            return lines

        def close_stream() -> None:
            _reap_proc_group(proc, grace_sec=1.5)
            try:
                if proc.stdout is not None:
                    proc.stdout.close()
            except OSError:
                pass

        return proc, drain_stream, close_stream

    def query_log_show(
        self,
        udid: str,
        app_name: str,
        since_epoch: Optional[float] = None,
        rejected_uris: Optional[Set[str]] = None,
        timeout_sec: float = 10.0,
        xcrun_bin: str = "xcrun",
    ) -> Optional[str]:
        cmd = build_log_show_command(
            udid,
            app_name=app_name,
            since_epoch=since_epoch,
            xcrun_bin=xcrun_bin,
        )
        try:
            res = subprocess.run(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=max(0.5, timeout_sec),
            )
            if res.returncode == 0:
                return parse_log_show_vm_service_uri(
                    res.stdout or "",
                    min_timestamp_epoch=since_epoch,
                    rejected_uris=rejected_uris,
                )
            return None
        except Exception:
            return None

    def tcp_reachable(self, uri: str, timeout_sec: float = 1.0) -> bool:
        return check_tcp_reachable(uri, timeout_sec=max(0.1, min(1.0, timeout_sec)))

    def find_crash_reports(self, app_name: str, since_epoch: float) -> List[str]:
        return _find_recent_crash_reports(app_name, since_epoch)

    def capture_pre_kill_screenshot(
        self,
        udid: str,
        out_path: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 3.0,
    ) -> Optional[str]:
        if not out_path:
            return None
        try:
            parent = os.path.dirname(os.path.abspath(out_path))
            if parent:
                os.makedirs(parent, exist_ok=True)
            res = subprocess.run(
                [xcrun_bin, "simctl", "io", udid, "screenshot", out_path],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=max(0.5, min(5.0, timeout_sec)),
            )
            if res.returncode == 0 and os.path.isfile(out_path) and os.path.getsize(out_path) > 0:
                return out_path
            return None
        except Exception:
            return None

    def snapshot_sim_processes(
        self,
        udid: str,
        app_name: str,
        timeout_sec: float = 2.0,
    ) -> List[str]:
        if os.name != "posix":
            return []
        try:
            res = subprocess.run(
                ["ps", "-axo", "pid=,ppid=,pgid=,stat=,etime=,command="],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=max(0.5, min(3.0, timeout_sec)),
            )
            if res.returncode != 0:
                return []
            needles = (
                udid.lower(),
                app_name.lower(),
                "simctl",
                "springboard",
                "launchd_sim",
                "installd",
                "diagnosticd",
            )
            hits: List[str] = []
            for raw in (res.stdout or "").splitlines():
                line = raw.strip()
                low = line.lower()
                if line and any(n in low for n in needles if n):
                    hits.append(redact_text_vm_service_uris(line[:280]))
                    if len(hits) >= 30:
                        break
            return hits
        except Exception:
            return []

    def run_flutter_drive(
        self,
        cmd: List[str],
        timeout_sec: float,
        grace_sec: float,
        env: Optional[Dict[str, str]] = None,
    ) -> Tuple[int, bool, float]:
        """Run driver process streaming redacted stdout/stderr live."""
        t0 = time.monotonic()
        popen_kwargs: Dict[str, Any] = {
            "stdout": subprocess.PIPE,
            "stderr": subprocess.STDOUT,
            "stdin": subprocess.DEVNULL,
        }
        if env is not None:
            popen_kwargs["env"] = env
        if os.name == "posix":
            popen_kwargs["start_new_session"] = True
        proc = subprocess.Popen(cmd, **popen_kwargs)

        def _pump() -> None:
            assert proc.stdout is not None
            while True:
                line = proc.stdout.readline()
                if not line:
                    break
                decoded = line.decode("utf-8", errors="replace")
                sys.stdout.write(redact_text_vm_service_uris(decoded))
                sys.stdout.flush()

        pump_thread = threading.Thread(target=_pump, daemon=True)
        pump_thread.start()

        timed_out = False
        reap_grace = max(0.5, min(grace_sec, 3.0))
        deadline = time.monotonic() + max(1.0, timeout_sec)
        while proc.poll() is None:
            if time.monotonic() >= deadline:
                timed_out = True
                break
            time.sleep(0.1)

        if timed_out:
            _log_stderr(
                f"[IOS_SIM_DRIVE] driver timed out after {timeout_sec:.1f}s; reaping process group"
            )
            _reap_proc_group(proc, grace_sec=reap_grace)
            pump_thread.join(timeout=2.0)
            if not pump_thread.is_alive() and proc.stdout is not None:
                try:
                    proc.stdout.close()
                except OSError:
                    pass
            return 124, True, time.monotonic() - t0

        rc = proc.returncode if proc.returncode is not None else 1
        # Reap any lingering children left in the driver process group.
        _reap_proc_group(proc, grace_sec=reap_grace)
        pump_thread.join(timeout=2.0)
        if not pump_thread.is_alive() and proc.stdout is not None:
            try:
                proc.stdout.close()
            except OSError:
                pass
        return rc, False, time.monotonic() - t0


def wait_for_tcp_reachable(
    ops: SimOps,
    uri: str,
    *,
    deadline: float,
    max_wait_sec: float = 5.0,
    poll_interval_sec: float = 0.25,
) -> bool:
    """Short TCP reachability polling loop strictly bounded by `deadline`."""
    poll_end = min(deadline, time.monotonic() + max(0.0, max_wait_sec))
    while True:
        remaining = poll_end - time.monotonic()
        probe_timeout = max(0.1, min(1.0, remaining if remaining > 0 else 0.1))
        if ops.tcp_reachable(uri, timeout_sec=probe_timeout):
            return True
        now = time.monotonic()
        if now >= poll_end:
            return False
        time.sleep(min(poll_interval_sec, max(0.0, poll_end - now)))


def discover_vm_service_attempt(
    *,
    ops: SimOps,
    attempt: int,
    udid: str,
    bundle_id: str,
    app_name: str,
    launch_timeout_sec: float,
    rejected_uris: Optional[Set[str]] = None,
    diag_dir: Optional[str] = None,
    tcp_wait_sec: float = 5.0,
    log_show_interval_sec: float = 2.0,
    log_show_initial_delay_sec: float = 3.0,
    xcrun_bin: str = "xcrun",
    sim_env: Optional[Dict[str, str]] = None,
) -> Tuple[AttemptResult, Optional[Callable[[], None]]]:
    """Launch app via `--console-pty` and discover a fresh TCP-reachable VM Service URI.

    On success, returns `(AttemptResult(status="ok", ...), close_session_fn)` so the
    caller keeps the app alive while `flutter drive --use-existing-app` runs.
    On failure, adds any rejected URI to `rejected_uris`, cleans up immediately, and
    returns `(result, None)`.
    """
    stale_set: Set[str] = rejected_uris if rejected_uris is not None else set()
    t0 = time.monotonic()
    wall_start = time.time()
    launch_cmd = build_sim_launch_command(udid, bundle_id, xcrun_bin=xcrun_bin)
    launch_env: Optional[Dict[str, str]] = None
    if sim_env:
        launch_env = dict(os.environ)
        for k, v in sim_env.items():
            key = k.strip()
            if key:
                launch_env[f"SIMCTL_CHILD_{key}"] = str(v)
    _log_stderr(
        f"[IOS_SIM_DRIVE] attempt={attempt} launching {bundle_id} on {udid} via --console-pty"
        + (f" sim_env_keys={sorted(sim_env.keys())}" if sim_env else "")
    )
    # Start a strictly-filtered real-time `log stream` BEFORE launching the app so
    # VM Service URIs are captured instantly without re-scanning the tracev3 archive.
    log_stream_session = None
    stream_starter = getattr(ops, "start_log_stream_session", None)
    if callable(stream_starter):
        try:
            log_stream_session = stream_starter(udid, app_name=app_name, xcrun_bin=xcrun_bin)
        except Exception:
            log_stream_session = None
    drain_stream: Callable[[], List[str]] = (
        log_stream_session[1] if log_stream_session is not None else (lambda: [])
    )
    close_stream: Callable[[], None] = (
        log_stream_session[2] if log_stream_session is not None else (lambda: None)
    )
    try:
        if launch_env is not None:
            try:
                proc, drain_lines, raw_close_fn = ops.launch_console_session(
                    launch_cmd, env=launch_env
                )
            except TypeError:
                proc, drain_lines, raw_close_fn = ops.launch_console_session(launch_cmd)
        else:
            proc, drain_lines, raw_close_fn = ops.launch_console_session(launch_cmd)
    except Exception as exc:
        close_stream()
        return (
            AttemptResult(
                attempt=attempt,
                status="error",
                elapsed_sec=time.monotonic() - t0,
                error=f"launch_console_failed: {exc}",
            ),
            None,
        )

    def close_fn() -> None:
        close_stream()
        raw_close_fn()

    def _collect_pre_kill_diag(launch_alive: Optional[bool]) -> Tuple[Optional[str], List[str], float, Optional[bool]]:
        d0 = time.monotonic()
        ps_lines = ops.snapshot_sim_processes(udid, app_name, timeout_sec=2.0)
        shot_saved: Optional[str] = None
        if diag_dir:
            shot_target = os.path.join(diag_dir, f"attempt{attempt}_pre_kill.png")
            shot_saved = ops.capture_pre_kill_screenshot(
                udid, shot_target, xcrun_bin=xcrun_bin, timeout_sec=3.0
            )
        return shot_saved, ps_lines, time.monotonic() - d0, launch_alive

    stdout_lines: List[str] = []
    deadline = t0 + max(1.0, launch_timeout_sec)
    next_log_show = t0 + log_show_initial_delay_sec
    discovered_uri: Optional[str] = None
    discovery_source = "none"

    try:
        while time.monotonic() < deadline:
            new_lines = drain_lines(min(0.25, max(0.0, deadline - time.monotonic())))
            for line in new_lines:
                stdout_lines.append(line)
                if len(stdout_lines) > 200:
                    del stdout_lines[:-200]
                if discovered_uri is None:
                    uri = parse_vm_service_uri(line)
                    if uri and uri not in stale_set:
                        discovered_uri = uri
                        discovery_source = "console_pty"
                        break

            if discovered_uri is None:
                for sline in drain_stream():
                    uri = parse_vm_service_uri(sline)
                    if uri and uri not in stale_set:
                        discovered_uri = uri
                        discovery_source = "log_stream"
                        break

            if discovered_uri is None and time.monotonic() >= next_log_show:
                next_log_show = time.monotonic() + log_show_interval_sec
                ls_budget = min(25.0, max(0.5, deadline - time.monotonic()))
                fallback_uri = ops.query_log_show(
                    udid,
                    app_name=app_name,
                    since_epoch=wall_start,
                    rejected_uris=stale_set,
                    timeout_sec=ls_budget,
                    xcrun_bin=xcrun_bin,
                )
                if fallback_uri and fallback_uri not in stale_set:
                    discovered_uri = fallback_uri
                    discovery_source = "log_show"

            if discovered_uri is not None:
                reachable = wait_for_tcp_reachable(
                    ops,
                    discovered_uri,
                    deadline=deadline,
                    max_wait_sec=tcp_wait_sec,
                )
                if reachable:
                    elapsed = time.monotonic() - t0
                    close_stream()
                    _log_stderr(
                        f"[IOS_SIM_DRIVE] attempt={attempt} discovered VM Service via "
                        f"{discovery_source} at {redact_vm_service_uri(discovered_uri)} "
                        f"in {elapsed:.2f}s (tcp_reachable=true)"
                    )
                    return (
                        AttemptResult(
                            attempt=attempt,
                            status="ok",
                            elapsed_sec=elapsed,
                            vm_service_uri=discovered_uri,
                            discovery_source=discovery_source,
                            tcp_reachable=True,
                            stdout_tail=stdout_lines[-40:],
                        ),
                        raw_close_fn,
                    )
                stale_set.add(discovered_uri)
                elapsed = time.monotonic() - t0
                _log_stderr(
                    f"[IOS_SIM_DRIVE] attempt={attempt} discovered URI "
                    f"{redact_vm_service_uri(discovered_uri)} via {discovery_source} "
                    f"but TCP unreachable after polling"
                )
                crashes = ops.find_crash_reports(app_name, wall_start)
                shot_saved, ps_lines, diag_sec, launch_alive = _collect_pre_kill_diag(proc.poll() is None)
                close_fn()
                ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=3.0)
                return (
                    AttemptResult(
                        attempt=attempt,
                        status="unreachable_port",
                        elapsed_sec=elapsed,
                        vm_service_uri=discovered_uri,
                        discovery_source=discovery_source,
                        tcp_reachable=False,
                        stdout_tail=stdout_lines[-40:],
                        crash_reports=crashes,
                        pre_kill_screenshot=shot_saved,
                        pre_kill_ps=ps_lines,
                        pre_kill_diag_sec=diag_sec,
                        pre_kill_launch_alive=launch_alive,
                        error="discovered VM Service TCP port was unreachable",
                    ),
                    None,
                )

            exit_code = proc.poll()
            if exit_code is not None:
                for line in drain_lines(0.05):
                    stdout_lines.append(line)
                    uri = parse_vm_service_uri(line)
                    if uri and uri not in stale_set:
                        discovered_uri = uri
                        discovery_source = "console_pty"
                        break
                if discovered_uri is not None and wait_for_tcp_reachable(
                    ops,
                    discovered_uri,
                    deadline=deadline,
                    max_wait_sec=min(tcp_wait_sec, 1.5),
                ):
                    close_stream()
                    return (
                        AttemptResult(
                            attempt=attempt,
                            status="ok",
                            elapsed_sec=time.monotonic() - t0,
                            vm_service_uri=discovered_uri,
                            discovery_source=discovery_source,
                            tcp_reachable=True,
                            stdout_tail=stdout_lines[-40:],
                        ),
                        raw_close_fn,
                    )
                crashes = ops.find_crash_reports(app_name, wall_start)
                shot_saved, ps_lines, diag_sec, launch_alive = _collect_pre_kill_diag(False)
                close_fn()
                return (
                    AttemptResult(
                        attempt=attempt,
                        status="exited_early",
                        elapsed_sec=time.monotonic() - t0,
                        exit_code=exit_code,
                        stdout_tail=stdout_lines[-40:],
                        crash_reports=crashes,
                        pre_kill_screenshot=shot_saved,
                        pre_kill_ps=ps_lines,
                        pre_kill_diag_sec=diag_sec,
                        pre_kill_launch_alive=launch_alive,
                        error=f"simctl launch exited early with code {exit_code} before emitting VM Service URI",
                    ),
                    None,
                )

        crashes = ops.find_crash_reports(app_name, wall_start)
        shot_saved, ps_lines, diag_sec, launch_alive = _collect_pre_kill_diag(proc.poll() is None)
        close_fn()
        ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=3.0)
        return (
            AttemptResult(
                attempt=attempt,
                status="timeout",
                elapsed_sec=time.monotonic() - t0,
                stdout_tail=stdout_lines[-40:],
                crash_reports=crashes,
                pre_kill_screenshot=shot_saved,
                pre_kill_ps=ps_lines,
                pre_kill_diag_sec=diag_sec,
                pre_kill_launch_alive=launch_alive,
                error=f"VM Service URI not discovered within {launch_timeout_sec:.1f}s (console_pty + log_show)",
            ),
            None,
        )
    except BaseException:
        close_fn()
        ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=3.0)
        raise


def _parse_sim_env_pairs(raw_pairs: Sequence[str]) -> Dict[str, str]:
    parsed: Dict[str, str] = {}
    for item in raw_pairs:
        if "=" not in item:
            raise ValueError(f"--sim-env must be KEY=VALUE (got {item!r})")
        k, v = item.split("=", 1)
        key = k.strip()
        if not key:
            raise ValueError(f"--sim-env key must be non-empty (got {item!r})")
        parsed[key] = v
    return parsed


def _verify_app_artifact_manifest(
    *,
    manifest_path: str,
    app_path: str,
    expected_target: str,
    expected_cache_key: str = "",
) -> Dict[str, Any]:
    from pathlib import Path

    script_dir = os.path.dirname(os.path.abspath(__file__))
    if script_dir not in sys.path:
        sys.path.insert(0, script_dir)
    import ios_artifact_cache  # type: ignore

    return ios_artifact_cache.verify_manifest(
        manifest_path=Path(manifest_path),
        artifact_path=Path(app_path),
        expected_artifact_kind="sim-app",
        expected_target=expected_target,
        expected_cache_key=expected_cache_key,
    )


def execute_ios_sim_drive(
    *,
    udid: str,
    app_path: str,
    target: str,
    driver: str = DEFAULT_DRIVER,
    bundle_id: str = DEFAULT_BUNDLE_ID,
    app_name: str = "Runner",
    install_timeout_sec: float = 150.0,
    launch_timeout_sec: float = 90.0,
    drive_timeout_sec: float = 290.0,
    total_budget_sec: float = 290.0,
    min_drive_budget_sec: float = 90.0,
    retry_min_sec: float = 15.0,
    grace_sec: float = 15.0,
    max_attempts: int = 2,
    skip_install: bool = False,
    summary_json_path: Optional[str] = None,
    keep_app_running: bool = True,
    xcrun_bin: str = "xcrun",
    flutter_bin: str = "flutter",
    dart_bin: str = "",
    sim_env: Optional[Dict[str, str]] = None,
    artifact_manifest: str = "",
    expected_cache_key: str = "",
    ops: Optional[SimOps] = None,
) -> Tuple[int, Dict[str, Any]]:
    """Run full install -> launch/discover -> direct `dart` driver -> cleanup flow.

    All phases share ONE monotonic deadline (`t_total + total_budget_sec`). Each phase
    receives `min(phase_cap, remaining)` and recovery never steals `min_drive_budget_sec`
    reserved for the actual `flutter drive` business test. `max_attempts` is hard-capped
    at `MAX_ALLOWED_ATTEMPTS` (2).
    """
    if max_attempts < 1 or max_attempts > MAX_ALLOWED_ATTEMPTS:
        raise ValueError(
            f"max_attempts must be between 1 and {MAX_ALLOWED_ATTEMPTS} (got {max_attempts})"
        )
    active_ops = ops or SimOps()
    t_total = time.monotonic()
    total_deadline = t_total + max(1.0, total_budget_sec)
    rejected_uris: Set[str] = set()

    def _remaining() -> float:
        return max(0.0, total_deadline - time.monotonic())

    driver_low = str(driver).lower()
    if driver_low.endswith(".dill"):
        driver_mode = "precompiled_dart_kernel"
    elif driver_low.endswith(".dart"):
        driver_mode = "direct_dart_driver"
    else:
        driver_mode = "precompiled_aot_exe"
    summary: Dict[str, Any] = {
        "schema_version": 1,
        "udid": udid,
        "bundle_id": bundle_id,
        "target": target,
        "driver": driver,
        "driver_mode": driver_mode,
        "sim_env_keys": sorted(sim_env.keys()) if sim_env else [],
        "selected_suite": sim_env.get("ECHO_CI_SUITE") if sim_env else None,
        "artifact_manifest": artifact_manifest or None,
        "artifact_verified": None,
        "status": "in_progress",
        "complete": False,
        "total_budget_sec": round(total_budget_sec, 3),
        "min_drive_budget_sec": round(min_drive_budget_sec, 3),
        "max_attempts": max_attempts,
        "remaining_sec_at_end": None,
        "stale_log_streams_reaped": 0,
        "pre_reap_sec": None,
        "pre_check_installed_sec": None,
        "pre_size_scan_sec": None,
        "pre_installed": None,
        "install_app_size_mb": None,
        "install_timeout_effective_sec": None,
        "install_skipped": bool(skip_install),
        "install_sec": None,
        "install_exit_code": None,
        "discovery_sec": None,
        "discovery_source": "none",
        "vm_service_uri_redacted": None,
        "vm_service_port": None,
        "tcp_reachable": False,
        "retry_skipped_reason": None,
        "attempts": [],
        "drive_timeout_effective_sec": None,
        "drive_sec": None,
        "drive_exit_code": None,
        "drive_timed_out": False,
        "error": None,
    }

    def _flush_progress(*, status_override: Optional[str] = None) -> None:
        if status_override is not None:
            # Intermediate snapshots must never claim "ok" before cleanup completes.
            summary["status"] = "in_progress" if status_override == "ok" else status_override
        summary["complete"] = False
        if summary.get("error"):
            summary["error"] = redact_text_vm_service_uris(str(summary["error"]))
        summary["total_sec"] = round(time.monotonic() - t_total, 3)
        summary["remaining_sec_at_end"] = round(_remaining(), 3)
        if summary_json_path:
            _atomic_write_json(summary_json_path, summary)

    def _finalize(rc: int) -> Tuple[int, Dict[str, Any]]:
        summary["complete"] = True
        if summary.get("error"):
            summary["error"] = redact_text_vm_service_uris(str(summary["error"]))
        summary["total_sec"] = round(time.monotonic() - t_total, 3)
        summary["remaining_sec_at_end"] = round(_remaining(), 3)
        if summary_json_path:
            _atomic_write_json(summary_json_path, summary)
        return rc, summary

    # Step 0: Fail-closed artifact manifest verification before install/launch.
    if artifact_manifest:
        verify_report = _verify_app_artifact_manifest(
            manifest_path=artifact_manifest,
            app_path=app_path,
            expected_target=target,
            expected_cache_key=expected_cache_key,
        )
        summary["artifact_verified"] = bool(verify_report.get("verified"))
        summary["artifact_cache_key"] = verify_report.get("cache_key")
        summary["artifact_bundle_sha256"] = verify_report.get("bundle_sha256")
        if not verify_report.get("verified"):
            summary["status"] = "failed"
            summary["error"] = (
                "artifact manifest verification failed: "
                + "; ".join(verify_report.get("errors") or ["unknown error"])
            )
            _log_stderr(f"[IOS_SIM_DRIVE] ERROR: {summary['error']}")
            return _finalize(2)

    # Step 1: Pre-clean stale app and per-UDID stale log streams (bounded by remaining budget).
    # On a freshly booted simulator where the app is not yet installed, skip `terminate_app`
    # and the pre-launch `log show` probe (saves ~8-9s on cold boot).
    t_pre_reap = time.monotonic()
    reaped = active_ops.reap_stale_log_streams(udid)
    summary["pre_reap_sec"] = round(time.monotonic() - t_pre_reap, 3)
    summary["stale_log_streams_reaped"] = reaped
    t_pre_inst = time.monotonic()
    requested_suite_early = (sim_env.get("ECHO_CI_SUITE") or "").strip() if sim_env else ""
    if skip_install and requested_suite_early:
        # Avoid a redundant `simctl get_app_container` RPC right after cold install;
        # Step 2.5 calls `get_app_container ... data` to write the suite selector.
        pre_installed = True
    else:
        pre_installed = active_ops.is_app_installed(
            udid,
            bundle_id,
            xcrun_bin=xcrun_bin,
            timeout_sec=min(15.0, max(0.5, _remaining())),
        )
    summary["pre_check_installed_sec"] = round(time.monotonic() - t_pre_inst, 3)
    summary["pre_installed"] = pre_installed
    if pre_installed and not (skip_install and requested_suite_early):
        pre_term_budget = min(5.0, max(0.5, _remaining()))
        active_ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=pre_term_budget)
        pre_stale = active_ops.query_log_show(
            udid,
            app_name=app_name,
            since_epoch=None,
            timeout_sec=min(
                3.0,
                max(
                    0.5,
                    _remaining() - min_drive_budget_sec
                    if _remaining() > min_drive_budget_sec
                    else 0.5,
                ),
            ),
            xcrun_bin=xcrun_bin,
        )
        if pre_stale:
            rejected_uris.add(pre_stale)

    t_size = time.monotonic()
    app_size_bytes = active_ops.get_app_size_bytes(app_path)
    summary["pre_size_scan_sec"] = round(time.monotonic() - t_size, 3)
    if app_size_bytes is not None:
        summary["install_app_size_mb"] = round(app_size_bytes / (1024 * 1024), 2)

    # Step 2: Bounded install of prebuilt Runner.app truncated to remaining non-drive budget.
    # When the caller already ran a dedicated bounded `simctl install` phase (`--skip-install`),
    # preserve 100% of `total_budget_sec` for launch discovery and real business execution.
    if skip_install:
        summary["install_timeout_effective_sec"] = 0.0
        summary["install_sec"] = 0.0
        summary["install_exit_code"] = 0
        _log_stderr(
            f"[IOS_SIM_DRIVE] skipping install (--skip-install set; total_left={_remaining():.1f}s)"
        )
        _flush_progress(status_override="in_progress")
    else:
        effective_install_timeout = min(
            install_timeout_sec,
            max(0.0, _remaining() - min_drive_budget_sec),
        )
        if effective_install_timeout < 1.0:
            summary["status"] = "timeout"
            summary["install_timeout_effective_sec"] = round(effective_install_timeout, 3)
            summary["error"] = (
                f"insufficient total budget ({_remaining():.1f}s left) to install while "
                f"preserving min_drive_budget={min_drive_budget_sec:.1f}s"
            )
            _log_stderr(f"[IOS_SIM_DRIVE] ERROR: {summary['error']}")
            return _finalize(124)

        summary["install_timeout_effective_sec"] = round(effective_install_timeout, 3)
        size_label = (
            f"{summary['install_app_size_mb']:.1f}MB"
            if summary["install_app_size_mb"] is not None
            else "unknown"
        )
        _log_stderr(
            f"[IOS_SIM_DRIVE] installing {app_path} on {udid} "
            f"(size={size_label}, pre_installed={pre_installed}, "
            f"budget={effective_install_timeout:.1f}s, total_left={_remaining():.1f}s)"
        )
        inst_rc, inst_sec, inst_out = active_ops.install_app(
            udid, app_path, timeout_sec=effective_install_timeout, xcrun_bin=xcrun_bin
        )
        summary["install_sec"] = round(inst_sec, 3)
        summary["install_exit_code"] = inst_rc
        if inst_rc != 0:
            summary["status"] = "timeout" if inst_rc == 124 else "failed"
            summary["error"] = f"simctl install failed (rc={inst_rc}): {inst_out[:500]}"
            _log_stderr(f"[IOS_SIM_DRIVE] ERROR: {summary['error']}")
            return _finalize(inst_rc if inst_rc != 0 else 1)
        _flush_progress(status_override="in_progress")

    # Step 2.5: When ECHO_CI_SUITE is requested, write selector files into the
    # Simulator app's sandbox data container (<data>/tmp & <data>/Documents) so
    # Dart reads the exact selected suite deterministically without relying on
    # macOS/CoreSimulator forwarding SIMCTL_CHILD_* into Platform.environment.
    suite_selector_files: List[str] = []
    requested_suite = (sim_env.get("ECHO_CI_SUITE") or "").strip() if sim_env else ""
    if requested_suite:
        writer = getattr(active_ops, "write_suite_selector_files", None)
        if callable(writer):
            suite_selector_files = list(
                writer(
                    udid,
                    bundle_id,
                    requested_suite,
                    xcrun_bin=xcrun_bin,
                    timeout_sec=min(30.0, max(1.0, _remaining())),
                )
            )
        summary["suite_selector_files"] = suite_selector_files
        if not suite_selector_files:
            summary["status"] = "failed"
            summary["error"] = (
                f"failed to write ECHO_CI_SUITE={requested_suite!r} selector file "
                f"into simulator app data container for {bundle_id}"
            )
            _log_stderr(f"[IOS_SIM_DRIVE] ERROR: {summary['error']}")
            return _finalize(2)
        _log_stderr(
            f"[IOS_SIM_DRIVE] wrote ECHO_CI_SUITE={requested_suite} selector to "
            f"{len(suite_selector_files)} container path(s)"
        )

    # Step 3: Launch via --console-pty (+ bounded `log show` fallback), max `max_attempts`,
    # strictly never dipping into `min_drive_budget_sec`.
    active_close: Optional[Callable[[], None]] = None
    discovered: Optional[AttemptResult] = None
    attempts_list: List[AttemptResult] = []
    for attempt in range(1, max(1, max_attempts) + 1):
        # Quick pre-check before spending time on retry cleanup.
        pre_available = max(0.0, _remaining() - min_drive_budget_sec)
        if attempt == 1 and min(launch_timeout_sec, pre_available) < 1.0:
            summary["retry_skipped_reason"] = "insufficient_budget_before_attempt_1"
            summary["error"] = (
                f"insufficient total budget ({_remaining():.1f}s left) for launch while "
                f"preserving min_drive_budget={min_drive_budget_sec:.1f}s"
            )
            break
        if attempt > 1 and min(launch_timeout_sec, pre_available) < retry_min_sec:
            summary["retry_skipped_reason"] = (
                f"insufficient_budget_preserving_drive "
                f"(available={pre_available:.1f}s < retry_min={retry_min_sec:.1f}s, "
                f"reserved_drive={min_drive_budget_sec:.1f}s)"
            )
            _log_stderr(f"[IOS_SIM_DRIVE] skipping retry: {summary['retry_skipped_reason']}")
            break
        if attempt > 1:
            active_ops.reap_stale_log_streams(udid)
            active_ops.terminate_app(
                udid,
                bundle_id,
                xcrun_bin=xcrun_bin,
                timeout_sec=min(3.0, max(0.5, _remaining())),
            )
        # Recompute remaining non-drive budget AFTER retry cleanup so cleanup
        # overhead is charged to the shared monotonic deadline, never drive budget.
        available_for_launch = max(0.0, _remaining() - min_drive_budget_sec)
        effective_launch_timeout = min(launch_timeout_sec, available_for_launch)
        if attempt > 1 and effective_launch_timeout < retry_min_sec:
            summary["retry_skipped_reason"] = (
                f"insufficient_budget_after_retry_cleanup "
                f"(available={available_for_launch:.1f}s < retry_min={retry_min_sec:.1f}s, "
                f"reserved_drive={min_drive_budget_sec:.1f}s)"
            )
            _log_stderr(f"[IOS_SIM_DRIVE] skipping retry: {summary['retry_skipped_reason']}")
            break
        res, close_fn = discover_vm_service_attempt(
            ops=active_ops,
            attempt=attempt,
            udid=udid,
            bundle_id=bundle_id,
            app_name=app_name,
            launch_timeout_sec=effective_launch_timeout,
            rejected_uris=rejected_uris,
            diag_dir=os.path.dirname(os.path.abspath(summary_json_path)) if summary_json_path else None,
            xcrun_bin=xcrun_bin,
            sim_env=sim_env,
        )
        attempts_list.append(res)
        summary["attempts"] = [a.to_public_dict() for a in attempts_list]
        _flush_progress(
            status_override="in_progress"
            if res.status == "ok"
            else ("timeout" if res.status == "timeout" else "failed")
        )
        if res.status == "ok" and res.vm_service_uri:
            discovered = res
            active_close = close_fn
            break

    summary["attempts"] = [a.to_public_dict() for a in attempts_list]
    if discovered is None or not discovered.vm_service_uri:
        if suite_selector_files:
            remover = getattr(active_ops, "remove_suite_selector_files", None)
            if callable(remover):
                remover(suite_selector_files)
        last_status = attempts_list[-1].status if attempts_list else "timeout"
        last_err = (
            attempts_list[-1].error
            if attempts_list
            else (summary["error"] or "no attempts executed")
        )
        summary["status"] = (
            "timeout"
            if (last_status == "timeout" or summary["retry_skipped_reason"])
            else "failed"
        )
        summary["error"] = f"failed to discover reachable VM Service URI: {last_err}"
        _log_stderr(f"[IOS_SIM_DRIVE] ERROR: {summary['error']}")
        return _finalize(124)

    parsed_uri = urlparse(discovered.vm_service_uri)
    summary["discovery_sec"] = round(discovered.elapsed_sec, 3)
    summary["discovery_source"] = discovered.discovery_source
    summary["vm_service_uri_redacted"] = redact_vm_service_uri(discovered.vm_service_uri)
    summary["vm_service_port"] = parsed_uri.port
    summary["tcp_reachable"] = discovered.tcp_reachable

    # Step 4: Attach via official `flutter drive --use-existing-app=<uri>` using ONLY
    # remaining shared monotonic budget.
    effective_drive_timeout = min(drive_timeout_sec, _remaining())
    summary["drive_timeout_effective_sec"] = round(effective_drive_timeout, 3)
    if effective_drive_timeout < 1.0:
        summary["status"] = "timeout"
        summary["error"] = (
            f"shared total budget exhausted before flutter drive "
            f"(remaining={_remaining():.2f}s)"
        )
        _flush_progress(status_override="timeout")
        if active_close is not None:
            active_close()
        active_ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=3.0)
        active_ops.reap_stale_log_streams(udid)
        return _finalize(124)

    _flush_progress(status_override="in_progress")
    resolved_dart = resolve_dart_bin(flutter_bin=flutter_bin, dart_bin=dart_bin)
    drive_cmd = build_direct_driver_command(
        driver=driver,
        dart_bin=resolved_dart,
    )
    drive_env = dict(os.environ)
    drive_env["VM_SERVICE_URL"] = discovered.vm_service_uri
    _log_stderr(
        f"[IOS_SIM_DRIVE] running direct driver {resolved_dart} {driver} "
        f"VM_SERVICE_URL={redact_vm_service_uri(discovered.vm_service_uri)} "
        f"target={target} (budget={effective_drive_timeout:.1f}s)"
    )
    drive_rc = 1
    timed_out = False
    drive_sec = 0.0
    drive_exc: Optional[BaseException] = None
    try:
        drive_rc, timed_out, drive_sec = active_ops.run_flutter_drive(
            drive_cmd,
            timeout_sec=effective_drive_timeout,
            grace_sec=grace_sec,
            env=drive_env,
        )
    except BaseException as exc:
        drive_exc = exc
        summary["status"] = "failed"
        summary["error"] = f"driver raised exception: {exc}"
        _flush_progress(status_override="failed")
    else:
        summary["drive_sec"] = round(drive_sec, 3)
        summary["drive_exit_code"] = drive_rc
        summary["drive_timed_out"] = timed_out
        if timed_out:
            summary["error"] = f"driver timed out after {effective_drive_timeout:.1f}s"
            _flush_progress(status_override="timeout")
        elif drive_rc != 0:
            summary["error"] = f"driver exited with code {drive_rc}"
            _flush_progress(status_override="failed")
        else:
            # Flush redacted intermediate snapshot (complete=False, never "ok") BEFORE
            # cleanup so even a slow/killed cleanup leaves durable evidence.
            _flush_progress(status_override="in_progress")
    finally:
        if active_close is not None:
            active_close()
        active_ops.terminate_app(udid, bundle_id, xcrun_bin=xcrun_bin, timeout_sec=3.0)
        active_ops.reap_stale_log_streams(udid)
        if suite_selector_files:
            remover = getattr(active_ops, "remove_suite_selector_files", None)
            if callable(remover):
                remover(suite_selector_files)

    if drive_exc is not None:
        _finalize(1)
        raise drive_exc
    if timed_out:
        summary["status"] = "timeout"
        return _finalize(124)
    if drive_rc != 0:
        summary["status"] = "failed"
        return _finalize(drive_rc)

    summary["status"] = "ok"
    return _finalize(0)


def _build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="ios_sim_drive.py")
    p.add_argument("--udid", required=True)
    p.add_argument("--app-path", required=True)
    p.add_argument("--target", required=True)
    p.add_argument("--driver", default=DEFAULT_DRIVER)
    p.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)
    p.add_argument("--app-name", default="Runner")
    p.add_argument("--total-budget", type=float, default=290.0)
    p.add_argument("--install-timeout", type=float, default=150.0)
    p.add_argument("--launch-timeout", type=float, default=90.0)
    p.add_argument("--min-drive-budget", type=float, default=90.0)
    p.add_argument("--retry-min-sec", type=float, default=15.0)
    p.add_argument("--drive-timeout", type=float, default=290.0)
    p.add_argument("--grace", type=float, default=15.0)
    p.add_argument("--max-attempts", type=int, default=2, choices=[1, MAX_ALLOWED_ATTEMPTS])
    p.add_argument("--skip-install", action="store_true")
    p.add_argument("--summary-json", default="")
    p.add_argument("--no-keep-app-running", action="store_true")
    p.add_argument("--xcrun-bin", default="xcrun")
    p.add_argument("--flutter-bin", default="flutter")
    p.add_argument("--dart-bin", default="")
    p.add_argument(
        "--sim-env",
        action="append",
        default=[],
        help="Environment variable KEY=VALUE injected into Simulator app via SIMCTL_CHILD_<KEY>.",
    )
    p.add_argument(
        "--artifact-manifest",
        default="",
        help="Optional ios_artifact_cache.py manifest JSON to verify fail-closed before install/launch.",
    )
    p.add_argument(
        "--expected-cache-key",
        default="",
        help="Optional expected cache_key enforced alongside --artifact-manifest.",
    )
    return p


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = _build_parser().parse_args(argv)
    parsed_sim_env = _parse_sim_env_pairs(args.sim_env) if args.sim_env else None
    rc, _summary = execute_ios_sim_drive(
        udid=args.udid,
        app_path=args.app_path,
        target=args.target,
        driver=args.driver,
        bundle_id=args.bundle_id,
        app_name=args.app_name,
        install_timeout_sec=args.install_timeout,
        launch_timeout_sec=args.launch_timeout,
        drive_timeout_sec=args.drive_timeout,
        total_budget_sec=args.total_budget,
        min_drive_budget_sec=args.min_drive_budget,
        retry_min_sec=args.retry_min_sec,
        grace_sec=args.grace,
        max_attempts=args.max_attempts,
        skip_install=args.skip_install,
        summary_json_path=args.summary_json or None,
        keep_app_running=not args.no_keep_app_running,
        xcrun_bin=args.xcrun_bin,
        flutter_bin=args.flutter_bin,
        dart_bin=args.dart_bin,
        sim_env=parsed_sim_env,
        artifact_manifest=args.artifact_manifest,
        expected_cache_key=args.expected_cache_key,
    )
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
