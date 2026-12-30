import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:smb_connect/src/connect/impl/base_configuration.dart';
import 'package:smb_connect/src/connect/impl/smb2/session/smb2_session_setup_response.dart';
import 'package:smb_connect/src/connect/impl/smb2/smb2_constants.dart';
import 'package:smb_connect/src/connect/impl/smb2/smb2_signing_digest.dart';
import 'package:smb_connect/src/exceptions.dart';
import 'package:smb_connect/src/smb/authentication_type.dart';
import 'package:smb_connect/src/smb/ntlm_password_authenticator.dart';
import 'package:test/test.dart';

const _sessionKey = <int>[
  0x92,
  0xdc,
  0x50,
  0x9e,
  0xe4,
  0xf9,
  0xf5,
  0x81,
  0xa8,
  0x26,
  0xae,
  0x9f,
  0x51,
  0x7f,
  0xfd,
  0x0a,
];

const _token = <int>[
  0xa1,
  0x07,
  0x30,
  0x05,
  0xa0,
  0x03,
  0x0a,
  0x01,
  0x00,
];

BaseConfiguration _config() => BaseConfiguration(
      credentials: NtlmPasswordAuthenticator(
        type: AuthenticationType.USER,
        domain: '',
        username: 'echouser',
        password: 'echopass',
      ),
      username: 'echouser',
      password: 'echopass',
      domain: '',
    );

void _writeUint32Le(Uint8List packet, int offset, int value) {
  packet[offset] = value & 0xff;
  packet[offset + 1] = (value >> 8) & 0xff;
  packet[offset + 2] = (value >> 16) & 0xff;
  packet[offset + 3] = (value >> 24) & 0xff;
}

Uint8List _packet({
  required int length,
  List<int>? signature,
  int nextCommand = 0,
}) {
  final packet = Uint8List(length);
  packet.setRange(0, 4, const [0xfe, 0x53, 0x4d, 0x42]);
  packet[4] = 0x40;
  packet[12] = Smb2Constants.SMB2_SESSION_SETUP;
  packet[14] = 1;
  packet[16] = Smb2Constants.SMB2_FLAGS_SERVER_TO_REDIR |
      Smb2Constants.SMB2_FLAGS_SIGNED;
  _writeUint32Le(packet, 20, nextCommand);
  packet[24] = 3;
  packet[40] = 0x77;
  packet[41] = 0x77;
  packet[42] = 0x2e;
  packet[43] = 0x68;
  packet[64] = 9;
  packet[68] = 0x48;
  packet[70] = _token.length;
  packet.setRange(72, 72 + _token.length, _token);
  if (signature != null) {
    packet.setRange(48, 64, signature);
  }
  return packet;
}

List<int> _referenceSignature(Uint8List packet, int signedLength) {
  final signedBytes = Uint8List.fromList(packet.sublist(0, signedLength));
  signedBytes.fillRange(48, 64, 0);
  return Hmac(sha256, _sessionKey).convert(signedBytes).bytes.sublist(0, 16);
}

Smb2SessionSetupResponse _response(
  int readSize, {
  Smb2SessionSetupResponse? next,
}) {
  final response = Smb2SessionSetupResponse(_config())
    ..setRetainPayload()
    ..setReadSize(readSize);
  response.setDigest(
    Smb2SigningDigest(
      Uint8List.fromList(_sessionKey),
      Smb2Constants.SMB2_DIALECT_0210,
      null,
    ),
  );
  response.setNext(next);
  return response;
}

Uint8List _signedPacket(
  int length, {
  int? signatureLength,
  int nextCommand = 0,
}) {
  final packet = _packet(length: length, nextCommand: nextCommand);
  final signedLength = signatureLength ?? length;
  packet.setRange(48, 64, _referenceSignature(packet, signedLength));
  return packet;
}

void main() {
  group('SMB2.1 SESSION_SETUP response signing', () {
    test('accepts the complete 88-byte wire span with 7-byte padding', () {
      final packet = _signedPacket(88);
      final response = _response(packet.length);

      expect(response.decode(packet, 0), 88);
      expect(response.getRawPayload(), hasLength(88));
      expect(response.getRawPayload()!.sublist(81), List<int>.filled(7, 0));
    });

    test('accepts the unpadded 81-byte compatibility path', () {
      final packet = _signedPacket(81);
      final response = _response(packet.length);

      expect(response.decode(packet, 0), 81);
      expect(response.getRawPayload(), hasLength(81));
    });

    test('accepts the final segment of a compound response', () {
      final packet = _signedPacket(88);
      final response = _response(packet.length);

      expect(response.decode(packet, 0, compound: true), 88);
      expect(response.getRawPayload(), hasLength(88));
    });

    test('keeps 8-byte alignment for a non-final compound segment', () {
      final packet = _signedPacket(88, nextCommand: 88);
      final response = _response(
        packet.length,
        next: _response(packet.length),
      );

      expect(response.decode(packet, 0, compound: true), 88);
      expect(response.getRawPayload(), hasLength(88));
    });

    test('rejects a non-final signature that omits alignment padding', () {
      final packet = _signedPacket(
        88,
        nextCommand: 88,
        signatureLength: 81,
      );
      final response = _response(
        packet.length,
        next: _response(packet.length),
      );

      expect(
        () => response.decode(packet, 0, compound: true),
        throwsA(isA<SmbProtocolDecodingException>()),
      );
    });

    test('rejects an unaligned non-final compound next-command offset', () {
      final packet = _signedPacket(88, nextCommand: 82);
      final response = _response(
        packet.length,
        next: _response(packet.length),
      );

      expect(
        () => response.decode(packet, 0, compound: true),
        throwsA(isA<SmbProtocolDecodingException>()),
      );
    });

    test('rejects a signature calculated over the truncated 81-byte span', () {
      final packet = _signedPacket(88, signatureLength: 81);
      final response = _response(packet.length);

      expect(
        () => response.decode(packet, 0),
        throwsA(isA<SmbProtocolDecodingException>()),
      );
    });

    test('rejects a modified trailing padding byte', () {
      final packet = _signedPacket(88);
      expect(packet.sublist(81), List<int>.filled(7, 0));
      packet[87] = 0x01;
      final response = _response(packet.length);

      expect(
        () => response.decode(packet, 0),
        throwsA(isA<SmbProtocolDecodingException>()),
      );
    });

    test('rejects a modified full-span signature', () {
      final packet = _signedPacket(88);
      packet[48] ^= 0x01;
      final response = _response(packet.length);

      expect(
        () => response.decode(packet, 0),
        throwsA(isA<SmbProtocolDecodingException>()),
      );
    });
  });
}
