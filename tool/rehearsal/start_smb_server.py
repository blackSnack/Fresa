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


def probe_smb2(host: str, port: int, timeout: float = 2.0) -> tuple[bool, str]:
    """Verify TCP listen + real SMB2 Negotiate response with diagnostics."""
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
        + b"\x01\x00"  # SecurityMode = SIGNING_ENABLED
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
            resp = sock.recv(256)
            if len(resp) >= 8 and resp[4:8] == b"\xfeSMB":
                return True, f"SMB2_NEG_OK len={len(resp)}"
            return False, f"BAD_MAGIC len={len(resp)} head={resp[:16].hex()}"
    except OSError as exc:
        return False, f"OSERROR {type(exc).__name__}: {exc}"


def verify_shares_smb2(
    host: str,
    port: int,
    share: str,
    guest_share: str,
    username: str,
    password: str,
) -> tuple[bool, str]:
    """Verify real SMB2 login + directory listing via impacket SMBConnection."""
    parts = []
    try:
        from impacket.smbconnection import SMBConnection  # type: ignore[import-untyped]

        conn = SMBConnection(host, host, sess_port=port, timeout=5)
        conn.login(username, password)
        entries = [e.get_longname() for e in conn.listPath(share, "*")]
        dialect = hex(conn.getDialect())
        conn.logoff()
        parts.append(f"auth_share={share} dialect={dialect} entries={entries}")
        if "Series" not in entries:
            return False, "MISSING_SERIES " + " ".join(parts)
    except Exception as exc:  # noqa: BLE001
        return False, f"AUTH_VERIFY_ERR {type(exc).__name__}: {exc}"

    if guest_share:
        try:
            gconn = SMBConnection(host, host, sess_port=port, timeout=5)
            gconn.login("", "")
            gentries = [e.get_longname() for e in gconn.listPath(guest_share, "*")]
            gconn.logoff()
            parts.append(f"guest_share={guest_share} guest_entries={gentries}")
            if "Series" not in gentries:
                return False, "MISSING_SERIES_GUEST " + " ".join(parts)
        except Exception as exc:  # noqa: BLE001
            parts.append(f"GUEST_VERIFY_ERR {type(exc).__name__}: {exc}")
            # Authenticated share is healthy; still report guest error clearly.
            return True, "PARTIAL_OK " + " ".join(parts)

    return True, " ".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--share-dir", required=False, default="")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=445)
    parser.add_argument("--share", default="echo")
    parser.add_argument("--guest-share", default="echo_ro")
    parser.add_argument("--username", default="echouser")
    parser.add_argument("--password", default="echopass")
    parser.add_argument("--log-file", default="")
    parser.add_argument("--ready-file", default="")
    parser.add_argument("--probe-only", action="store_true")
    parser.add_argument("--verify-shares", action="store_true")
    parser.add_argument("--no-signing", action="store_true")
    args = parser.parse_args()

    if args.probe_only:
        ok, detail = probe_smb2(args.host, args.port)
        print(f"SMB2_PROBE={'OK' if ok else 'FAIL'} {detail}", flush=True)
        return 0 if ok else 1

    if args.verify_shares:
        ok, detail = verify_shares_smb2(
            args.host,
            args.port,
            args.share,
            args.guest_share,
            args.username,
            args.password,
        )
        print(f"SMB2_VERIFY={'OK' if ok else 'FAIL'} {detail}", flush=True)
        return 0 if ok else 1

    if not args.share_dir:
        print("ERROR: --share-dir is required", file=sys.stderr)
        return 2

    share_dir = os.path.abspath(args.share_dir)
    if not os.path.isdir(share_dir):
        print(f"ERROR: share directory does not exist: {share_dir}", file=sys.stderr)
        return 2

    import impacket  # type: ignore[import-untyped]
    from impacket import smbserver  # type: ignore[import-untyped]
    from impacket.ntlm import compute_lmhash, compute_nthash  # type: ignore[import-untyped]

    print(
        f"impacket_version={getattr(impacket, '__version__', 'unknown')} "
        f"no_signing={args.no_signing}",
        flush=True,
    )

    # Optionally emulate Samba `server signing = disabled` on the test LAN share
    # so SMB2 clients (like smb_connect 0.0.9 using AuthenticationType.USER for
    # blank guest creds) do not abort after SESSION_SETUP due to missing key.
    if args.no_signing:
        try:
            from impacket import smb3structs  # type: ignore[import-untyped]
        except Exception as exc:  # noqa: BLE001
            smb3structs = None
            print(f"WARN_NO_SIGNING_SMB3STRUCTS={exc}", flush=True)

        cmd_cls = getattr(smbserver, "SMB2Commands", None)
        cmd_names = [m for m in dir(cmd_cls) if not m.startswith("__")] if cmd_cls else []
        print(f"SMB2Commands_methods={cmd_names}", flush=True)

        neg_patched = 0
        ss_patched = 0

        def _clear_neg_security_mode(resp_cmds) -> int:
            changed = 0
            for cmd in (resp_cmds or []):
                try:
                    # Direct SMB2Negotiate_Response instance
                    if type(cmd).__name__ == "SMB2Negotiate_Response":
                        prev = cmd["SecurityMode"]
                        cmd["SecurityMode"] = 0
                        print(f"PATCHED_NEG_DIRECT prev={prev} new=0", flush=True)
                        changed += 1
                        continue
                    # SMB2Packet wrapping Data (Structure or raw bytes)
                    fields = getattr(cmd, "fields", None)
                    if isinstance(fields, dict) and "Data" in fields:
                        data = cmd["Data"]
                        if type(data).__name__ == "SMB2Negotiate_Response":
                            prev = data["SecurityMode"]
                            data["SecurityMode"] = 0
                            cmd["Data"] = data
                            print(f"PATCHED_NEG_DATA_STRUCT prev={prev} new=0", flush=True)
                            changed += 1
                        elif isinstance(data, (bytes, bytearray)) and len(data) >= 4:
                            cmd_code = cmd["Command"] if "Command" in fields else None
                            neg_code = getattr(smb3structs, "SMB2_NEGOTIATE", 0) if smb3structs else 0
                            if cmd_code == neg_code and data[:2] == b"\x41\x00":
                                prev = int.from_bytes(data[2:4], "little")
                                cmd["Data"] = bytes(data[:2]) + b"\x00\x00" + bytes(data[4:])
                                print(f"PATCHED_NEG_DATA_BYTES prev={prev} new=0", flush=True)
                                changed += 1
                except Exception as exc:  # noqa: BLE001
                    print(f"WARN_NO_SIGNING_NEG_ITEM={exc}", flush=True)
            return changed

        def _make_neg_wrapper(orig_fn):
            def _wrapped(*fn_args, **fn_kwargs):
                res = orig_fn(*fn_args, **fn_kwargs)
                if isinstance(res, tuple):
                    for item in res:
                        if isinstance(item, list):
                            _clear_neg_security_mode(item)
                        elif item is not None:
                            _clear_neg_security_mode([item])
                elif isinstance(res, list):
                    _clear_neg_security_mode(res)
                elif res is not None:
                    _clear_neg_security_mode([res])
                return res
            return staticmethod(_wrapped)

        def _make_ss_wrapper(orig_fn):
            def _wrapped(*fn_args, **fn_kwargs):
                res = orig_fn(*fn_args, **fn_kwargs)
                try:
                    # Static SMB2Commands handler signature: (connId, smbServer, recvPacket, ...)
                    conn_id = fn_args[0] if len(fn_args) >= 2 else fn_kwargs.get("connId")
                    srv = fn_args[1] if len(fn_args) >= 2 else fn_kwargs.get("smbServer")
                    if conn_id is not None and srv is not None:
                        conn_data = srv.getConnectionData(conn_id)
                        prev = conn_data.get("SigningActivated")
                        conn_data["SigningActivated"] = False
                        srv.setConnectionData(conn_id, conn_data)
                        print(f"PATCHED_SS_SIGNING_ACTIVATED prev={prev} new=False", flush=True)
                except Exception as exc:  # noqa: BLE001
                    print(f"WARN_NO_SIGNING_SS={exc}", flush=True)
                return res
            return staticmethod(_wrapped)

        if cmd_cls is not None:
            for name in ("smbNegotiate", "smb2Negotiate"):
                orig = getattr(cmd_cls, name, None)
                if orig is not None:
                    setattr(cmd_cls, name, _make_neg_wrapper(orig))
                    neg_patched += 1
                    print(f"Patched SMB2Commands.{name} SecurityMode=0", flush=True)
            for name in ("smb2SessionSetup", "smbSessionSetup"):
                orig = getattr(cmd_cls, name, None)
                if orig is not None:
                    setattr(cmd_cls, name, _make_ss_wrapper(orig))
                    ss_patched += 1
                    print(f"Patched SMB2Commands.{name} SigningActivated=False", flush=True)
        print(f"no_signing_patch_summary neg_patched={neg_patched} ss_patched={ss_patched}", flush=True)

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
    try:
        server.start()
    except Exception as exc:  # noqa: BLE001
        print(f"SMB2_SERVER_FATAL {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
