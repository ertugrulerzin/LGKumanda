import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lg_kumanda/core/media_cast.dart';
import 'package:lg_kumanda/core/tv_client.dart';
import 'package:lg_kumanda/ui/media_cast.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/media');
  late List<String> calls;
  late String access;

  setUp(() {
    calls = [];
    access = 'denied';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'access':
              return access;
            case 'request':
              access = 'full';
              return access;
            case 'list':
              return [
                {
                  'uri': 'content://media/external/images/media/1',
                  'video': false,
                  'mime': 'image/jpeg',
                  'duration': 0,
                  'name': 'a.jpg',
                },
                {
                  'uri': 'content://media/external/video/media/2',
                  'video': true,
                  'mime': 'video/mp4',
                  'duration': 65000,
                  'name': 'b.mp4',
                },
              ];
            case 'thumb':
              return Uint8List(0);
            case 'pick':
              return [
                {
                  'uri': 'content://docs/3',
                  'video': true,
                  'mime': 'video/quicktime',
                  'duration': 0,
                  'name': 'tatil.mov',
                },
              ];
          }
          return null;
        });
  });

  testWidgets('asks for access once, then shows the gallery and Files', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final client = TVClient(
      storage: MemoryStorage(),
      openSocket: FakeTV().open,
    );
    final cast = MediaCast(library: MediaLibrary(channel: channel));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaCastPage(client: client, cast: cast),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls.take(3), ['access', 'request', 'list']);
    expect(find.bySemanticsLabel('Fotoğraf'), findsOneWidget);
    expect(
      find.text('1:05'),
      findsOneWidget,
      reason: 'the video shows its length',
    );

    await tester.tap(find.text('Dosyalar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('castFiles')));
    await tester.pumpAndSettle();
    expect(find.text('tatil.mov'), findsOneWidget);
    cast.dispose();
    semantics.dispose();
  });
}
