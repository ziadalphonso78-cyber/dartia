import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Loads a real font before any test runs, so a screenshot of a screen shows
/// the letters a person would see instead of the placeholder boxes the test
/// renderer draws without a font.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  const path = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf';
  if (File(path).existsSync()) {
    final bytes = await File(path).readAsBytes();
    for (final family in <String>['monospace', 'DejaVu Sans Mono', 'Roboto']) {
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
  }
  await testMain();
}
