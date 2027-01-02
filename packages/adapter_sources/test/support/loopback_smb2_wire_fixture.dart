import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

// ignore: implementation_imports
import 'package:smb_connect/src/connect/impl/smb2/smb2_constants.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/connect/impl/smb2/smb2_signing_digest.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/connect/smb_util.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/crypto/crypto.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/ntlmssp/ntlm_flags.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/ntlmssp/ntlm_message.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/ntlmssp/type2_message.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/smb/nt_status.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/smb/ntlm_context.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/smb/ntlm_util.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/spnego/neg_token_init.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/spnego/neg_token_targ.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/utils/extensions.dart';

Uint8List _encodeUtf16le(String text) {
  final units = text.codeUnits;
  final out = Uint8List(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    out[i * 2] = units[i] & 0xFF;
    out[i * 2 + 1] = (units[i] >> 8) & 0xFF;
  }
  return out;
}

String _decodeUtf16le(Uint8List bytes) {
  final len = bytes.length ~/ 2;
  final units = List<int>.filled(len, 0);
  for (var i = 0; i < len; i++) {
    units[i] = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
  }
  return String.fromCharCodes(units);
}

/// Runtime counters captured by [LoopbackSmb2TestServer] (synthetic SMB 2.1
/// wire fixture) for deterministic assertions.
final class LoopbackSmb2ServerStats {
  int tcpAccepts = 0;
  int negotiateCount = 0;
  int sessionSetupAttempts = 0;
  int sessionSetupSuccessCount = 0;
  int sessionSetupFailCount = 0;
  int treeConnectCount = 0;
  int createCount = 0;
  int queryDirCount = 0;
  int readCount = 0;
  int closeCount = 0;
  int bytesServed = 0;
  int injectedSocketDrops = 0;
  int injectedTruncatedPackets = 0;
  int injectedStatusErrors = 0;
}

final class _OpenHandle {
  _OpenHandle({
    required this.fileId,
    required this.entity,
    required this.isDirectory,
  });

  final Uint8List fileId;
  final FileSystemEntity entity;
  final bool isDirectory;
  bool dirEnumerated = false;
}

/// Strictly loopback-only (`127.0.0.1`, ephemeral port) **synthetic SMB 2.1
/// wire fixture** for isolated transport/adapter fault-injection tests.
///
/// IMPORTANT BOUNDARY:
/// - This is an in-process synthetic wire fixture (NOT a third-party production
///   SMB server such as Samba or Windows Server). Third-party SMB server
///   interoperability must still be verified separately.
/// - Never binds non-loopback interfaces, never scans networks, never accesses
///   any user NAS or external host.
/// - Implements real NetBIOS 4-byte framing, `SMB2_NEGOTIATE` (dialect `0x0210`),
///   2-round SPNEGO + NTLMv2 `SMB2_SESSION_SETUP` (with real NTLMv2 password
///   HMAC-MD5 verification + RC4 session-key exchange + SMB 2.1 HMAC-SHA256
///   message signing), `SMB2_TREE_CONNECT`, single & compound `SMB2_CREATE`,
///   `SMB2_QUERY_DIRECTORY` (`FileBothDirectoryInfo`), `SMB2_READ`, `SMB2_CLOSE`,
///   `SMB2_TREE_DISCONNECT`, and `SMB2_LOGOFF`.
final class LoopbackSmb2TestServer {
  LoopbackSmb2TestServer._({
    required ServerSocket server,
    required this.rootDir,
    required this.shareName,
    required this.username,
    required this.password,
  }) : _server = server {
    _server.listen(_handleSocket, cancelOnError: false);
  }

  static final _ntlmsspOid = NtlmContext.NTLMSSP_OID;

  final ServerSocket _server;
  final Directory rootDir;
  final String shareName;
  final String username;
  final String password;
  final LoopbackSmb2ServerStats stats = LoopbackSmb2ServerStats();
  final Set<Socket> _activeSockets = <Socket>{};
  final Random _rng = Random.secure();

  /// If non-empty, destroys the TCP socket mid-request when `stats.readCount`
  /// hits any value in this set (each value triggers once).
  final Set<int> dropSocketOnReadNumbers = <int>{};

  /// If non-empty, writes a truncated SMB2_READ frame (valid NetBIOS header
  /// advertising a larger payload than sent) and destroys the TCP socket when
  /// `stats.readCount` hits any value in this set (each triggers once).
  final Set<int> truncatePacketOnReadNumbers = <int>{};

  /// If non-empty, responds with `NT_STATUS_USER_SESSION_DELETED` (`0xC0000203`)
  /// when `stats.readCount` hits a value in this set (each triggers once).
  final Set<int> sessionDeletedOnReadNumbers = <int>{};

  /// Optional artificial latency injected before serving each `SMB2_READ`.
  Duration readDelay = Duration.zero;

  int get port => _server.port;

  static Future<LoopbackSmb2TestServer> start({
    required Directory rootDir,
    required String shareName,
    required String username,
    required String password,
  }) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return LoopbackSmb2TestServer._(
      server: server,
      rootDir: rootDir,
      shareName: shareName,
      username: username,
      password: password,
    );
  }

  Future<void> close() async {
    for (final s in List<Socket>.of(_activeSockets)) {
      s.destroy();
    }
    _activeSockets.clear();
    await _server.close();
  }

  void _handleSocket(Socket socket) {
    stats.tcpAccepts++;
    _activeSockets.add(socket);
    final conn = _Smb2Connection(this, socket);
    conn.start().whenComplete(() {
      _activeSockets.remove(socket);
    });
  }

  Uint8List _nextRandomBytes(int len) =>
      Uint8List.fromList(List<int>.generate(len, (_) => _rng.nextInt(256)));
}

