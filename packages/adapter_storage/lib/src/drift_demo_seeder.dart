import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'echo_database_write_ops.dart';

/// Persistent [EchoDatabase]-backed [SubtitlePayloadStore] confined to
/// `adapter_storage` (ADR-0007, ADR-0008).
final class DriftSubtitlePayloadStore implements SubtitlePayloadStore {
  const DriftSubtitlePayloadStore(this.db);

  final EchoDatabase db;

  @override
  Future<Result<void, EchoError>> writePayload(String hash, String json) async {
    try {
      await db.setSetting('subtitle.blob.$hash', json);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '写入规范化字幕载荷失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> readPayload(String hash) async {
    try {
      final raw = await db.getSetting('subtitle.blob.$hash');
      return Ok<String?, EchoError>(raw);
    } catch (e) {
      return Err<String?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取规范化字幕载荷失败',
          cause: e,
        ),
      );
    }
  }
}

/// Seeds the bundled compliant bilingual demo video exactly once on first launch.
final class DemoSeeder implements DemoSeederPort {
  DemoSeeder({
    required this.db,
    required this.loadAssetString,
    SubtitlePayloadStore? payloadStore,
  }) : _payloadStore = payloadStore;

  static const String demoMediaId = 'demo-sprite-fright';
  static const String demoAssetPath = 'assets/demo/demo_sprite_fright.mp4';
  static const String demoEnSrtPath = 'assets/demo/demo_sprite_fright_en.srt';
  static const String demoZhSrtPath = 'assets/demo/demo_sprite_fright_zh.srt';
  static const String demoSeededSettingKey = 'demo.seeded';
  static const String demoEnBlobHash = 'demo-sprite-fright-en-v1';
  static const String demoZhBlobHash = 'demo-sprite-fright-zh-v1';
  static const String demoBlobHash = demoEnBlobHash;

  final EchoDatabase db;
  final AssetStringLoader loadAssetString;
  final SubtitlePayloadStore? _payloadStore;

  /// Seeds demo media, bindings, and FTS5 cues if never seeded before.
  /// Returns `true` when demo rows were inserted, `false` when skipped.
  @override
  Future<Result<bool, EchoError>> seedIfNeeded() async {
    try {
      final alreadySeeded = await db.getSetting(demoSeededSettingKey);
      if (alreadySeeded == 'true') {
        return const Ok<bool, EchoError>(false);
      }

      final existing = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(demoMediaId)))
          .getSingleOrNull();
      if (existing != null) {
        await db.setSetting(demoSeededSettingKey, 'true');
        return const Ok<bool, EchoError>(false);
      }

      final enRaw = await loadAssetString(demoEnSrtPath);
      final zhRaw = await loadAssetString(demoZhSrtPath);

      final enParsed = FormatParser.parse(
        rawText: enRaw,
        fileName: demoEnSrtPath,
      );
      if (enParsed.isErr) {
        return Err<bool, EchoError>(enParsed.errorOrNull!);
      }

      final zhParsed = FormatParser.parse(
        rawText: zhRaw,
        fileName: demoZhSrtPath,
      );
      if (zhParsed.isErr) {
        return Err<bool, EchoError>(zhParsed.errorOrNull!);
      }

      final enCues = SubtitleNormalizer.normalize(enParsed.valueOrNull!);
      final zhCues = SubtitleNormalizer.normalize(zhParsed.valueOrNull!);
      final alignedForFts = DualTrackAligner.align(
        primary: enCues,
        secondary: zhCues,
      );
      final fingerprint = SubtitleNormalizer.computeContentFingerprint(enCues);

      final enPayloadJson = jsonEncode(
        <String, dynamic>{
          'cues': enCues.map((c) => c.toJson()).toList(growable: false),
        },
      );
      final zhPayloadJson = jsonEncode(
        <String, dynamic>{
          'cues': zhCues.map((c) => c.toJson()).toList(growable: false),
        },
      );
      if (_payloadStore != null) {
        final enWrite = await _payloadStore.writePayload(
          demoEnBlobHash,
          enPayloadJson,
        );
        if (enWrite.isErr) {
          return Err<bool, EchoError>(enWrite.errorOrNull!);
        }
        final zhWrite = await _payloadStore.writePayload(
          demoZhBlobHash,
          zhPayloadJson,
        );
        if (zhWrite.isErr) {
          return Err<bool, EchoError>(zhWrite.errorOrNull!);
        }
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: demoMediaId,
                mediaType: 'video',
                title: 'Sprite Fright 2021（内置演示短片）',
                sourceScheme: 'asset',
                sourceUri: demoAssetPath,
                durationMs: const Value(30000),
                lastPositionMs: const Value(0),
                contentFingerprint: Value(fingerprint),
                updatedAt: now,
              ),
            );
        await db.into(db.subtitleBindings).insert(
              SubtitleBindingsCompanion.insert(
                id: 'sb_demo_en',
                mediaId: demoMediaId,
                slot: SubtitleSlot.primaryTarget.dbValue,
                originType: SubtitleOriginType.localFile.dbValue,
                languageCode: 'en',
                fileBlobHash: const Value(demoEnBlobHash),
                updatedAt: now,
              ),
            );
        await db.into(db.subtitleBindings).insert(
              SubtitleBindingsCompanion.insert(
                id: 'sb_demo_zh',
                mediaId: demoMediaId,
                slot: SubtitleSlot.secondaryNative.dbValue,
                originType: SubtitleOriginType.localFile.dbValue,
                languageCode: 'zh',
                fileBlobHash: const Value(demoZhBlobHash),
                updatedAt: now,
              ),
            );
      });

      await db.insertSubtitleFtsCues(
        alignedForFts
            .map(
              (c) => SubtitleFtsEntry(
                mediaId: demoMediaId,
                cueIndex: c.index,
                languageCode: 'en',
                cueText: c.text,
                cueTrans: c.translation,
              ),
            )
            .toList(growable: false),
      );
      await db.setSetting(demoSeededSettingKey, 'true', updatedAtMs: now);
      await db.setSetting('subtitle.blob.$demoEnBlobHash', enPayloadJson,
          updatedAtMs: now);
      await db.setSetting('subtitle.blob.$demoZhBlobHash', zhPayloadJson,
          updatedAtMs: now);

      return const Ok<bool, EchoError>(true);
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to seed built-in bilingual demo media',
          cause: e,
        ),
      );
    }
  }
}
