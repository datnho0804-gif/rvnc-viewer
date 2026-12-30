import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's font. The default test font draws every letter as a wide
/// box, which makes texts overflow that fit on a real device.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding blocks HTTP, but the relay test talks to a local server.
  HttpOverrides.global = null;
  final font = FontLoader('Be Vietnam Pro');
  for (final weight in <String>['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes =
        File('assets/fonts/BeVietnamPro-$weight.ttf').readAsBytesSync();
    font.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await font.load();
  await testMain();
}
