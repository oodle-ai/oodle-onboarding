// The default test font draws each glyph as a square, so text is about
// twice as wide as on a phone. Load Roboto from the Flutter SDK, so the
// layout checks use real text widths.
import 'dart:io';

import 'package:flutter/services.dart';

Future<void> loadRobotoForTests() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black', 'Light']) {
    final file = File('$dir/Roboto-$weight.ttf');
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
  }
  await loader.load();
}
