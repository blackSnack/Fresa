import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

export 'package:core_style/testing.dart';

/// Captures a PNG image from the [RepaintBoundary] referenced by [boundaryKey].
///
/// When [outputPath] is provided, the captured PNG bytes are also written to
/// disk (creating parent directories as needed).
Future<Uint8List> captureBoundaryPng(
  WidgetTester tester,
  GlobalKey boundaryKey, {
  double pixelRatio = 2.0,
  String? outputPath,
}) async {
  Uint8List? pngBytes;
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError(
        'captureBoundaryPng could not find a RenderRepaintBoundary for $boundaryKey.',
      );
    }
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('captureBoundaryPng failed to encode PNG bytes.');
      }
      pngBytes = byteData.buffer.asUint8List();
      if (outputPath != null && outputPath.isNotEmpty) {
        final outFile = File(outputPath);
        outFile.parent.createSync(recursive: true);
        outFile.writeAsBytesSync(pngBytes!);
      }
    } finally {
      image.dispose();
    }
  });
  return pngBytes!;
}