final class _Smb2Connection {
  _Smb2Connection(this.server, this.socket);

  final LoopbackSmb2TestServer server;
  final Socket socket;
  final BytesBuilder _rx = BytesBuilder(copy: false);
  final Map<String, _OpenHandle> _handles = <String, _OpenHandle>{};

  int _nextHandleSeq = 1;
  int _sessionId = 0;
  bool _authenticated = false;
  int _treeId = 0;
  Uint8List? _serverChallenge;
  Smb2SigningDigest? _signingDigest;
  bool _closed = false;
  Future<void> _serial = Future<void>.value();

  Future<void> start() {
    final done = Completer<void>();
    socket.listen(
      (Uint8List chunk) {
        if (_closed) return;
        _rx.add(chunk);
        _drainFrames();
      },
      onError: (_) => _finish(done),
      onDone: () => _finish(done),
      cancelOnError: true,
    );
    return done.future;
  }

  void _finish(Completer<void> done) {
    _closed = true;
    _handles.clear();
    if (!done.isCompleted) done.complete();
  }

  void _drainFrames() {
    while (!_closed) {
      final buf = _rx.toBytes();
      if (buf.length < 4) return;
      final frameLen = ((buf[1] & 0xFF) << 16) |
          ((buf[2] & 0xFF) << 8) |
          (buf[3] & 0xFF);
      if (buf.length < 4 + frameLen) return;
      final frame = Uint8List.sublistView(buf, 4, 4 + frameLen);
      final remainder = Uint8List.sublistView(buf, 4 + frameLen);
      _rx.clear();
      if (remainder.isNotEmpty) _rx.add(remainder);
      _serial = _serial.then((_) => _processCompoundFrame(frame));
    }
  }

  Future<void> _processCompoundFrame(Uint8List frame) async {
    if (_closed || frame.length < 32) return;

    // Standard MS-SMB2 multi-protocol negotiation: client initiates with SMB1
    // SMB_COM_NEGOTIATE (`\xFFSMB` proposing `SMB 2.???`), server upgrades to
    // SMB2 by replying with SMB2_NEGOTIATE dialect `0x02FF` (SMB2_DIALECT_ANY).
    if (frame[0] == 0xFF &&
        frame[1] == 0x53 &&
        frame[2] == 0x4D &&
        frame[3] == 0x42) {
      server.stats.negotiateCount++;
      final upgrade = _handleNegotiate(0, dialect: Smb2Constants.SMB2_DIALECT_ANY);
      await _writeFramed(upgrade);
      return;
    }

    if (frame.length < 64) return;
    final responses = <Uint8List>[];
    Uint8List? lastCompoundFileId;
    var offset = 0;

    while (offset + 64 <= frame.length && !_closed) {
      // Validate SMB2 protocol ID: 0xFE 'S' 'M' 'B'
      if (frame[offset] != 0xFE ||
          frame[offset + 1] != 0x53 ||
          frame[offset + 2] != 0x4D ||
          frame[offset + 3] != 0x42) {
        socket.destroy();
        _closed = true;
        return;
      }

      final nextCmd = SMBUtil.readInt4(frame, offset + 20);
      final msgLen =
          nextCmd > 0 ? nextCmd : (frame.length - offset);
      final msg = Uint8List.sublistView(frame, offset, offset + msgLen);

      final result = await _dispatchSingle(
        msg,
        compoundFileId: lastCompoundFileId,
      );
      if (_closed) return;
      if (result.openedFileId != null) {
        lastCompoundFileId = result.openedFileId;
      }
      responses.add(result.packet);

      if (nextCmd == 0) break;
      offset += nextCmd;
    }

    if (_closed || responses.isEmpty) return;

    // Assemble single or compound response with 8-byte alignment & NextCommand offsets.
    final compound = BytesBuilder(copy: false);
    for (var i = 0; i < responses.length; i++) {
      final isLast = i == responses.length - 1;
      var pkt = responses[i];
      if (!isLast) {
        final paddedLen = (pkt.length + 7) & ~7;
        if (paddedLen != pkt.length) {
          final padded = Uint8List(paddedLen);
          padded.setRange(0, pkt.length, pkt);
          pkt = padded;
        }
        SMBUtil.writeInt4(paddedLen, pkt, 20); // NextCommand
      }
      // Sign each response in the compound AFTER NextCommand is finalized.
      final shouldSign = _signingDigest != null && _authenticated;
      if (shouldSign) {
        _signingDigest!.sign(pkt, 0, pkt.length, null, null);
      }
      compound.add(pkt);
    }

    await _writeFramed(compound.takeBytes());
  }

  Future<void> _writeFramed(Uint8List payload) async {
    final framed = Uint8List(4 + payload.length);
    framed[0] = 0x00;
    framed[1] = (payload.length >> 16) & 0xFF;
    framed[2] = (payload.length >> 8) & 0xFF;
    framed[3] = payload.length & 0xFF;
    framed.setRange(4, framed.length, payload);

    try {
      socket.add(framed);
      await socket.flush();
    } catch (_) {
      _closed = true;
    }
  }

