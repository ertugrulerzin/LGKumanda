import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/updater.dart';
import 'package:lg_kumanda/ui/update_bar.dart';
import 'package:material_ui/material_ui.dart';

class FakeSource implements UpdateSource {
  int checks = 0;
  Object? failure;
  @override
  Future<UpdateOffer?> check() async {
    checks++;
    return const UpdateOffer('1.3.2.44', 'Yenilik');
  }

  @override
  Future<void> install(UpdateOffer offer, void Function(int) progress) async {
    progress(40);
    if (failure != null) throw failure!;
  }
}

String latest({
  String app = 'kumanda-android',
  int build = 2044,
  String name = 'k.apk',
  List<int> body = const [1, 2, 3],
}) => jsonEncode({
  'manifest': jsonEncode({
    'app': app,
    'version': '1.3.2',
    'build': build,
    'files': {
      'android-apk': {
        'name': name,
        'size': body.length,
        'sha256': sha256.convert(body).toString(),
      },
    },
  }),
  'signature': '',
});

void main() {
  test('a build without a helper never asks', () async {
    final updater = Updater(null)..start();
    await updater.check();
    expect(updater.offer, isNull);
    expect(UpdateSource.forThisBuild(), isNull);
  });

  testWidgets('offers, asks at most hourly and shows a failure', (
    tester,
  ) async {
    final source = FakeSource(), updater = Updater(source);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UpdateBar(updater: updater)),
      ),
    );
    expect(find.text('Güncelle'), findsNothing);
    await updater.check();
    await updater.check();
    expect(source.checks, 1);
    await tester.pump();
    expect(find.text('Güncelleme var · 1.3.2.44'), findsOneWidget);
    expect(find.text('Yenilik'), findsOneWidget);
    source.failure = const UpdateFailure('kurulmadı');
    await tester.tap(find.text('Güncelle'));
    await tester.pump();
    expect(find.text('kurulmadı'), findsOneWidget);
    expect(updater.busy, isFalse);
  });

  test('helper lines', () async {
    final seen = <int>[];
    Stream<List<int>> out(String s) => Stream.value(utf8.encode(s));
    await followInstall(
      out('{"percent":40}\nbozuk\n{"percent":100}\n{"ready":true}\n'),
      seen.add,
    );
    expect(seen, [40, 100]);
    await expectLater(
      followInstall(out('{"error":"olmadı"}\n'), seen.add),
      throwsA(
        isA<UpdateFailure>().having((e) => e.message, 'message', 'olmadı'),
      ),
    );
    await expectLater(
      followInstall(out(''), seen.add),
      throwsA(isA<UpdateFailure>()),
    );
    expect(offerFrom({}), isNull);
    expect(
      offerFrom({'available': true, 'version': '2.0', 'error': 'x'}),
      isNull,
    );
  });

  test('only a newer package of this app is offered', () {
    expect(packageOffer(latest(), 2043)?.version, '1.3.2');
    expect(packageOffer(latest(), 2044), isNull);
    expect(packageOffer(latest(app: 'yakala-android'), 1), isNull);
    expect(packageOffer(latest(name: '../k.apk'), 1), isNull);
    expect(packageOffer('bozuk', 1), isNull);
  });

  test('a package that is not the published one is not installed', () async {
    HttpOverrides.global = null; // the widget test's stand-in refuses requests
    var body = [1, 2, 3];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response.add(
        r.uri.path == '/latest.json' ? utf8.encode(latest()) : body,
      );
      r.response.close();
    });
    final source = AndroidUpdate(
      address: 'http://127.0.0.1:${server.port}/',
      build: () async => 2043,
    );
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final offer = (await source.check())!;
    final file = await source.download(offer, dir, (_) {});
    expect(file.readAsBytesSync(), body);
    for (final wrong in [
      [1, 2, 4],
      [1, 2],
      [1, 2, 3, 4],
    ]) {
      body = wrong;
      await expectLater(
        source.download(offer, dir, (_) {}),
        throwsA(isA<UpdateFailure>()),
      );
      expect(dir.listSync(), isEmpty);
    }
  });
}
