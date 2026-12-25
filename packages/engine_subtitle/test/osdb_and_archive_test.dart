import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

Uint8List _buildZip(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('OsdbFileHasher', () {
    test('produces identical 16-char hex hash across bytes, File, and ByteRangeReader', () async {
      final data = Uint8List(200 * 1024);
      for (var i = 0; i < data.length; i++) {
        data[i] = (i * 31 + 7) & 0xff;
      }

      final bytesRes = OsdbFileHasher.hashBytes(data);
      expect(bytesRes.isOk, isTrue);
      final expectedHash = bytesRes.valueOrNull!;
      expect(expectedHash.length, 16);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(expectedHash), isTrue);

      final tmpDir = await Directory.systemTemp.createTemp('osdb_hash_test_');
      try {
        final f = File('${tmpDir.path}${Platform.pathSeparator}sample.mp4');
        await f.writeAsBytes(data, flush: true);
        final fileRes = await OsdbFileHasher.hashFile(f);
        expect(fileRes.valueOrNull, expectedHash);
      } finally {
        await tmpDir.delete(recursive: true);
      }

      final rangeRes = await OsdbFileHasher.hashFromRangeReader(
        fileSize: data.length,
        readRange: (offset, length) async => Ok<Uint8List, EchoError>(
          Uint8List.sublistView(data, offset, offset + length),
        ),
      );
      expect(rangeRes.valueOrNull, expectedHash);
    });

    test('rejects files smaller than 64KB', () {
      final res = OsdbFileHasher.hashBytes(Uint8List(1024));
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('SubtitleArchiveExtractor (Isolate ZIP & magic guards)', () {
    test('passes plain SRT through unchanged', () async {
      final raw = Uint8List.fromList(
        '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n'.codeUnits,
      );
      final res = await SubtitleArchiveExtractor.extract(
        bytes: raw,
        fileName: 'friends.en.srt',
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.length, 1);
      expect(res.valueOrNull!.first.fileName, 'friends.en.srt');
      expect(res.valueOrNull!.first.isRecommended, isTrue);
    });

    test('extracts multi-file ZIP, ignores __MACOSX & traversal, ranks by S/E and language', () async {
      final srt = Uint8List.fromList(
        '1\n00:00:01,000 --> 00:00:02,000\nHi\n'.codeUnits,
      );
      final zipBytes = _buildZip(<String, Uint8List>{
        '__MACOSX/._Friends.S01E02.en.srt': srt,
        '../escape.srt': srt,
        'readme.txt': Uint8List.fromList('notes'.codeUnits),
        'Friends.S01E01.zh.srt': srt,
        'Friends.S01E02.en.srt': srt,
      });

      final res = await SubtitleArchiveExtractor.extract(
        bytes: zipBytes,
        fileName: 'pack.zip',
        preferredLanguage: 'en',
        season: 1,
        episode: 2,
      );
      expect(res.isOk, isTrue);
      final entries = res.valueOrNull!;
      expect(entries.length, 2);
      expect(entries.first.fileName, 'Friends.S01E02.en.srt');
      expect(entries.first.isRecommended, isTrue);
      expect(entries.any((e) => e.fileName.contains('escape')), isFalse);
    });

    test('returns EchoErrorCode.unsupportedFormat for RAR and 7z magic headers', () async {
      final rarBytes = Uint8List.fromList(<int>[0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]);
      final rarRes = await SubtitleArchiveExtractor.extract(
        bytes: rarBytes,
        fileName: 'sub.rar',
      );
      expect(rarRes.errorOrNull?.code, EchoErrorCode.unsupportedFormat);

      final sevenZBytes =
          Uint8List.fromList(<int>[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0x00]);
      final sevenZRes = await SubtitleArchiveExtractor.extract(
        bytes: sevenZBytes,
        fileName: 'sub.7z',
      );
      expect(sevenZRes.errorOrNull?.code, EchoErrorCode.unsupportedFormat);
    });
  });
}