  Future<({Uint8List packet, Uint8List? openedFileId})> _dispatchSingle(
    Uint8List req, {
    Uint8List? compoundFileId,
  }) async {
    final command = SMBUtil.readInt2(req, 12);
    final reqFlags = SMBUtil.readInt4(req, 16);
    final messageId = SMBUtil.readInt8(req, 24);
    final treeId = SMBUtil.readInt4(req, 36);
    final sessionId = SMBUtil.readInt8(req, 40);
    final related = (reqFlags & Smb2Constants.SMB2_FLAGS_RELATED_OPERATIONS) != 0;

    switch (command) {
      case Smb2Constants.SMB2_NEGOTIATE:
        server.stats.negotiateCount++;
        return (packet: _handleNegotiate(messageId), openedFileId: null);
      case Smb2Constants.SMB2_SESSION_SETUP:
        return (
          packet: _handleSessionSetup(req, messageId, sessionId),
          openedFileId: null,
        );
      case Smb2Constants.SMB2_TREE_CONNECT:
        return (
          packet: _handleTreeConnect(req, messageId, sessionId),
          openedFileId: null,
        );
      case Smb2Constants.SMB2_TREE_DISCONNECT:
        return (
          packet: _buildSimple4ByteBody(
            command: command,
            status: NtStatus.NT_STATUS_OK,
            messageId: messageId,
            treeId: treeId,
            sessionId: sessionId,
          ),
          openedFileId: null,
        );
      case Smb2Constants.SMB2_LOGOFF:
        _authenticated = false;
        return (
          packet: _buildSimple4ByteBody(
            command: command,
            status: NtStatus.NT_STATUS_OK,
            messageId: messageId,
            treeId: 0,
            sessionId: sessionId,
          ),
          openedFileId: null,
        );
      case Smb2Constants.SMB2_CREATE:
        if (!_authenticated || _treeId == 0 || treeId != _treeId) {
          return (
            packet: _buildError(
              command: command,
              status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
              messageId: messageId,
              treeId: treeId,
              sessionId: sessionId,
            ),
            openedFileId: null,
          );
        }
        return _handleCreate(req, messageId, treeId, sessionId);
      case Smb2Constants.SMB2_QUERY_DIRECTORY:
        if (!_authenticated || _treeId == 0 || treeId != _treeId) {
          return (
            packet: _buildError(
              command: command,
              status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
              messageId: messageId,
              treeId: treeId,
              sessionId: sessionId,
            ),
            openedFileId: null,
          );
        }
        return (
          packet: _handleQueryDirectory(
            req,
            messageId,
            treeId,
            sessionId,
            compoundFileId: related ? compoundFileId : null,
          ),
          openedFileId: null,
        );
      case Smb2Constants.SMB2_READ:
        if (!_authenticated || _treeId == 0 || treeId != _treeId) {
          return (
            packet: _buildError(
              command: command,
              status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
              messageId: messageId,
              treeId: treeId,
              sessionId: sessionId,
            ),
            openedFileId: null,
          );
        }
        final pkt = await _handleRead(
          req,
          messageId,
          treeId,
          sessionId,
          compoundFileId: related ? compoundFileId : null,
        );
        return (packet: pkt, openedFileId: null);
      case Smb2Constants.SMB2_CLOSE:
        if (!_authenticated || _treeId == 0 || treeId != _treeId) {
          return (
            packet: _buildError(
              command: command,
              status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
              messageId: messageId,
              treeId: treeId,
              sessionId: sessionId,
            ),
            openedFileId: null,
          );
        }
        return (
          packet: _handleClose(
            req,
            messageId,
            treeId,
            sessionId,
            compoundFileId: related ? compoundFileId : null,
          ),
          openedFileId: null,
        );
      default:
        return (
          packet: _buildError(
            command: command,
            status: NtStatus.NT_STATUS_NOT_IMPLEMENTED,
            messageId: messageId,
            treeId: treeId,
            sessionId: sessionId,
          ),
          openedFileId: null,
        );
    }
  }

  Uint8List _buildHeader({
    required int command,
    required int status,
    required int messageId,
    required int treeId,
    required int sessionId,
    int bodyLength = 0,
    int flags = Smb2Constants.SMB2_FLAGS_SERVER_TO_REDIR,
    int creditsGranted = 64,
  }) {
    final buf = Uint8List(64 + bodyLength);
    buf[0] = 0xFE;
    buf[1] = 0x53;
    buf[2] = 0x4D;
    buf[3] = 0x42;
    SMBUtil.writeInt2(64, buf, 4); // StructureSize
    SMBUtil.writeInt2(1, buf, 6); // CreditCharge
    SMBUtil.writeInt4(status, buf, 8);
    SMBUtil.writeInt2(command, buf, 12);
    SMBUtil.writeInt2(creditsGranted, buf, 14);
    SMBUtil.writeInt4(flags, buf, 16);
    SMBUtil.writeInt4(0, buf, 20); // NextCommand
    SMBUtil.writeInt8(messageId, buf, 24);
    SMBUtil.writeInt4(0, buf, 32); // Reserved
    SMBUtil.writeInt4(treeId, buf, 36);
    SMBUtil.writeInt8(sessionId, buf, 40);
    return buf;
  }

