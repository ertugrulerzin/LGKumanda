import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/protocol.dart';
import 'package:lg_kumanda/core/tv_client.dart';

import 'helpers.dart';

/// A saved TV that is switched off: not on the network until it is turned on.
void main() {
  const uuid = 'edf365be-1c48-4995-824c-6ee1bf1b65a4';
  const tv = Television(
    host: '192.168.1.3',
    id: 'salon',
    deviceUUID: uuid,
    mac: '20:30:40:50:60:7A',
  );

  late FakeTV server;
  late MemoryStorage store;
  late bool on;
  late int wakes;

  setUp(() {
    server = FakeTV();
    store = MemoryStorage();
    store.secrets['cert.salon'] = 'test-certificate';
    store.secrets['key.salon'] = 'test-key';
    on = false;
    wakes = 0;
  });

  TVClient client({Future<Television?> Function(Television, String)? find}) =>
      TVClient(
        storage: store,
        ensureNetworkAccess: () async {},
        openSocket: (uri, pin) async {
          if (!on) throw const SocketException('No route to host');
          return server.open(uri, pin);
        },
        readIdentity: (host, _) async => on ? uuid : null,
        findAddress: find ?? (_, _) async => null,
        findAnnouncedAddress: (_, _) async => null,
        portOpen: (_, _) async => on,
        sendWake: (_, {cancelled}) async => wakes++,
      );

  Future<void> until(bool Function() done, {int seconds = 8}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!done() && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  test(
    'a switched-off TV is reported as off and connects once turned on',
    () async {
      final remote = client();
      addTearDown(remote.dispose);
      await remote.saveTV(tv);
      await remote.connect(tv);
      await until(() => remote.state == LinkState.disconnected);
      expect(remote.error, isNull);
      expect(remote.notice, contains('kapalı görünüyor'));
      expect(remote.waking, isFalse);

      on = true; // turned on with its own remote
      await until(() => server.pins.isNotEmpty);
      server.approve();
      await until(() => remote.connected);
      expect(remote.connected, isTrue);
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );

  test(
    'the power key wakes the TV while the address search is still running',
    () async {
      final search = Completer<Television?>();
      final remote = client(find: (_, _) => search.future);
      addTearDown(remote.dispose);
      await remote.saveTV(tv);
      unawaited(remote.connect(tv));
      await until(() => remote.notice?.contains('aranıyor') ?? false);
      expect(remote.state, LinkState.connecting);

      await remote.wake();
      expect(wakes, 1);
      expect(remote.waking, isTrue);
      search.complete(null); // the search ends with nothing found
      await flush();
      expect(remote.waking, isTrue);
      expect(remote.error, isNull);

      on = true;
      await until(() => server.pins.isNotEmpty);
      server.approve();
      await until(() => remote.connected);
      expect(remote.connected, isTrue);
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );

  test('a slow address search does not hold back the off notice', () async {
    final search = Completer<Television?>();
    final remote = client(find: (_, _) => search.future);
    addTearDown(remote.dispose);
    await remote.saveTV(tv);
    final start = DateTime.now();
    unawaited(remote.connect(tv));
    await until(() => remote.notice?.contains('kapalı görünüyor') ?? false);
    expect(remote.notice, contains('kapalı görünüyor'));
    expect(DateTime.now().difference(start).inSeconds, lessThan(7));
    expect(remote.state, LinkState.disconnected);
    search.complete(null); // the scan ends later with nothing found
    await flush();
    expect(remote.error, isNull);

    on = true; // turned on: the watch connects
    await until(() => server.pins.isNotEmpty);
    server.approve();
    await until(() => remote.connected);
    expect(remote.connected, isTrue);
  }, timeout: const Timeout(Duration(seconds: 25)));

  test('the wake packet is sent again while the TV stays silent', () async {
    final remote = client();
    addTearDown(remote.dispose);
    await remote.saveTV(tv);
    await remote.connect(tv);
    await until(() => remote.state == LinkState.disconnected);
    await remote.wake();
    await Future<void>.delayed(const Duration(milliseconds: 4500));
    expect(wakes, greaterThanOrEqualTo(2));
    expect(remote.waking, isTrue);
  }, timeout: const Timeout(Duration(seconds: 20)));
}
