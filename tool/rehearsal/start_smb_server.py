#!/usr/bin/env python3
"""Start a real SMB2 server backed by impacket.smbserver for P0 rehearsal.

Serves:
  - share `echo`    : authenticated NTLM SMB2 share (used by real UI flow)
  - share `echo_ro` : optional read-only guest share (ONLY used when UI typing
                      fails on rejected tree #296 so post-connection gates #297,
                      alignment, and subtitles can still be observed honestly).

Never logs plaintext credentials.
"""

from __future__ import annotations

import argparse
import os
import signal
import socket
import sys
import time


def probe_smb2(host: str, port: int, timeout: float = 2.0) -> bool:
    """Verify TCP listen + real SMB2 Negotiate response."""
    # Minimal NetBIOS session service + SMB2 Negotiate Protocol Request.
    smb2_neg = (
        b"\xfeSMB"  # ProtocolId
        + b"\x40\x00"  # StructureSize = 64
        + b"\x00\x00"  # CreditCharge
        + b"\x00\x00\x00\x00"  # Status
        + b"\x00\x00"  # Command = NEGOTIATE
        + b"\x00\x00"  # CreditRequest
        + b"\x00\x00\x00\x00"  # Flags
        + b"\x00\x00\x00\x00"  # NextCommand
        + b"\x00" * 8  # MessageId
        + b"\x00" * 4  # Reserved
        + b"\x00" * 4  # TreeId
        + b"\x00" * 8  # SessionId
        + b"\x00" * 16  # Signature
        # Negotiate Request body (36 bytes + 4 bytes dialects)
        + b"\x24\x00"  # StructureSize = 36
        + b"\x02\x00"  # DialectCount = 2
        + b"\x01\x00"  # SecurityMode
        + b"\x00\x00"  # Reserved
        + b"\x00\x00\x00\x00"  # Capabilities
        + b"\x11" * 16  # ClientGuid
        + b"\x00" * 8  # ClientStartTime
        + b"\x02\x02"  # SMB 2.0.2
        + b"\x10\x02"  # SMB 2.1
    )
    frame = len(smb2_neg).to_bytes(4, "big") + smb2_neg
    try:
        with socket.create_connection((host, port), timeout=timeout) as sock:
            sock.settimeout(timeout)
            sock.sendall(frame)
            resp = sock.recv(128)
            return len(resp) >= 12 and resp[4:8] == b"\xfeSMB"
    except OSError:
        return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--share-dir", required=True)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=445)
    parser.add_argument("--share", default="echo")
    parser.add_argument("--guest-share", default="echo_ro")
    parser.add_argument("--username", default="echouser")
    parser.add_argument("--password", default="echopass")
    parser.add_argument("--log-file", default="")
    parser.add_argument("--ready-file", default="")
    parser.add_argument("--probe-only", action="store_true")
    args = parser.parse_args()

    if args.probe_only:
        ok = probe_smb2(args.host, args.port)
        print("SMB2_PROBE=" + ("OK" if ok else "FAIL"))
        return 0 if ok else 1

    share_dir = os.path.abspath(args.share_dir)
    if not os.path.isdir(share_dir):
        print(f"ERROR: share directory does not exist: {share_dir}", file=sys.stderr)
        return 2

    from impacket import smbserver  # type: ignore[import-untyped]
    from impacket.ntlm import compute_lmhash, compute_nthash  # type: ignore[import-untyped]

    server = smbserver.SimpleSMBServer(listenAddress=args.host, listenPort=args.port)
    server.setSMB2Support(True)
    server.setSMBChallenge("")
    if args.log_file:
        server.setLogFile(args.log_file)

    lmhash = compute_lmhash(args.password).hex()
    nthash = compute_nthash(args.password).hex()
    server.addCredential(args.username, 0, lmhash, nthash)

    # Authenticated share (read-only is sufficient for streaming/import).
    server.addShare(args.share, share_dir, "Echo Speak rehearsal share", readOnly="yes")
    # Optional guest share for independent post-connection checks when UI input fails.
    if args.guest_share:
        server.addCredential("", 0, compute_lmhash("").hex(), compute_nthash("").hex())
        server.addShare(args.guest_share, share_dir, "Echo Speak rehearsal guest share", readOnly="yes")

    def _stop(_sig, _frame):
        sys.exit(0)

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    if args.ready_file:
        with open(args.ready_file, "w", encoding="utf-8") as fh:
            fh.write(f"pid={os.getpid()} host={args.host} port={args.port} share={args.share}\n")

    print(
        f"SMB2 server starting host={args.host} port={args.port} "
        f"share={args.share} guest_share={args.guest_share or '-'} "
        f"auth_user_present={bool(args.username)} time={time.time():.0f}",
        flush=True,
    )
    server.start()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