  Uint8List _buildError({
    required int command,
    required int status,
    required int messageId,
    required int treeId,
    required int sessionId,
  }) {
    final buf = _buildHeader(
      command: command,
      status: status,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 9,
    );
    SMBUtil.writeInt2(9, buf, 64); // Error StructureSize
    return buf;
  }

  Uint8List _buildSimple4ByteBody({
    required int command,
    required int status,
    required int messageId,
    required int treeId,
    required int sessionId,
  }) {
    final buf = _buildHeader(
      command: command,
      status: status,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 4,
    );
    SMBUtil.writeInt2(4, buf, 64);
    return buf;
  }

  Uint8List _handleNegotiate(
    int messageId, {
    int dialect = Smb2Constants.SMB2_DIALECT_0210,
  }) {
    final negTokenInit = NegTokenInit(
      mechanisms: [LoopbackSmb2TestServer._ntlmsspOid],
    ).toByteArray();

    // Note: Smb2NegotiateResponse checks `hdrStart + secOff + secLen < buffer.length`
    // (strict `<`), so include >= 8 bytes of trailing alignment padding.
    const secOffset = 64 + 64;
    final bodyLen = 64 + negTokenInit.length + 8;
    final buf = _buildHeader(
      command: Smb2Constants.SMB2_NEGOTIATE,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: 0,
      sessionId: 0,
      bodyLength: bodyLen,
      creditsGranted: 128,
    );
    var p = 64;
    SMBUtil.writeInt2(65, buf, p); // StructureSize
    SMBUtil.writeInt2(
      Smb2Constants.SMB2_NEGOTIATE_SIGNING_ENABLED,
      buf,
      p + 2,
    );
    p += 4;
    SMBUtil.writeInt2(dialect, buf, p);
    SMBUtil.writeInt2(0, buf, p + 2); // NegotiateContextCount
    p += 4;
    // 16-byte ServerGuid
    buf.setRange(p, p + 16, server._nextRandomBytes(16));
    p += 16;
    SMBUtil.writeInt4(Smb2Constants.SMB2_GLOBAL_CAP_LARGE_MTU, buf, p);
    p += 4;
    SMBUtil.writeInt4(1048576, buf, p); // MaxTransactSize
    p += 4;
    SMBUtil.writeInt4(1048576, buf, p); // MaxReadSize
    p += 4;
    SMBUtil.writeInt4(1048576, buf, p); // MaxWriteSize
    p += 4;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    SMBUtil.writeTime(nowMs, buf, p);
    p += 8;
    SMBUtil.writeTime(nowMs, buf, p);
    p += 8;
    SMBUtil.writeInt2(secOffset, buf, p);
    SMBUtil.writeInt2(negTokenInit.length, buf, p + 2);
    p += 4;
    SMBUtil.writeInt4(0, buf, p); // NegotiateContextOffset
    p += 4;
    buf.setRange(secOffset, secOffset + negTokenInit.length, negTokenInit);
    return buf;
  }

  Uint8List _handleSessionSetup(Uint8List req, int messageId, int reqSessionId) {
    server.stats.sessionSetupAttempts++;
    final secOff = SMBUtil.readInt2(req, 64 + 12);
    final secLen = SMBUtil.readInt2(req, 64 + 14);
    if (secOff + secLen > req.length) {
      server.stats.sessionSetupFailCount++;
      return _buildError(
        command: Smb2Constants.SMB2_SESSION_SETUP,
        status: NtStatus.NT_STATUS_INVALID_PARAMETER,
        messageId: messageId,
        treeId: 0,
        sessionId: reqSessionId,
      );
    }
    final secBuf = Uint8List.sublistView(req, secOff, secOff + secLen);

    // Extract inner NTLMSSP blob from SPNEGO token (NegTokenInit or NegTokenTarg).
    final ntlmBlob = _extractNtlmsspBlob(secBuf);
    if (ntlmBlob == null || ntlmBlob.length < 12) {
      server.stats.sessionSetupFailCount++;
      return _buildError(
        command: Smb2Constants.SMB2_SESSION_SETUP,
        status: NtStatus.NT_STATUS_LOGON_FAILURE,
        messageId: messageId,
        treeId: 0,
        sessionId: reqSessionId,
      );
    }
    final msgType = NtlmPacket.readULong(ntlmBlob, 8);

    if (msgType == NtlmPacket.NTLMSSP_TYPE1) {
      // Round 1: issue NTLM Type 2 challenge wrapped in SPNEGO NegTokenTarg.
      _sessionId = 0x1001 + server.stats.tcpAccepts;
      final challenge = server._nextRandomBytes(8);
      _serverChallenge = challenge;

      final targetInfo = _buildTargetInfo('ECHOLAB');
      const flags = NtlmFlags.NTLMSSP_NEGOTIATE_UNICODE |
          NtlmFlags.NTLMSSP_REQUEST_TARGET |
          NtlmFlags.NTLMSSP_NEGOTIATE_NTLM |
          NtlmFlags.NTLMSSP_NEGOTIATE_SIGN |
          NtlmFlags.NTLMSSP_NEGOTIATE_ALWAYS_SIGN |
          NtlmFlags.NTLMSSP_NEGOTIATE_EXTENDED_SESSIONSECURITY |
          NtlmFlags.NTLMSSP_NEGOTIATE_TARGET_INFO |
          NtlmFlags.NTLMSSP_NEGOTIATE_128 |
          NtlmFlags.NTLMSSP_NEGOTIATE_KEY_EXCH |
          NtlmFlags.NTLMSSP_TARGET_TYPE_SERVER;
      final type2 = Type2Message(
        flags,
        challenge,
        'ECHOLAB',
        Uint8List(8),
        targetInfo,
      ).toByteArray();

      final spnegoResp = NegTokenTarg(
        NegTokenTarg.ACCEPT_INCOMPLETE,
        LoopbackSmb2TestServer._ntlmsspOid,
        type2,
        null,
      ).toByteArray();

      return _buildSessionSetupResponse(
        status: NtStatus.NT_STATUS_MORE_PROCESSING_REQUIRED,
        messageId: messageId,
        sessionId: _sessionId,
        secBlob: spnegoResp,
      );
    }

    if (msgType == NtlmPacket.NTLMSSP_TYPE3 && _serverChallenge != null) {
      final verifiedKey = _verifyNtlmType3AndDeriveSessionKey(
        ntlmBlob,
        _serverChallenge!,
      );
      if (verifiedKey == null) {
        server.stats.sessionSetupFailCount++;
        return _buildError(
          command: Smb2Constants.SMB2_SESSION_SETUP,
          status: NtStatus.NT_STATUS_LOGON_FAILURE,
          messageId: messageId,
          treeId: 0,
          sessionId: _sessionId,
        );
      }

      _authenticated = true;
      _signingDigest = Smb2SigningDigest(
        verifiedKey,
        Smb2Constants.SMB2_DIALECT_0210,
        null,
      );
      server.stats.sessionSetupSuccessCount++;

      final spnegoDone = NegTokenTarg(
        NegTokenTarg.ACCEPT_COMPLETED,
        null,
        null,
        null,
      ).toByteArray();
      return _buildSessionSetupResponse(
        status: NtStatus.NT_STATUS_OK,
        messageId: messageId,
        sessionId: _sessionId,
        secBlob: spnegoDone,
      );
    }

    server.stats.sessionSetupFailCount++;
    return _buildError(
      command: Smb2Constants.SMB2_SESSION_SETUP,
      status: NtStatus.NT_STATUS_LOGON_FAILURE,
      messageId: messageId,
      treeId: 0,
      sessionId: reqSessionId,
    );
  }

