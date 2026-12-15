import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'library_models.dart';

typedef AssetStringLoader = Future<String> Function(String assetPath);

/// Seeds the bundled compliant bilingual demo video exactly once on first launch.
final class DemoSeeder {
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
  static const String demoBlobHash = 'demo-sprite-fright-cues-v1';

  final EchoDatabase db;
  final AssetStringLoader loadAssetString;
  final SubtitlePayloadStore? _payloadStore;

  /// Seeds demo media, bindings, and FTS5 cues if never seeded before.
  /// Returns `true` when demo rows were inserted, `false` when skipped.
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
      final enCues = parseBasicSrt(enRaw);
      final zhCues = parseBasicSrt(zhRaw);

      final merged = <LibrarySubtitleCue>[];
      for (var i = 0; i < enCues.length; i++) {
        final en = enCues[i];
        final zh = i < zhCues.length ? zhCues[i].text : '';
        merged.add(
          LibrarySubtitleCue(
            index: i,
            startMs: en.startMs,
            endMs: en.endMs,
            text: en.text,
            translation: zh,
          ),
        );
      }

      final payloadJson = jsonEncode(
        <String, dynamic>{
          'cues': merged.map((c) => c.toJson()).toList(growable: false),
        },
      );
      if (_payloadStore != null) {
        await _payloadStore.writePayload(demoBlobHash, payloadJson);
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
                updatedAt: now,
              ),
            );
        await db.into(db.subtitleBindings).insert(
              SubtitleBindingsCompanion.insert(
                id: 'sb_demo_en',
                mediaId: demoMediaId,
                slot: 'primary_target',
                originType: 'local_file',
                languageCode: 'en',
                fileBlobHash: const Value(demoBlobHash),
                updatedAt: now,
              ),
            );
        await db.into(db.subtitleBindings).insert(
              SubtitleBindingsCompanion.insert(
                id: 'sb_demo_zh',
                mediaId: demoMediaId,
                slot: 'secondary_native',
                originType: 'local_file',
                languageCode: 'zh',
                fileBlobHash: const Value(demoBlobHash),
                updatedAt: now,
              ),
            );
      });

      await db.insertSubtitleFtsCues(
        merged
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
      await db.setSetting(demoSeededSettingKey, payloadJson);
      // Persist explicit marker and cue payload cleanly.
      await db.setSetting(demoSeededSettingKey, 'true', updatedAtMs: now);
      await db.setSetting('subtitle.blob.$demoBlobHash', payloadJson,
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

  /// Minimal SRT parser used solely for seeding bundled clean UTF-8 demo tracks.
  static List<LibrarySubtitleCue> parseBasicSrt(String raw) {
    final normalized =
        raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (normalized.isEmpty) return const <LibrarySubtitleCue>[];

    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final cues = <LibrarySubtitleCue>[];
    final timePattern = RegExp(
      r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})',
    );

    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList(growable: false);
      if (lines.length < 2) continue;

      final timeIdx = lines.indexWhere((l) => timePattern.hasMatch(l));
      if (timeIdx < 0) continue;
      final match = timePattern.firstMatch(lines[timeIdx])!;
      final startMs = _toMs(match, 1);
      final endMs = _toMs(match, 5);
      final text = lines.sublist(timeIdx + 1).join('\n').trim();
      if (text.isEmpty) continue;

      cues.add(
        LibrarySubtitleCue(
          index: cues.length,
          startMs: startMs,
          endMs: endMs,
          text: text,
        ),
      );
    }
    return cues;
  }

  static int _toMs(RegExpMatch m, int groupOffset) {
    final h = int.parse(m.group(groupOffset)!);
    final min = int.parse(m.group(groupOffset + 1)!);
    final s = int.parse(m.group(groupOffset + 2)!);
    final ms = int.parse(m.group(groupOffset + 3)!);
    return (((h * 60) + min) * 60 + s) * 1000 + ms;
  }
}
