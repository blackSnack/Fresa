import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('DriftSecretStore & ServiceProviderStore', () {
    late EchoDatabase db;
    late ServiceProviderStore store;

    setUp(() {
      db = EchoDatabase.inMemory();
      store = ServiceProviderStore(db: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('encrypts secrets at rest in service_secrets and round-trips cleanly', () async {
      final put = await store.secretStore.putSecret(plaintext: 'sk-live-secret-999');
      expect(put.isOk, isTrue);
      final ref = put.valueOrNull!;

      final rawRows = await db.select(db.serviceSecrets).get();
      expect(rawRows.length, 1);
      final rawText = String.fromCharCodes(rawRows.first.ciphertextBlob);
      expect(rawText, isNot(contains('sk-live-secret-999')));

      final read = await store.secretStore.getSecret(ref);
      expect(read.valueOrNull, 'sk-live-secret-999');

      await store.secretStore.deleteSecret(ref);
      expect((await store.secretStore.getSecret(ref)).valueOrNull, isNull);
    });

    test('seeds built-in providers and transactionally migrates legacy gateway & TMDB key', () async {
      await db.setSetting(
        ServiceProviderStore.legacyGatewayUrlKey,
        jsonEncode('https://gateway.example.com'),
      );
      await db.setSetting(
        ServiceProviderStore.legacyCoverTmdbKey,
        jsonEncode('tmdb-plaintext-token-42'),
      );
      await db.setSetting(
        ServiceProviderStore.legacyCoverProviderKey,
        jsonEncode('tmdb'),
      );

      final mig1 = await store.ensureSeededAndMigrated();
      expect(mig1.isOk, isTrue);

      // Idempotent second run does not duplicate or error.
      final mig2 = await store.ensureSeededAndMigrated();
      expect(mig2.isOk, isTrue);

      final subProviders =
          (await store.listByDomain(ServiceDomains.subtitleSearch)).valueOrNull!;
      expect(
        subProviders.any(
          (p) =>
              p.typeId == ProviderTypeIds.echoHttpSubtitle &&
              p.enabled &&
              p.baseUrl == 'https://gateway.example.com',
        ),
        isTrue,
      );
      // Keyless sources stay disabled until explicit first-use consent.
      final osv3 = subProviders.firstWhere(
        (p) => p.typeId == ProviderTypeIds.openSubtitlesPublic,
      );
      expect(osv3.enabled, isFalse);

      final transProviders =
          (await store.listByDomain(ServiceDomains.subtitleTranslation)).valueOrNull!;
      expect(
        transProviders.any(
          (p) =>
              p.typeId == ProviderTypeIds.echoHttpTranslate &&
              p.enabled &&
              p.baseUrl == 'https://gateway.example.com',
        ),
        isTrue,
      );

      // TMDB key encrypted and plaintext legacy setting wiped.
      final coverProviders =
          (await store.listByDomain(ServiceDomains.coverScraper)).valueOrNull!;
      final tmdb = coverProviders.firstWhere((p) => p.typeId == ProviderTypeIds.tmdbCover);
      expect(tmdb.enabled, isTrue);
      expect(tmdb.hasCredential, isTrue);
      expect(
        (await store.readSecretForInstance(tmdb)).valueOrNull,
        'tmdb-plaintext-token-42',
      );
      expect(
        await db.getSetting(ServiceProviderStore.legacyCoverTmdbKey),
        isNull,
      );
      expect(
        await db.getSetting(ServiceProviderStore.legacyCoverProviderKey),
        isNull,
      );
      expect(
        await db.getSetting(ServiceProviderStore.legacyGatewayUrlKey),
        isNull,
      );
    });

    test('supports CRUD of multiple custom instances with optional secret & consent', () async {
      await store.ensureSeededAndMigrated();

      final customNoKey = await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'custom-1',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: '自建无鉴权',
          enabled: true,
          priority: 1,
          config: <String, Object?>{'baseUrl': 'https://sub1.example.com'},
        ),
        secretPlaintext: '',
      );
      expect(customNoKey.isOk, isTrue);
      expect(customNoKey.valueOrNull!.hasCredential, isFalse);

      final customWithKey = await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'custom-2',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: '自建带 Key',
          enabled: true,
          priority: 2,
          config: <String, Object?>{'baseUrl': 'https://sub2.example.com'},
        ),
        secretPlaintext: 'bearer-xyz',
      );
      expect(customWithKey.isOk, isTrue);
      expect(customWithKey.valueOrNull!.hasCredential, isTrue);
      expect(
        (await store.readSecretForInstance(customWithKey.valueOrNull!)).valueOrNull,
        'bearer-xyz',
      );

      // Grant keyless consent enables OpenSubtitles public source.
      expect(await store.hasKeylessSubtitleConsent(), isFalse);
      await store.grantKeylessSubtitleConsent();
      expect(await store.hasKeylessSubtitleConsent(), isTrue);
      final osv3 = (await store.getById('builtin_sub_osv3')).valueOrNull!;
      expect(osv3.enabled, isTrue);

      // Deleting custom instance removes its secret too.
      final oldRef = customWithKey.valueOrNull!.credentialRef!;
      await store.deleteInstance('custom-2');
      expect((await store.getById('custom-2')).valueOrNull, isNull);
      expect((await store.secretStore.getSecret(oldRef)).valueOrNull, isNull);
    });

    test('migrates legacy Assrt label and disables unconfigured official providers', () async {
      await store.ensureSeededAndMigrated();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.serviceProviderInstances)
            ..where((t) => t.instanceId.equals('official_sub_assrt')))
          .write(
        ServiceProviderInstancesCompanion(
          displayName: const Value('Assrt 伪射手'),
          enabled: const Value(true),
          credentialRef: const Value(null),
          updatedAt: Value(now),
        ),
      );

      await store.ensureSeededAndMigrated();
      final assrt = (await store.getById('official_sub_assrt')).valueOrNull!;
      expect(assrt.displayName, 'Assrt（射手字幕）');
      expect(assrt.enabled, isFalse);
    });

    test('ProviderQuotaTracker decrements, applies server overrides, and auto-resets after resetAtMs', () async {
      await store.ensureSeededAndMigrated();
      final tracker = ProviderQuotaTracker(db: db);
      final subdl = (await store.getById('official_sub_subdl')).valueOrNull!;
      final osOfficial =
          (await store.getById('official_sub_opensubtitles')).valueOrNull!;
      final assrt = (await store.getById('official_sub_assrt')).valueOrNull!;
      final day1 = DateTime.utc(2026, 12, 21, 10);
      final day2 = DateTime.utc(2026, 12, 22, 0, 1);

      final initSubdl = await tracker.loadSnapshot(subdl, now: day1);
      expect(initSubdl!.dailyLimit, 50);
      expect(initSubdl.remaining, 50);

      final afterOne = await tracker.recordDownload(subdl, now: day1);
      expect(afterOne!.remaining, 49);

      // Next UTC day auto-resets cleanly.
      final afterReset = await tracker.loadSnapshot(subdl, now: day2);
      expect(afterReset!.remaining, 50);

      // Server remaining/reset override wins for OpenSubtitles official API.
      final customReset = DateTime.utc(2026, 12, 21, 20).millisecondsSinceEpoch;
      final afterOs = await tracker.recordDownload(
        osOfficial,
        serverRemaining: 3,
        serverResetAtMs: customReset,
        now: day1,
      );
      expect(afterOs!.dailyLimit, 5);
      expect(afterOs.remaining, 3);
      expect(afterOs.resetAtMs, customReset);

      final assrtSnap = await tracker.loadSnapshot(assrt, now: day1);
      expect(assrtSnap!.hasDailyDownloadLimit, isFalse);
      expect(assrtSnap.rateLimitLabel, '20 次/分钟');
    });
  });
}