  Uint8List _buildSessionSetupResponse({
    required int status,
    required int messageId,
    required int sessionId,
    required Uint8List secBlob,
  }) {
    const secOff = 64 + 8;
    final buf = _buildHeader(
      command: Smb2Constants.SMB2_SESSION_SETUP,
      status: status,
      messageId: messageId,
      treeId: 0,
      sessionId: sessionId,
      bodyLength: 8 + secBlob.length,
    );
    SMBUtil.writeInt2(9, buf, 64); // StructureSize
    SMBUtil.writeInt2(0, buf, 66); // SessionFlags
    SMBUtil.writeInt2(secOff, buf, 68);
    SMBUtil.writeInt2(secBlob.length, buf, 70);
    buf.setRange(secOff, secOff + secBlob.length, secBlob);
    return buf;
  }

  Uint8List? _extractNtlmsspBlob(Uint8List spnego) {
    // Search for exact 8-byte "NTLMSSP\0" signature inside the ASN.1 SPNEGO envelope.
    const sig = <int>[0x4E, 0x54, 0x4C, 0x4D, 0x53, 0x53, 0x50, 0x00];
    for (var i = 0; i <= spnego.length - sig.length; i++) {
      var match = true;
      for (var j = 0; j < sig.length; j++) {
        if (spnego[i + j] != sig[j]) {
          match = false;
          break;
        }
      }
      if (match) {
        return Uint8List.sublistView(spnego, i);
      }
    }
    return null;
  }

  Uint8List _buildTargetInfo(String name) {
    final nameBytes = _encodeUtf16le(name);
    final b = BytesBuilder(copy: false);
    void addAv(int id, Uint8List value) {
      final hdr = Uint8List(4);
      SMBUtil.writeInt2(id, hdr, 0);
      SMBUtil.writeInt2(value.length, hdr, 2);
      b.add(hdr);
      b.add(value);
    }

    addAv(0x0002, nameBytes); // MsvAvNbDomainName
    addAv(0x0001, nameBytes); // MsvAvNbComputerName
    addAv(0x0000, Uint8List(0)); // MsvAvEOL
    return b.takeBytes();
  }

  Uint8List? _verifyNtlmType3AndDeriveSessionKey(
    Uint8List type3,
    Uint8List serverChallenge,
  ) {
    if (type3.length < 64) return null;
    final ntResp = NtlmPacket.readSecurityBuffer(type3, 20);
    final domainBytes = NtlmPacket.readSecurityBuffer(type3, 28);
    final userBytes = NtlmPacket.readSecurityBuffer(type3, 36);
    final encSessionKey = NtlmPacket.readSecurityBuffer(type3, 52);
    final flags = NtlmPacket.readULong(type3, 60);
    final isUnicode = (flags & NtlmFlags.NTLMSSP_NEGOTIATE_UNICODE) != 0;

    final domain = isUnicode
        ? _decodeUtf16le(domainBytes)
        : String.fromCharCodes(domainBytes);
    final user = isUnicode
        ? _decodeUtf16le(userBytes)
        : String.fromCharCodes(userBytes);

    if (user.toLowerCase() != server.username.toLowerCase()) {
      return null;
    }
    if (ntResp.length <= 16) return null;

    final ntProofStr = Uint8List.sublistView(ntResp, 0, 16);
    final clientBlob = Uint8List.sublistView(ntResp, 16);

    final passwordHash = NtlmUtil.getNTHash(server.password);
    final responseKeyNT = NtlmUtil.nTOWFv2Hash(domain, user, passwordHash);

    final hmacProof = Crypto.getHMACT64(responseKeyNT);
    hmacProof.updateBuff(serverChallenge);
    hmacProof.updateBuff(clientBlob);
    final expectedProof = hmacProof.digest();

    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= expectedProof[i] ^ ntProofStr[i];
    }
    if (diff != 0) return null;

