import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  testWidgets(
      'ProfileTabView opens TaskCenterView, groups by registered language packs (including synthetic fr), switches tabs, and supports start/pause/resume/retry/cancel',
      (tester) async {
    final gateEn = Completer<void>();
    final gateEs = Completer<void>();
    final gateFr = Completer<void>();
    var failRetryOnce = true;

    final registry =
        LanguagePackRegistry.defaults().withPack(syntheticFrenchPack);
    final settingsPort = FakeSettingsPort(registry: registry);

    final manager = BackgroundTaskManager(
      mediaLibrary: _StubMediaLibraryPort(),
      learningRecords: _StubLearningRecordPort(),
      maxConcurrentTasks: 4,
    );
    addTearDown(manager.dispose);

    // 1. Active English task (autoStart=true, pauses/resumes/cancels).
    final enHandle = manager.submit(
      taskId: 'en-active',
      taskType: 'subtitle_import',
      title: '英语字幕导入',
      binding: const BackgroundTaskBinding(
        libraryId: StudyLibraryId.en,
        mediaId: 'm-en',
        sourceIdentity: MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/en.mp4',
        ),
      ),
      work: (ctx) async {
        ctx.reportProgress(
          const TaskProgress(completed: 1, total: 2, message: '处理中'),
        );
        await gateEn.future;
        await ctx.checkpoint();
        if (ctx.cancelToken.isCancelled) {
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '已取消'),
          );
        }
        return const Ok<void, EchoError>(null);
      },
    );

    // 2. Queued Spanish task (autoStart=false -> user taps 开始).
    final esHandle = manager.submit(
      taskId: 'es-queued',
      taskType: 'metadata_backfill',
      title: '西语元数据补全',
      autoStart: false,
      binding: const BackgroundTaskBinding(
        libraryId: StudyLibraryId.es,
        mediaId: 'm-es',
        sourceIdentity: MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/es.mp4',
        ),
      ),
      work: (ctx) async {
        await gateEs.future;
        return const Ok<void, EchoError>(null);
      },
    );

    // 3. Synthetic 6th language pack (fr) task proves zero hardcoded 5-language map.
    final frHandle = manager.submit(
      taskId: 'fr-queued',
      taskType: 'subtitle_import',
      title: '法语字幕导入',
      autoStart: false,
      binding: BackgroundTaskBinding(
        libraryId: StudyLibraryId('fr'),
        mediaId: 'm-fr',
        sourceIdentity: const MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/fr.mp4',
        ),
      ),
      work: (ctx) async {
        await gateFr.future;
        return const Ok<void, EchoError>(null);
      },
    );

    // 4. Failed task in finished tab -> user taps 重试.
    final retryHandle = manager.submit(
      taskId: 'ja-retry',
      taskType: 'generic',
      title: '日语任务重试',
      binding: const BackgroundTaskBinding(
        libraryId: StudyLibraryId.ja,
        mediaId: 'm-ja',
        sourceIdentity: MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/ja.mp4',
        ),
      ),
      work: (ctx) async {
        if (failRetryOnce) {
          failRetryOnce = false;
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.networkError, message: '网络中断'),
          );
        }
        return const Ok<void, EchoError>(null);
      },
    );
    await retryHandle.result;

    // 5. Stale D24 task in finished tab -> shows 结果已过期 and NO retry button.
    final staleHandle = manager.submit(
      taskId: 'en-stale',
      taskType: 'subtitle_import',
      title: '已失效的迟到任务',
      binding: const BackgroundTaskBinding(
        libraryId: StudyLibraryId.en,
        mediaId: 'm-deleted',
        sourceIdentity: MediaSourceIdentity(
          scheme: MediaSourceScheme.local,
          uri: '/media/deleted.mp4',
        ),
      ),
      work: (ctx) async => const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message: '结果已过期：目标媒体已移除',
        ),
      ),
    );
    await staleHandle.result;

    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...buildBaseSettingsOverrides(
            settingsPort: settingsPort,
            registry: registry,
          ),
          backgroundTaskCenterProvider.overrideWithValue(manager),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: const Scaffold(body: ProfileTabView()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('profile_open_task_center_btn')),
    );
    await tester.pumpAndSettle();

    expect(find.text('任务中心'), findsOneWidget);
    expect(find.text('英语'), findsOneWidget);
    expect(find.text('西班牙语'), findsOneWidget);
    expect(find.text('法语'), findsOneWidget);
    expect(find.text('英语字幕导入'), findsOneWidget);
    expect(find.text('西语元数据补全'), findsOneWidget);
    expect(find.text('法语字幕导入'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('task_pause_en-active')));
    await tester.pumpAndSettle();
    expect(manager.snapshotOf('en-active')?.status, BackgroundTaskStatus.paused);
    expect(
      find.byKey(const ValueKey<String>('task_resume_en-active')),
      findsOneWidget,
    );

    await tester
        .tap(find.byKey(const ValueKey<String>('task_resume_en-active')));
    await tester.pumpAndSettle();
    expect(
      manager.snapshotOf('en-active')?.status,
      BackgroundTaskStatus.running,
    );

    await tester.tap(find.byKey(const ValueKey<String>('task_start_es-queued')));
    await tester.pumpAndSettle();
    expect(
      manager.snapshotOf('es-queued')?.status,
      BackgroundTaskStatus.running,
    );

    await tester.tap(find.byKey(const ValueKey<String>('task_start_fr-queued')));
    await tester.pumpAndSettle();
    expect(
      manager.snapshotOf('fr-queued')?.status,
      BackgroundTaskStatus.running,
    );

    await tester
        .tap(find.byKey(const ValueKey<String>('task_cancel_en-active')));
    await tester.pumpAndSettle();
    expect(
      manager.snapshotOf('en-active')?.status,
      BackgroundTaskStatus.cancelled,
    );
    gateEn.complete();
    await enHandle.result;

    await tester
        .tap(find.byKey(const ValueKey<String>('task_center_tab_finished')));
    await tester.pumpAndSettle();
    expect(find.text('已失效的迟到任务'), findsOneWidget);
    expect(find.text('结果已过期'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('task_retry_en-stale')),
      findsNothing,
    );
    expect(find.text('日语任务重试'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('task_retry_ja-retry')));
    await tester.pumpAndSettle();
    expect(
      manager.snapshotOf('ja-retry')?.status,
      BackgroundTaskStatus.completed,
    );

    gateEs.complete();
    gateFr.complete();
    await esHandle.result;
    await frHandle.result;
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey<String>('task_center_back_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('profile_open_task_center_btn')),
      findsOneWidget,
    );
  });

  test('TaskCenterUseCase falls back to raw library code when pack unregistered',
      () {
    final manager = BackgroundTaskManager(
      mediaLibrary: _StubMediaLibraryPort(),
      learningRecords: _StubLearningRecordPort(),
      maxConcurrentTasks: 1,
    );
    addTearDown(manager.dispose);

    final useCase = TaskCenterUseCase(
      manager,
      LanguagePackRegistry.defaults(),
    );
    expect(useCase.languageLabel(StudyLibraryId('fr')), 'fr');
    expect(useCase.languageLabel(StudyLibraryId.en), '英语');
  });
}

final class _StubMediaLibraryPort implements MediaLibraryPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _StubLearningRecordPort implements LearningRecordPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
