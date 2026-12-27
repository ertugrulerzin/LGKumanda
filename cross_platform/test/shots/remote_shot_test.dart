// Renders the remote with real fonts for a visual check:
// KUMANDA_SHOT=1 flutter test --update-goldens test/shots/remote_shot_test.dart
// The picture is not committed; normal test runs skip this.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/protocol.dart';
import 'package:lg_kumanda/core/storage.dart';
import 'package:lg_kumanda/core/tv_client.dart';
import 'package:lg_kumanda/main.dart';

import '../helpers.dart';

Future<void> _font(String family, List<String> files) async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(
      Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())),
    );
  }
  await loader.load();
}

void main() {
  testWidgets('remote shot', (tester) async {
    await tester.runAsync(() async {
      await _font('Roboto', [
        'Roboto-Regular.ttf',
        'Roboto-Medium.ttf',
        'Roboto-Bold.ttf',
      ]);
      await _font('MaterialIcons', ['MaterialIcons-Regular.otf']);
    });
    tester.view.physicalSize = const Size(402 * 3, 874 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final storage = MemoryStorage(), server = FakeTV();
    final client = TVClient(storage: storage, openSocket: server.open);
    addTearDown(client.dispose);
    await tester.runAsync(() async {
      await client.connect(
        const Television(host: '192.168.1.50', name: 'Salon TV'),
      );
      server.approve();
      await flush();
    });
    client.shortcuts = const [
      Shortcut('app', 'netflix', 'Netflix'),
      Shortcut('app', 'youtube.leanback.v4', 'YouTube'),
      Shortcut('app', 'com.webos.app.browser', 'Web tarayıcısı'),
    ];
    await tester.pumpWidget(RemoteApp(client: client));
    await tester.pumpAndSettle();
    await expectLater(find.byType(RemoteApp), matchesGoldenFile('remote.png'));
  }, skip: Platform.environment['KUMANDA_SHOT'] == null);
}