    final hmacKey = Crypto.getHMACT64(responseKeyNT);
    hmacKey.update(ntProofStr, 0, 16);
    final userSessionKey = hmacKey.digest();

    if ((flags & NtlmFlags.NTLMSSP_NEGOTIATE_KEY_EXCH) != 0 &&
        encSessionKey.length == 16) {
      final exportedKey = Uint8List(16);
      final rc4 = Crypto.getArcfour(userSessionKey);
      rc4.processBytes(encSessionKey, 0, 16, exportedKey, 0);
      return exportedKey;
    }
    return userSessionKey;
  }

  Uint8List _handleTreeConnect(Uint8List req, int messageId, int sessionId) {
    server.stats.treeConnectCount++;
    if (!_authenticated) {
      return _buildError(
        command: Smb2Constants.SMB2_TREE_CONNECT,
        status: NtStatus.NT_STATUS_ACCESS_DENIED,
        messageId: messageId,
        treeId: 0,
        sessionId: sessionId,
      );
    }
    final pathOff = SMBUtil.readInt2(req, 64 + 4);
    final pathLen = SMBUtil.readInt2(req, 64 + 6);
    if (pathOff + pathLen > req.length) {
      return _buildError(
        command: Smb2Constants.SMB2_TREE_CONNECT,
        status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
        messageId: messageId,
        treeId: 0,
        sessionId: sessionId,
      );
    }
    final uncPath = _decodeUtf16le(
      Uint8List.sublistView(req, pathOff, pathOff + pathLen),
    );
    // Expected form: \\127.0.0.1\<shareName>
    final segments =
        uncPath.split('\\').where((s) => s.isNotEmpty).toList(growable: false);
    final share = segments.length >= 2 ? segments[1] : '';
    if (share.toLowerCase() != server.shareName.toLowerCase()) {
      return _buildError(
        command: Smb2Constants.SMB2_TREE_CONNECT,
        status: NtStatus.NT_STATUS_BAD_NETWORK_NAME,
        messageId: messageId,
        treeId: 0,
        sessionId: sessionId,
      );
    }

    _treeId = 1;
    final buf = _buildHeader(
      command: Smb2Constants.SMB2_TREE_CONNECT,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: _treeId,
      sessionId: sessionId,
      bodyLength: 16,
    );
    SMBUtil.writeInt2(16, buf, 64); // StructureSize
    buf[66] = Smb2Constants.SMB2_SHARE_TYPE_DISK;
    SMBUtil.writeInt4(0, buf, 68); // ShareFlags
    SMBUtil.writeInt4(0, buf, 72); // Capabilities
    SMBUtil.writeInt4(0x001F01FF, buf, 76); // MaximalAccess
    return buf;
  }

  FileSystemEntity? _resolveShareEntity(String rawRelPath) {
    final normalized = rawRelPath.replaceAll('\\', '/').trim();
    final parts = normalized
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .toList(growable: false);
    if (parts.any((p) => p == '..')) return null;

    final sep = Platform.pathSeparator;
    final fullPath = parts.isEmpty
        ? server.rootDir.path
        : '${server.rootDir.path}$sep${parts.join(sep)}';
    final type = FileSystemEntity.typeSync(fullPath);
    if (type == FileSystemEntityType.directory) return Directory(fullPath);
    if (type == FileSystemEntityType.file) return File(fullPath);
    return null;
  }

  ({Uint8List packet, Uint8List? openedFileId}) _handleCreate(
    Uint8List req,
    int messageId,
    int treeId,
    int sessionId,
  ) {
    server.stats.createCount++;
    final nameOff = SMBUtil.readInt2(req, 64 + 44);
    final nameLen = SMBUtil.readInt2(req, 64 + 46);
    var relPath = '';
    if (nameLen > 0 && nameOff + nameLen <= req.length) {
      relPath = _decodeUtf16le(
        Uint8List.sublistView(req, nameOff, nameOff + nameLen),
      );
    }

    final entity = _resolveShareEntity(relPath);
    if (entity == null) {
      return (
        packet: _buildError(
          command: Smb2Constants.SMB2_CREATE,
          status: NtStatus.NT_STATUS_OBJECT_NAME_NOT_FOUND,
          messageId: messageId,
          treeId: treeId,
          sessionId: sessionId,
        ),
        openedFileId: null,
      );
    }

    final isDir = entity is Directory;
    final stat = entity.statSync();
    final size = isDir ? 0 : stat.size;
    final attrs = isDir ? 0x00000010 : 0x00000080;
    final modMs = stat.modified.millisecondsSinceEpoch;

    final fileId = Uint8List(16);
    SMBUtil.writeInt8(_nextHandleSeq++, fileId, 0);
    SMBUtil.writeInt8(0x534D4232, fileId, 8);
    _handles[_fileIdKey(fileId)] = _OpenHandle(
      fileId: fileId,
      entity: entity,
      isDirectory: isDir,
    );

    final buf = _buildHeader(
      command: Smb2Constants.SMB2_CREATE,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 88,
    );
    var p = 64;
    SMBUtil.writeInt2(89, buf, p); // StructureSize
    buf[p + 2] = 0; // OplockLevel
    buf[p + 3] = 0; // Flags
    p += 4;
    SMBUtil.writeInt4(1, buf, p); // FILE_OPENED
    p += 4;
    SMBUtil.writeTime(modMs, buf, p);
    p += 8;
    SMBUtil.writeTime(modMs, buf, p);
    p += 8;
    SMBUtil.writeTime(modMs, buf, p);
    p += 8;
    SMBUtil.writeTime(modMs, buf, p);
    p += 8;
    SMBUtil.writeInt8(size, buf, p); // AllocationSize
    p += 8;
    SMBUtil.writeInt8(size, buf, p); // EndOfFile
    p += 8;
    SMBUtil.writeInt4(attrs, buf, p); // FileAttributes
    p += 4;
    SMBUtil.writeInt4(0, buf, p); // Reserved2
    p += 4;
    buf.setRange(p, p + 16, fileId);
    p += 16;
    SMBUtil.writeInt4(0, buf, p); // CreateContextsOffset
    p += 4;
    SMBUtil.writeInt4(0, buf, p); // CreateContextsLength
    return (packet: buf, openedFileId: fileId);
  }

  Uint8List _handleQueryDirectory(
    Uint8List req,
    int messageId,
    int treeId,
    int sessionId, {
    Uint8List? compoundFileId,
  }) {
    server.stats.queryDirCount++;
    final reqFileId = _resolveFileId(req, 64 + 8, compoundFileId);
    final handle = _handles[_fileIdKey(reqFileId)];
    if (handle == null || !handle.isDirectory) {
      return _buildError(
        command: Smb2Constants.SMB2_QUERY_DIRECTORY,
        status: NtStatus.NT_STATUS_INVALID_HANDLE,
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }

    if (handle.dirEnumerated) {
      return _buildError(
        command: Smb2Constants.SMB2_QUERY_DIRECTORY,
        status: NtStatus.NT_STATUS_NO_MORE_FILES,
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }
    handle.dirEnumerated = true;

    final children = (handle.entity as Directory)
        .listSync(followLinks: false)
        .toList(growable: false);
    if (children.isEmpty) {
      return _buildError(
        command: Smb2Constants.SMB2_QUERY_DIRECTORY,
        status: NtStatus.NT_STATUS_NO_MORE_FILES,
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }

    final dirBuf = BytesBuilder(copy: false);
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final isDir = child is Directory;
      final st = child.statSync();
      final name = child.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .last;
      final nameBytes = _encodeUtf16le(name);
      final rawEntryLen = 94 + nameBytes.length;
      final alignedLen = (rawEntryLen + 7) & ~7;
      final isLast = i == children.length - 1;
      final entry = Uint8List(isLast ? rawEntryLen : alignedLen);

      var p = 0;
      SMBUtil.writeInt4(isLast ? 0 : alignedLen, entry, p); // NextEntryOffset
      p += 4;
      SMBUtil.writeInt4(i, entry, p); // FileIndex
      p += 4;
      final modMs = st.modified.millisecondsSinceEpoch;
      SMBUtil.writeTime(modMs, entry, p);
      p += 8;
      SMBUtil.writeTime(modMs, entry, p);
      p += 8;
      SMBUtil.writeTime(modMs, entry, p);
      p += 8;
      SMBUtil.writeTime(modMs, entry, p);
      p += 8;
      final sz = isDir ? 0 : st.size;
      SMBUtil.writeInt8(sz, entry, p); // EndOfFile
      p += 8;
      SMBUtil.writeInt8(sz, entry, p); // AllocationSize
      p += 8;
      SMBUtil.writeInt4(isDir ? 0x10 : 0x80, entry, p); // ExtFileAttributes
      p += 4;
      SMBUtil.writeInt4(nameBytes.length, entry, p); // FileNameLength
      p += 4;
      SMBUtil.writeInt4(0, entry, p); // EaSize
      p += 4;
      entry[p] = 0; // ShortNameLength
      p += 2; // ShortNameLength + Reserved
      p += 24; // ShortName[24]
      entry.setRange(p, p + nameBytes.length, nameBytes);
      dirBuf.add(entry);
    }

    final payload = dirBuf.takeBytes();
    const outOffset = 64 + 8;
    final buf = _buildHeader(
      command: Smb2Constants.SMB2_QUERY_DIRECTORY,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 8 + payload.length,
    );
    SMBUtil.writeInt2(9, buf, 64); // StructureSize
    SMBUtil.writeInt2(outOffset, buf, 66); // OutputBufferOffset
    SMBUtil.writeInt4(payload.length, buf, 68); // OutputBufferLength
    buf.setRange(outOffset, outOffset + payload.length, payload);
    return buf;
  }

  Future<Uint8List> _handleRead(
    Uint8List req,
    int messageId,
    int treeId,
    int sessionId, {
    Uint8List? compoundFileId,
  }) async {
    server.stats.readCount++;
    final readNumber = server.stats.readCount;

    if (server.readDelay > Duration.zero) {
      await Future<void>.delayed(server.readDelay);
      if (_closed) return Uint8List(0);
    }

    if (server.dropSocketOnReadNumbers.remove(readNumber)) {
      server.stats.injectedSocketDrops++;
      _closed = true;
      socket.destroy();
      return Uint8List(0);
    }
    if (server.truncatePacketOnReadNumbers.remove(readNumber)) {
      server.stats.injectedTruncatedPackets++;
      final partial = Uint8List(4 + 48);
      partial[0] = 0x00;
      partial[1] = 0x00;
      partial[2] = 0x02;
      partial[3] = 0x00; // advertises 512 bytes, sends only 48 before EOF
      partial[4] = 0xFE;
      partial[5] = 0x53;
      partial[6] = 0x4D;
      partial[7] = 0x42;
      SMBUtil.writeInt2(64, partial, 8);
      SMBUtil.writeInt2(Smb2Constants.SMB2_READ, partial, 16);
      SMBUtil.writeInt8(messageId, partial, 28);
      try {
        socket.add(partial);
        await socket.flush();
      } catch (_) {}
      _closed = true;
      socket.destroy();
      return Uint8List(0);
    }
    if (server.sessionDeletedOnReadNumbers.remove(readNumber)) {
      server.stats.injectedStatusErrors++;
      return _buildError(
        command: Smb2Constants.SMB2_READ,
        status: 0xC0000203, // STATUS_USER_SESSION_DELETED
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }

    final readLen = SMBUtil.readInt4(req, 64 + 4);
    final offset = SMBUtil.readInt8(req, 64 + 8);
    final reqFileId = _resolveFileId(req, 64 + 16, compoundFileId);
    final handle = _handles[_fileIdKey(reqFileId)];
    if (handle == null || handle.isDirectory) {
      return _buildError(
        command: Smb2Constants.SMB2_READ,
        status: NtStatus.NT_STATUS_INVALID_HANDLE,
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }

    final file = handle.entity as File;
    final total = file.lengthSync();
    if (offset >= total) {
      return _buildError(
        command: Smb2Constants.SMB2_READ,
        status: NtStatus.NT_STATUS_END_OF_FILE,
        messageId: messageId,
        treeId: treeId,
        sessionId: sessionId,
      );
    }
    final actualLen = min(readLen, total - offset);
    final raf = file.openSync(mode: FileMode.read);
    Uint8List data;
    try {
      raf.setPositionSync(offset);
      data = raf.readSync(actualLen);
    } finally {
      raf.closeSync();
    }
    server.stats.bytesServed += data.length;

    const dataOffset = 64 + 16;
    final buf = _buildHeader(
      command: Smb2Constants.SMB2_READ,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 16 + data.length,
    );
    SMBUtil.writeInt2(17, buf, 64); // StructureSize
    buf[66] = dataOffset; // DataOffset
    SMBUtil.writeInt4(data.length, buf, 68); // DataLength
    SMBUtil.writeInt4(0, buf, 72); // DataRemaining
    SMBUtil.writeInt4(0, buf, 76); // Reserved2
    buf.setRange(dataOffset, dataOffset + data.length, data);
    return buf;
  }

  Uint8List _handleClose(
    Uint8List req,
    int messageId,
    int treeId,
    int sessionId, {
    Uint8List? compoundFileId,
  }) {
    server.stats.closeCount++;
    final closeFlags = SMBUtil.readInt2(req, 64 + 2);
    final reqFileId = _resolveFileId(req, 64 + 8, compoundFileId);
    final handle = _handles.remove(_fileIdKey(reqFileId));

    final buf = _buildHeader(
      command: Smb2Constants.SMB2_CLOSE,
      status: NtStatus.NT_STATUS_OK,
      messageId: messageId,
      treeId: treeId,
      sessionId: sessionId,
      bodyLength: 60,
    );
    SMBUtil.writeInt2(60, buf, 64); // StructureSize
    if (handle != null && (closeFlags & 0x1) != 0) {
      final isDir = handle.isDirectory;
      final st = handle.entity.statSync();
      final sz = isDir ? 0 : st.size;
      final modMs = st.modified.millisecondsSinceEpoch;
      SMBUtil.writeInt2(0x1, buf, 66); // SMB2_CLOSE_FLAG_POSTQUERY_ATTRIB
      var p = 72;
      SMBUtil.writeTime(modMs, buf, p);
      p += 8;
      SMBUtil.writeTime(modMs, buf, p);
      p += 8;
      SMBUtil.writeTime(modMs, buf, p);
      p += 8;
      SMBUtil.writeTime(modMs, buf, p);
      p += 8;
      SMBUtil.writeInt8(sz, buf, p);
      p += 8;
      SMBUtil.writeInt8(sz, buf, p);
      p += 8;
      SMBUtil.writeInt4(isDir ? 0x10 : 0x80, buf, p);
    }
    return buf;
  }

  Uint8List _resolveFileId(Uint8List req, int offset, Uint8List? compoundFileId) {
    final raw = Uint8List.sublistView(req, offset, offset + 16);
    var allFf = true;
    for (var i = 0; i < 16; i++) {
      if (raw[i] != 0xFF) {
        allFf = false;
        break;
      }
    }
    if (allFf && compoundFileId != null) {
      return compoundFileId;
    }
    return raw;
  }

  String _fileIdKey(Uint8List fileId) =>
      fileId.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
