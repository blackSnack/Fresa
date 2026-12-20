import 'package:echo_app/src/platform_file_pickers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.echospeak/native_file_dialog');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('invokeWindowsPickFiles sends label, extensions & allowMultiple',
      () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return <String>[
        r'H:\video-test\Understand FAST English in 2027 [480p].mp4',
        r'H:\video-test\Understand FAST English in 2027 [480p].en.srt',
      ];
    });

    final paths = await invokeWindowsPickFiles(
      label: 'Video & Subtitles',
      extensions: const <String>['mp4', 'srt'],
      allowMultiple: true,
      channel: channel,
    );

    expect(captured?.method, 'pickFiles');
    expect(captured?.arguments, <String, Object?>{
      'label': 'Video & Subtitles',
      'extensions': <String>['mp4', 'srt'],
      'allowMultiple': true,
    });
    expect(paths, hasLength(2));
  });

  test('invokeWindowsPickDirectory handles selected and cancelled states',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickDirectory');
      return r'H:\video-test';
    });

    final picked = await invokeWindowsPickDirectory(channel: channel);
    expect(picked.handled, isTrue);
    expect(picked.path, r'H:\video-test');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    final cancelled = await invokeWindowsPickDirectory(channel: channel);
    expect(cancelled.handled, isTrue);
    expect(cancelled.path, isNull);
  });

  test('MissingPluginException falls back cleanly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      throw MissingPluginException('missing');
    });

    final files = await invokeWindowsPickFiles(
      label: 'Subtitles',
      extensions: const <String>['srt'],
      allowMultiple: false,
      channel: channel,
    );
    expect(files, isNull);

    final dir = await invokeWindowsPickDirectory(channel: channel);
    expect(dir.handled, isFalse);
    expect(dir.path, isNull);
  });
}
