import 'dart:io';

import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/remote_media_source_resolver.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Minimal valid ISO BMFF `ftyp` header so [AudioContainerValidator] accepts
/// synthetic extracted M4A clips without requiring native media codecs.
Uint8List _fakeValidM4aBytes() {
  final out = Uint8List(64);
  // Box size = 20, type = 'ftyp', brand = 'M4A '
  out[3] = 20;
  out[4] = 0x66; // f
  out[5] = 0x74; // t
  out[6] = 0x79; // y
  out[7] = 0x70; // p
  out[8] = 0x4D; // M
  out[9] = 0x34; // 4
  out[10] = 0x41; // A
  out[11] = 0x20; // ' '
  return out;
}

final class _RecordingMetadataProbe implements MediaMetadataProbe {
  final List<String> probedUris = <String>[];

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    CancelToken? cancelToken,
  }) async {
    probedUris.add(sourceUri);
    return Ok<MediaMetadata, EchoError>(
      MediaMetadata(
        durationMs: 42000,
        firstFrameJpeg: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const securityBookmarkChannel =
      MethodChannel('app.echospeak/security_bookmark');
  const photoPickerChannel = MethodChannel('app.echospeak/photo_picker');
  const mediaExtractorChannel =
      MethodChannel('app.echospeak/media_extractor');

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_local_ref_matrix_');
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(securityBookmarkChannel, null);
    messenger.setMockMethodCallHandler(photoPickerChannel, null);
    messenger.setMockMethodCallHandler(mediaExtractorChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('6-consumer managed local-reference contract matrix (#261, #308)', () {
    for (final schemeKind in const <String>['phasset', 'local-bookmark']) {
      test(
        '$schemeKind routes cleanly through import, exists(checkOnly), probe, playback(acquireAccess), audio extraction, and clipper with deterministic release cleanup',
        () async {
          final isPhotoAsset = schemeKind == 'phasset';
          final concreteSourceFile = File(
            '${tempDir.path}${Platform.pathSeparator}lesson_$schemeKind.mov',
          )..writeAsBytesSync(<int>[1, 2, 3, 4, 5, 6, 7, 8]);

          var tempExportCounter = 0;
          final createdTempExports = <File>[];
          final photoResolveCalls = <Map<Object?, Object?>>[];
          final photoProbeCalls = <Map<Object?, Object?>>[];
          final bookmarkCreateCalls = <String>[];
          final bookmarkResolveCalls = <String>[];
          final bookmarkStopCalls = <String>[];
          final extractorCalls = <MethodCall>[];

          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

          messenger.setMockMethodCallHandler(securityBookmarkChannel,
              (call) async {
            final args = call.arguments as Map<Object?, Object?>?;
            switch (call.method) {
              case 'createBookmark':
                final path = args?['path'] as String? ?? '';
                bookmarkCreateCalls.add(path);
                return 'BASE64_BOOKMARK_TOKEN_308';
              case 'resolveBookmark':
                final token = args?['bookmarkBase64'] as String? ?? '';
                bookmarkResolveCalls.add(token);
                return <String, Object?>{
                  'status': 'resolved',
                  'path': concreteSourceFile.path,
                };
              case 'stopAccessing':
                final path = args?['path'] as String? ?? '';
                bookmarkStopCalls.add(path);
                return null;
            }
            return null;
          });

          messenger.setMockMethodCallHandler(photoPickerChannel, (call) async {
            final args =
                (call.arguments as Map<Object?, Object?>?) ?? const {};
            if (call.method == 'probeAssetMetadata') {
              photoProbeCalls.add(args);
              final ref = args['ref'] as String? ?? '';
              if (MediaSourceHandle.isPhotoAssetReference(ref)) {
                return <String, Object?>{
                  'status': 'ok',
                  'durationMs': 42000,
                  'thumbnailBytes': Uint8List.fromList(
                    <int>[0xFF, 0xD8, 0xFF, 0xD9],
                  ),
                };
              }
              // For non-phasset local paths (e.g. MKV), exercise fallback to
              // the injected Dart/libmpv MediaMetadataProbe.
              expect(
                MediaSourceHandle.isManagedLocalReference(ref),
                isFalse,
                reason:
                    'Native local-file probe must receive resolved concrete path',
              );
              return <String, Object?>{'status': 'unsupported'};
            }
            expect(call.method, 'resolveAsset');
            photoResolveCalls.add(args);
            if (args['checkOnly'] == true) {
              return <String, Object?>{
                'status': 'resolved',
                'path': 'ASSET-308/L0/001',
              };
            }
            tempExportCounter++;
            final tempExport = File(
              '${tempDir.path}${Platform.pathSeparator}ph_export_$tempExportCounter.mov',
            )..writeAsBytesSync(<int>[9, 8, 7, 6]);
            createdTempExports.add(tempExport);
            return <String, Object?>{
              'status': 'resolved',
              'path': tempExport.path,
              'temporary': true,
            };
          });

          messenger.setMockMethodCallHandler(mediaExtractorChannel,
              (call) async {
            extractorCalls.add(call);
            final args = call.arguments as Map<Object?, Object?>;
            final sourcePath = args['sourcePath'] as String;
            // Native extractor MUST NEVER receive an unresolved opaque scheme.
            expect(
              MediaSourceHandle.isManagedLocalReference(sourcePath),
              isFalse,
              reason:
                  'Native ${call.method} received unresolved managed ref: $sourcePath',
            );
            expect(File(sourcePath).existsSync(), isTrue);

            if (call.method == 'extractClipToM4a') {
              final outPath = args['outputPath'] as String;
              File(outPath)
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(_fakeValidM4aBytes(), flush: true);
              return <String, Object?>{
                'outputPath': outPath,
                'durationMs': 3000,
                'peakLimited': false,
              };
            }
            if (call.method == 'extractPcm16ToFile') {
              final outPath = args['outputPath'] as String;
              File(outPath)
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(Uint8List(3200), flush: true);
              return <String, Object?>{
                'outputPath': outPath,
                'sampleRate': 16000,
                'byteLength': 3200,
                'peakLimited': false,
              };
            }
            return null;
          });

          final bookmarkService = PlatformSecurityBookmarkService(
            channel: securityBookmarkChannel,
            photoChannel: photoPickerChannel,
            isIosOverride: true,
          );
          final storageBundle =
              SqliteStorageBundle.inMemory(rootDir: tempDir);
          addTearDown(storageBundle.closeAll);

          // -----------------------------------------------------------------
          // Consumer 1: import
          // -----------------------------------------------------------------
          final importInputPath = isPhotoAsset
              ? '${MediaSourceHandle.photoAssetSchemePrefix}ASSET-308%2FL0%2F001/Lesson.mov'
              : concreteSourceFile.path;
          final importAdapter = storageBundle.importDataFor(
            StudyLibraryId.en,
            bookmarkService: bookmarkService,
          );
          final importRes = await importAdapter.importSingleMedia(
            filePath: importInputPath,
            mediaType: 'video',
          );
          expect(importRes.isOk, isTrue, reason: '${importRes.errorOrNull}');
          final mediaId = importRes.valueOrNull!;
          final storedItem = (await storageBundle.mediaLibrary
                  .getMediaItem(StudyLibraryId.en, mediaId))
              .valueOrNull!;
          final storedRef = storedItem.sourceUri;
          expect(MediaSourceHandle.isManagedLocalReference(storedRef), isTrue);
          if (isPhotoAsset) {
            expect(MediaSourceHandle.isPhotoAssetReference(storedRef), isTrue);
            expect(storedRef, importInputPath);
            expect(bookmarkCreateCalls, isEmpty);
          } else {
            expect(
              storedRef.startsWith(MediaSourceHandle.localBookmarkSchemePrefix),
              isTrue,
            );
            expect(bookmarkCreateCalls, <String>[concreteSourceFile.path]);
          }

          // Duplicate import is rejected for both managed local-ref schemes.
          final dupRes = await importAdapter.importSingleMedia(
            filePath: importInputPath,
            mediaType: 'video',
          );
          expect(dupRes.errorOrNull?.code, EchoErrorCode.duplicatePath);

          // -----------------------------------------------------------------
          // Consumer 2: exists (checkOnly: true for phasset://, clean stop for bookmark)
          // -----------------------------------------------------------------
          final existsRes = await bookmarkService.exists(storedRef);
          expect(existsRes.valueOrNull, isTrue);
          if (isPhotoAsset) {
            expect(photoResolveCalls.last['checkOnly'], isTrue);
            expect(createdTempExports, isEmpty);
          } else {
            expect(bookmarkService.activeAccessCount, 0);
            expect(bookmarkStopCalls, isNotEmpty);
          }

          // Composition-root sourceExistsCheckProvider routes via exists().
          final existsContainer = ProviderContainer(
            overrides: buildRootProviderOverrides(
              storageBundle: storageBundle,
              initialActiveLibraryId: StudyLibraryId.en,
              securityBookmarkService: bookmarkService,
              dictionaryAdaptersByLanguage: const <StudyLibraryId, DictionaryPort>{},
            ),
          );
          addTearDown(existsContainer.dispose);
          final existsCheck = existsContainer.read(sourceExistsCheckProvider)!;
          expect(await existsCheck('local', storedRef), isTrue);
          if (isPhotoAsset) {
            expect(photoResolveCalls.last['checkOnly'], isTrue);
            expect(createdTempExports, isEmpty);
          } else {
            expect(bookmarkService.activeAccessCount, 0);
          }

          // -----------------------------------------------------------------
          // Consumer 3: probe (metadata backfill via resolvePlayableMediaSource)
          // -----------------------------------------------------------------
          final probe = _RecordingMetadataProbe();
          final libraryEntry = LibraryEntry(
            id: storedItem.id,
            title: storedItem.title,
            mediaType: storedItem.mediaType,
            sourceScheme: storedItem.sourceScheme.dbValue,
            sourceLabel: '本地',
            sourceUri: storedItem.sourceUri,
            durationMs: 0,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.available,
            isContainer: false,
            updatedAt: storedItem.updatedAt,
          );
          final backfilled = await backfillSplitDbLibraryEntryMetadata(
            libraryId: StudyLibraryId.en,
            mediaLibrary: storageBundle.mediaLibrary,
            containerAndGroup: storageBundle.containerAndGroup,
            assetLedger: storageBundle.assetLedger,
            serviceProviderStore: storageBundle.serviceProviderStore,
            probe: probe,
            entry: libraryEntry,
            bookmarkService: bookmarkService,
            scraper: CoverScraperService(
              httpClient: MockClient((_) async => http.Response('', 404)),
            ),
            scraperSettings: const CoverScraperSettings(
              enabled: false,
              autoScrapeOnImport: false,
            ),
            contentRegistry: ServiceProviderRegistry(),
          );
          expect(backfilled, isTrue);
          expect(photoProbeCalls, hasLength(1));
          if (isPhotoAsset) {
            // On iOS (#334), phasset:// backfill probes natively via PhotoKit
            // without calling resolveAsset, creating temp exports, or spawning
            // libmpv.
            expect(probe.probedUris, isEmpty);
            expect(createdTempExports, isEmpty);
          } else {
            expect(probe.probedUris, hasLength(1));
            expect(
              MediaSourceHandle.isManagedLocalReference(
                probe.probedUris.single,
              ),
              isFalse,
            );
          }
          final updatedItem = (await storageBundle.mediaLibrary
                  .getMediaItem(StudyLibraryId.en, mediaId))
              .valueOrNull!;
          expect(updatedItem.durationMs, 42000);
          expect(updatedItem.coverBlobHash, isNotNull);
          expect(bookmarkService.activeAccessCount, 0);
          for (final tmp in createdTempExports) {
            expect(tmp.existsSync(), isFalse);
          }

          // -----------------------------------------------------------------
          // Consumer 4: playback (acquireAccess + deterministic release)
          // -----------------------------------------------------------------
          final playableRes = await resolvePlayableMediaSource(
            scheme: MediaSourceScheme.local,
            sourceUri: storedRef,
            title: storedItem.title,
            bookmarkService: bookmarkService,
          );
          expect(playableRes.isOk, isTrue, reason: '${playableRes.errorOrNull}');
          final playable = playableRes.valueOrNull!;
          expect(playable.bookmarkHandle, isNotNull);
          expect(MediaSourceHandle.isManagedLocalReference(playable.uri), isFalse);
          expect(File(playable.uri).existsSync(), isTrue);
          if (!isPhotoAsset) {
            expect(bookmarkService.activeAccessCount, 1);
          }
          await playable.release();
          await playable.release(); // idempotent release
          expect(bookmarkService.activeAccessCount, 0);
          for (final tmp in createdTempExports) {
            expect(tmp.existsSync(), isFalse);
          }

          // -----------------------------------------------------------------
          // Consumer 5: audio extraction (PCM16 + speech envelope)
          // -----------------------------------------------------------------
          final audioExtractor = PlatformAudioExtractor(
            channel: mediaExtractorChannel,
            tempDirectory: Directory('${tempDir.path}${Platform.pathSeparator}tmp'),
            bookmarkService: bookmarkService,
            isSupportedPlatformOverride: true,
          );
          final pcmRes = await audioExtractor.port.extractPcm16(
            PcmExtractionRequest(
              source: MediaSourceHandle(
                uri: storedRef,
                scheme: MediaSourceScheme.local,
                bookmarkRef: storedRef,
              ),
              outputPath:
                  '${tempDir.path}${Platform.pathSeparator}pcm_$schemeKind.raw',
            ),
          );
          expect(pcmRes.isOk, isTrue, reason: '${pcmRes.errorOrNull}');
          expect(extractorCalls.last.method, 'extractPcm16ToFile');
          expect(bookmarkService.activeAccessCount, 0);
          for (final tmp in createdTempExports) {
            expect(tmp.existsSync(), isFalse);
          }

          final envelopeExtractor = PlatformAudioEnvelopeExtractor(
            channel: mediaExtractorChannel,
            bookmarkService: bookmarkService,
            cacheDirectory:
                Directory('${tempDir.path}${Platform.pathSeparator}env_cache'),
            vadRunner: ({required pcmPath, required frameMs, cancelToken}) async {
              expect(File(pcmPath).existsSync(), isTrue);
              return AudioSpeechEnvelope.fromSpeechSpans(
                const <AudioSpeechSpan>[
                  AudioSpeechSpan(startMs: 500, endMs: 1500),
                ],
                durationMs: 5000,
                frameMs: 20,
                isNeuralVad: true,
              );
            },
          );
          final envRes = await envelopeExtractor.extractSpeechEnvelope(
            sourceUri: storedRef,
          );
          expect(envRes.isOk, isTrue, reason: '${envRes.errorOrNull}');
          expect(bookmarkService.activeAccessCount, 0);
          for (final tmp in createdTempExports) {
            expect(tmp.existsSync(), isFalse);
          }

          // -----------------------------------------------------------------
          // Consumer 6: clipper (ClipUseCase -> AudioExtractionPort -> atomic DB)
          // -----------------------------------------------------------------
          final clipUseCase = ClipUseCase(
            audioExtractionPort: audioExtractor.port,
            learningRecords: storageBundle.learningRecords,
          );
          final clipRes = await clipUseCase.createClip(
            CreateClipCommand(
              libraryId: StudyLibraryId.en,
              mediaId: mediaId,
              source: MediaSourceHandle(
                uri: storedRef,
                scheme: MediaSourceScheme.local,
                bookmarkRef: storedRef,
              ),
              title: 'Managed Ref Clip ($schemeKind)',
              startMs: 1000,
              endMs: 4000,
              transcriptText: 'Managed local reference clip works cleanly.',
            ),
          );
          expect(clipRes.isOk, isTrue, reason: '${clipRes.errorOrNull}');
          expect(extractorCalls.last.method, 'extractClipToM4a');
          final clips = (await storageBundle.learningRecords
                  .listClips(StudyLibraryId.en, mediaId: mediaId))
              .valueOrNull!;
          expect(clips, hasLength(1));
          expect(bookmarkService.activeAccessCount, 0);
          for (final tmp in createdTempExports) {
            expect(tmp.existsSync(), isFalse);
          }
        },
      );
    }

    test(
      'phasset:// resolvePath safety deletes unowned temporary export and surfaces permission/moved errors; local-bookmark:// ref-counts concurrent leases',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final unownedTemp = File(
          '${tempDir.path}${Platform.pathSeparator}unowned_edit.mov',
        )..writeAsBytesSync(<int>[1, 2, 3]);
        final stableFile = File(
          '${tempDir.path}${Platform.pathSeparator}stable_bookmark.mp4',
        )..writeAsBytesSync(<int>[4, 5, 6]);
        var stopCalls = 0;

        messenger.setMockMethodCallHandler(photoPickerChannel, (call) async {
          final ref = (call.arguments as Map<Object?, Object?>)['ref'] as String;
          if (ref.contains('DENIED')) {
            return const <String, Object?>{'status': 'permissionDenied'};
          }
          if (ref.contains('MOVED')) {
            return const <String, Object?>{'status': 'fileMoved'};
          }
          return <String, Object?>{
            'status': 'resolved',
            'path': unownedTemp.path,
            'temporary': true,
          };
        });
        messenger.setMockMethodCallHandler(securityBookmarkChannel,
            (call) async {
          if (call.method == 'resolveBookmark') {
            return <String, Object?>{
              'status': 'staleRefreshed',
              'path': stableFile.path,
              'refreshedBookmark': 'REFRESHED_TOKEN_308',
            };
          }
          if (call.method == 'stopAccessing') {
            stopCalls++;
          }
          return null;
        });

        final service = PlatformSecurityBookmarkService(
          channel: securityBookmarkChannel,
          photoChannel: photoPickerChannel,
          isIosOverride: true,
        );

        // 1. resolvePath on temporary phasset:// export must delete file & Err.
        final tempResolveRes = await service.resolvePath(
          '${MediaSourceHandle.photoAssetSchemePrefix}TEMP%2FL0%2F001/Edit.mov',
        );
        expect(tempResolveRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
        expect(unownedTemp.existsSync(), isFalse);

        // 2. permissionDenied & fileMoved map explicitly.
        expect(
          (await service.resolvePath(
            '${MediaSourceHandle.photoAssetSchemePrefix}DENIED%2FL0%2F001/A.mov',
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.permissionDenied,
        );
        expect(
          (await service.resolvePath(
            '${MediaSourceHandle.photoAssetSchemePrefix}MOVED%2FL0%2F001/B.mov',
          ))
              .errorOrNull
              ?.code,
          EchoErrorCode.fileMoved,
        );

        // 3. local-bookmark:// ref-counts concurrent acquireAccess leases and
        //    surfaces staleRefreshed token cleanly.
        const bookmarkRef = '${MediaSourceHandle.localBookmarkSchemePrefix}OLD_TOK';
        final lease1 = (await service.acquireAccess(bookmarkRef)).valueOrNull!;
        final lease2 = (await service.acquireAccess(bookmarkRef)).valueOrNull!;
        expect(lease1.status, BookmarkResolveStatus.staleRefreshed);
        expect(
          lease1.refreshedBookmark,
          '${MediaSourceHandle.localBookmarkSchemePrefix}REFRESHED_TOKEN_308',
        );
        expect(service.activeAccessCount, 2);
        await lease1.release();
        expect(service.activeAccessCount, 1);
        expect(stopCalls, 0);
        await lease2.release();
        expect(service.activeAccessCount, 0);
        expect(stopCalls, 1);
      },
    );
  });
}
