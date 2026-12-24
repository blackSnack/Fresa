import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('DeviceClass', () {
    test('compares by value across OS, form factor, and orientation', () {
      const a = DeviceClass(
        os: HostOperatingSystem.ios,
        formFactor: DeviceFormFactor.tablet,
        orientation: ScreenOrientation.portrait,
      );
      const b = DeviceClass(
        os: HostOperatingSystem.ios,
        formFactor: DeviceFormFactor.tablet,
        orientation: ScreenOrientation.portrait,
      );
      final rotated = a.copyWith(orientation: ScreenOrientation.landscape);
      const desktop = DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(rotated, isNot(equals(a)));
      expect(rotated.os, HostOperatingSystem.ios);
      expect(rotated.formFactor, DeviceFormFactor.tablet);
      expect(rotated.orientation, ScreenOrientation.landscape);
      expect(desktop, isNot(equals(rotated)));
      expect(desktop.toString(), contains('windows'));
    });
  });

  group('MediaFilter & LibrarySort', () {
    test('exposes canonical filter and sort values', () {
      expect(
        MediaFilter.values,
        equals(const <MediaFilter>[
          MediaFilter.all,
          MediaFilter.series,
          MediaFilter.video,
          MediaFilter.audio,
        ]),
      );
      expect(
        LibrarySort.values,
        equals(const <LibrarySort>[
          LibrarySort.recent,
          LibrarySort.added,
          LibrarySort.title,
        ]),
      );
    });
  });

  group('SubtitleDisplayMode & SubtitleSlot', () {
    test('cycles strictly across the 3 frozen subtitle modes', () {
      expect(SubtitleDisplayMode.bilingual.label, '双语');
      expect(SubtitleDisplayMode.targetOnly.label, '仅学习语');
      expect(SubtitleDisplayMode.blind.label, '盲听');

      expect(
        SubtitleDisplayMode.bilingual.next(),
        SubtitleDisplayMode.targetOnly,
      );
      expect(
        SubtitleDisplayMode.targetOnly.next(),
        SubtitleDisplayMode.blind,
      );
      expect(
        SubtitleDisplayMode.blind.next(),
        SubtitleDisplayMode.bilingual,
      );
    });

    test('serializes and parses primary and secondary slots', () {
      expect(SubtitleSlot.primaryTarget.dbValue, 'primary_target');
      expect(SubtitleSlot.secondaryNative.dbValue, 'secondary_native');
      expect(
        SubtitleSlot.tryParse('primary_target'),
        SubtitleSlot.primaryTarget,
      );
      expect(
        SubtitleSlot.tryParse(' SECONDARY_NATIVE '),
        SubtitleSlot.secondaryNative,
      );
      expect(SubtitleSlot.tryParse('unknown_slot'), isNull);
      expect(SubtitleSlot.tryParse(null), isNull);
    });
  });

  group('LanguageTag', () {
    test('normalizes casing and underscores into canonical form', () {
      final enUs = LanguageTag.parse(' EN_us ').valueOrNull!;
      final enUsCanonical = LanguageTag('en-US');
      final zhHans = LanguageTag.parse('zh_hans_cn').valueOrNull!;
      final es419 = LanguageTag.parse('ES-419').valueOrNull!;

      expect(enUs.canonical, 'en-US');
      expect(enUs.primarySubtag, 'en');
      expect(enUs.scriptSubtag, isNull);
      expect(enUs.regionSubtag, 'US');
      expect(enUs, equals(enUsCanonical));
      expect(enUs.hashCode, equals(enUsCanonical.hashCode));

      expect(zhHans.canonical, 'zh-Hans-CN');
      expect(zhHans.primarySubtag, 'zh');
      expect(zhHans.scriptSubtag, 'Hans');
      expect(zhHans.regionSubtag, 'CN');

      expect(es419.canonical, 'es-419');
      expect(es419.regionSubtag, '419');
    });

    test('rejects empty and malformed tags and distinguishes undetermined', () {
      for (final bad in <String>['', '   ', 'e', 'foobar', 'en--us', '../en', 'en/US']) {
        final res = LanguageTag.parse(bad);
        expect(res.isErr, isTrue, reason: 'Expected "$bad" to fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      expect(LanguageTag.undetermined.isUndetermined, isTrue);
      expect(
        LanguageTag.undetermined.matchesBaseLanguage(LanguageTag('en')),
        isFalse,
      );
      expect(
        LanguageTag.undetermined.matchesBaseLanguage(LanguageTag.undetermined),
        isFalse,
      );
      expect(
        LanguageTag('en-GB').matchesBaseLanguage(LanguageTag('en-US')),
        isTrue,
      );
      expect(
        LanguageTag('en-US').matchesBaseLanguage(LanguageTag('ja')),
        isFalse,
      );
    });
  });

  group('StudyLibraryId', () {
    test('normalizes valid language codes and supports future languages', () {
      final en = StudyLibraryId.parse(' EN ').valueOrNull!;
      final fr = StudyLibraryId('fr');
      final yue = StudyLibraryId('yue');
      final zhHans = StudyLibraryId.parse('zh_Hans').valueOrNull!;

      expect(en, equals(StudyLibraryId.en));
      expect(en.hashCode, equals(StudyLibraryId.en.hashCode));
      expect(en.value, 'en');
      expect(StudyLibraryId.es.value, 'es');
      expect(StudyLibraryId.ja.value, 'ja');
      expect(StudyLibraryId.zh.value, 'zh');
      expect(StudyLibraryId.ko.value, 'ko');
      expect(fr.value, 'fr');
      expect(yue.value, 'yue');
      expect(zhHans.value, 'zh-hans');
    });

    test('rejects empty, undetermined, non-ISO, path-traversal, and malformed ids', () {
      for (final bad in <String>[
        '',
        '   ',
        'und',
        'UND',
        'und-Latn',
        'foobar',
        '../en',
        'en/us',
        r'en\us',
        'en!',
        '123',
        'e',
        'en--us',
      ]) {
        final res = StudyLibraryId.parse(bad);
        expect(res.isErr, isTrue, reason: 'Expected "$bad" to be rejected');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
        expect(() => StudyLibraryId(bad), throwsArgumentError);
      }
    });
  });

  group('AssetOwnerKind, AssetBlobRef & SmartDeleteMode', () {
    const validSha =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

    test('exposes all ADR-0008 owner kinds and parses db values', () {
      expect(
        AssetOwnerKind.values.map((k) => k.dbValue).toList(),
        equals(const <String>[
          'container',
          'media',
          'clip',
          'flashcard',
          'dictation',
          'subtitle_binding',
          'subtitle_candidate',
        ]),
      );
      expect(
        AssetOwnerKind.tryParse(' SUBTITLE_BINDING '),
        AssetOwnerKind.subtitleBinding,
      );
      expect(AssetOwnerKind.tryParse('unknown'), isNull);
    });

    test('normalizes SHA-256 and isolates AssetBlobRef equality by libraryId',
        () {
      final enRef = AssetBlobRef.create(
        libraryId: StudyLibraryId.en,
        blobSha256: validSha.toUpperCase(),
        ownerKind: AssetOwnerKind.clip,
        ownerId: ' clip-1 ',
      ).valueOrNull!;
      final enRefSame = AssetBlobRef.create(
        libraryId: StudyLibraryId.en,
        blobSha256: validSha,
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-1',
      ).valueOrNull!;
      final esRefDifferentLib = AssetBlobRef.create(
        libraryId: StudyLibraryId.es,
        blobSha256: validSha,
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-1',
      ).valueOrNull!;

      expect(enRef.blobSha256, validSha);
      expect(enRef.ownerId, 'clip-1');
      expect(enRef, equals(enRefSame));
      expect(enRef.hashCode, equals(enRefSame.hashCode));
      expect(enRef, isNot(equals(esRefDifferentLib)));
    });

    test('rejects invalid SHA-256 and blank ownerId', () {
      expect(
        AssetBlobRef.create(
          libraryId: StudyLibraryId.en,
          blobSha256: 'abc123',
          ownerKind: AssetOwnerKind.media,
          ownerId: 'm1',
        ).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        AssetBlobRef.create(
          libraryId: StudyLibraryId.en,
          blobSha256: validSha.replaceFirst('a', 'g'),
          ownerKind: AssetOwnerKind.media,
          ownerId: 'm1',
        ).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        AssetBlobRef.create(
          libraryId: StudyLibraryId.en,
          blobSha256: validSha,
          ownerKind: AssetOwnerKind.media,
          ownerId: '   ',
        ).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
    });

    test('defines both frozen SmartDeleteMode variants', () {
      expect(
        SmartDeleteMode.values,
        equals(const <SmartDeleteMode>[
          SmartDeleteMode.keepLearningRecords,
          SmartDeleteMode.deleteWithRecords,
        ]),
      );
    });
  });

  group('MediaSourceScheme & MediaSourceHandle', () {
    test('freezes headers, compares keys case-insensitively and order-independently, and redacts headers and URI secrets', () {
      final mutableHeaders = <String, String>{
        'Authorization': 'Bearer super_secret_token',
        'Cookie': 'session=xyz_cookie',
        'User-Agent': 'EchoSpeak/1.0',
      };
      final handleA = MediaSourceHandle(
        uri: 'https://alice:hunter2@nas.example.com/ep1.mkv?token=query_secret_99&part=1',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: mutableHeaders,
        bookmarkRef: 'bm-1',
        sourceConnectionId: 'conn-1',
        sourceIdentity: 'etag-abc',
      );
      // Mutating the caller map must not affect the handle.
      mutableHeaders['Authorization'] = 'tampered';

      final handleB = MediaSourceHandle(
        uri: 'https://alice:hunter2@nas.example.com/ep1.mkv?token=query_secret_99&part=1',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: const <String, String>{
          'user-agent': 'EchoSpeak/1.0',
          'cookie': 'session=xyz_cookie',
          'authorization': 'Bearer super_secret_token',
        },
        bookmarkRef: 'bm-1',
        sourceConnectionId: 'conn-1',
        sourceIdentity: 'etag-abc',
      );

      expect(handleA.httpHeaders['Authorization'], 'Bearer super_secret_token');
      expect(
        () => handleA.httpHeaders['X-Test'] = '1',
        throwsUnsupportedError,
      );
      expect(handleA, equals(handleB));
      expect(handleA.hashCode, equals(handleB.hashCode));

      expect(
        handleA.copyWith(scheme: MediaSourceScheme.stream),
        isNot(equals(handleA)),
      );
      expect(
        handleA.copyWith(clearBookmarkRef: true).bookmarkRef,
        isNull,
      );
      expect(handleA.copyWith(clearBookmarkRef: true), isNot(equals(handleA)));
      expect(
        handleA.copyWith(clearSourceConnectionId: true).sourceConnectionId,
        isNull,
      );
      expect(
        handleA.copyWith(clearSourceConnectionId: true),
        isNot(equals(handleA)),
      );
      expect(
        handleA.copyWith(clearSourceIdentity: true).sourceIdentity,
        isNull,
      );
      expect(
        handleA.copyWith(clearSourceIdentity: true),
        isNot(equals(handleA)),
      );

      final rendered = handleA.toString();
      expect(rendered, isNot(contains('super_secret_token')));
      expect(rendered, isNot(contains('xyz_cookie')));
      expect(rendered, isNot(contains('hunter2')));
      expect(rendered, isNot(contains('query_secret_99')));
      expect(rendered, contains('[REDACTED]'));
      expect(rendered, contains('EchoSpeak/1.0'));
      expect(rendered, contains('part=1'));
    });

    test('rejects blank uri and parses source schemes', () {
      expect(
        MediaSourceHandle.create(
          uri: '   ',
          scheme: MediaSourceScheme.local,
        ).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        () => MediaSourceHandle(uri: '', scheme: MediaSourceScheme.local),
        throwsArgumentError,
      );
      expect(MediaSourceScheme.tryParse(' WEBDAV '), MediaSourceScheme.webdav);
      expect(MediaSourceScheme.tryParse('ftp'), isNull);
    });
  });

  group('AudioTrackConfig', () {
    test('enforces frozen delay/gain bounds and supports independent resets', () {
      expect(AudioTrackConfig.minDelayMs, -10000);
      expect(AudioTrackConfig.maxDelayMs, 10000);
      expect(AudioTrackConfig.delayStepMs, 50);
      expect(AudioTrackConfig.minGainDb, -20);
      expect(AudioTrackConfig.maxGainDb, 20);
      expect(AudioTrackConfig.gainStepDb, 1);

      final cfg = AudioTrackConfig.create(
        trackId: 'audio-2',
        delayMs: 10000,
        gainDb: -20,
        language: LanguageTag('ja'),
        title: 'Japanese Dub',
        isDefault: true,
      ).valueOrNull!;
      final minDelayCfg = AudioTrackConfig.create(
        trackId: 'audio-2',
        delayMs: -10000,
        gainDb: 20,
      ).valueOrNull!;

      expect(cfg.isDefaultAdjustments, isFalse);
      expect(cfg.resetDelay().delayMs, 0);
      expect(cfg.resetDelay().gainDb, -20);
      expect(cfg.resetGain().delayMs, 10000);
      expect(cfg.resetGain().gainDb, 0);
      expect(cfg.resetDelay().resetGain().isDefaultAdjustments, isTrue);
      expect(cfg.copyWith(clearLanguage: true).language, isNull);
      expect(cfg.copyWith(clearTitle: true).title, isNull);
      expect(minDelayCfg.delayMs, -10000);
      expect(minDelayCfg.gainDb, 20);

      expect(AudioTrackConfig.clampDelayMs(15000), 10000);
      expect(AudioTrackConfig.clampDelayMs(-15000), -10000);
      expect(AudioTrackConfig.clampGainDb(25), 20);
      expect(AudioTrackConfig.clampGainDb(-25), -20);
      expect(AudioTrackConfig.snapDelayMs(126), 150);
      expect(AudioTrackConfig.snapDelayMs(-126), -150);
      expect(AudioTrackConfig.snapDelayMs(10025), 10000);

      expect(
        AudioTrackConfig.create(trackId: ' ', delayMs: 0, gainDb: 0)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        () => AudioTrackConfig(trackId: ' ', delayMs: 0, gainDb: 0),
        throwsArgumentError,
      );
      expect(
        () => cfg.copyWith(delayMs: 10001),
        throwsRangeError,
      );
      expect(
        () => cfg.copyWith(gainDb: -21),
        throwsRangeError,
      );
      expect(
        AudioTrackConfig.create(trackId: 't1', delayMs: 10001, gainDb: 0)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        AudioTrackConfig.create(trackId: 't1', delayMs: -10001, gainDb: 0)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        AudioTrackConfig.create(trackId: 't1', delayMs: 0, gainDb: 21)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        AudioTrackConfig.create(trackId: 't1', delayMs: 0, gainDb: -21)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
    });

    test('compares AudioTrackConfig instances by value', () {
      final a = AudioTrackConfig(
        trackId: '1',
        delayMs: 500,
        gainDb: 2,
        language: LanguageTag('en'),
        title: 'English',
      );
      final b = AudioTrackConfig(
        trackId: '1',
        delayMs: 500,
        gainDb: 2,
        language: LanguageTag('en'),
        title: 'English',
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.copyWith(gainDb: 3), isNot(equals(a)));
    });
  });

  group('SkipIntroOutroConfig', () {
    test('calculates outro start across episode lengths and guards boundaries', () {
      expect(SkipIntroOutroConfig.disabled.isEnabled, isFalse);
      expect(SkipIntroOutroConfig.disabled.outroStartMsFor(2700000), isNull);

      final cfg = SkipIntroOutroConfig.create(
        introDurationMs: 90000,
        outroDurationMs: 120000,
      ).valueOrNull!;
      final same = SkipIntroOutroConfig(
        introDurationMs: 90000,
        outroDurationMs: 120000,
      );
      expect(cfg.isEnabled, isTrue);
      // 45m episode -> 43:00; 50m episode -> 48:00 (D42).
      expect(cfg.outroStartMsFor(2700000), 2580000);
      expect(cfg.outroStartMsFor(3000000), 2880000);
      // Shorter than or equal to outro duration -> disabled safely.
      expect(cfg.outroStartMsFor(120000), isNull);
      expect(cfg.outroStartMsFor(60000), isNull);
      expect(cfg.outroStartMsFor(0), isNull);

      expect(cfg, equals(same));
      expect(cfg.hashCode, equals(same.hashCode));
      expect(cfg.copyWith(introDurationMs: 0).hasIntroSkip, isFalse);
      expect(cfg.copyWith(outroDurationMs: 0), isNot(equals(cfg)));

      expect(
        () => SkipIntroOutroConfig(introDurationMs: -1, outroDurationMs: 0),
        throwsRangeError,
      );
      expect(
        () => cfg.copyWith(outroDurationMs: -5),
        throwsRangeError,
      );
      expect(
        SkipIntroOutroConfig.create(introDurationMs: -1, outroDurationMs: 0)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        SkipIntroOutroConfig.create(introDurationMs: 0, outroDurationMs: -1)
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
    });
  });

  group('Port placeholder convention', () {
    test('requirePortOverride throws explicit UnboundPortError with context', () {
      expect(
        () => requirePortOverride(
          'PlaybackTransportPort',
          moduleName: 'engine_playback',
        ),
        throwsA(
          isA<UnboundPortError>()
              .having((e) => e, 'is StateError', isA<StateError>())
              .having((e) => e.portName, 'portName', 'PlaybackTransportPort')
              .having((e) => e.moduleName, 'moduleName', 'engine_playback')
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('PlaybackTransportPort'),
                  contains('engine_playback'),
                  contains('apps/echo_app'),
                ),
              ),
        ),
      );

      expect(
        () => requirePortOverride('LibraryPort'),
        throwsA(
          isA<UnboundPortError>()
              .having((e) => e.moduleName, 'moduleName', isNull)
              .having((e) => e.message, 'message', contains('LibraryPort')),
        ),
      );
    });
  });
}
