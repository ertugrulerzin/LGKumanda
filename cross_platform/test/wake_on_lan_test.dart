import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/protocol.dart';
import 'package:lg_kumanda/core/wake_on_lan.dart';

void main() {
  const tv = Television(host: '192.168.5.40', name: 'Salon');
  final info = <String, dynamic>{
    'wiredInfo': {'macAddress': '20:30:40:50:60:70'},
    'wifiInfo': {'macAddress': 'aa-bb-cc-dd-ee-02'},
  };
  test('uses the NIC serving the paired IP and its actual subnet mask', () {
    final updated = wakeIdentity(tv, info, {
      'wired': {'state': 'disconnected'},
      'wifi': {
        'state': 'connected',
        'ipAddress': tv.host,
        'netmask': '255.255.252.0',
      },
    });
    expect(updated?.mac, 'AA:BB:CC:DD:EE:02');
    expect(updated?.broadcast, '192.168.7.255');
    expect(updated?.name, 'Salon');
    expect(wakeTargets(updated!), ['192.168.5.40', '192.168.7.255']);
  });
  test('reads the wake MAC from the DIAL announcement', () {
    expect(
      wakeMacFromSsdp(
        'HTTP/1.1 200 OK\r\nST: urn:dial-multiscreen-org:service:dial:1\r\n'
        'WAKEUP: MAC=d0:cd:bf:5d:fb:9a;Timeout=60\r\n\r\n',
      ),
      'D0:CD:BF:5D:FB:9A',
    );
    expect(
      wakeMacFromSsdp('HTTP/1.1 200 OK\r\nST: upnp:rootdevice\r\n'),
      isNull,
    );
  });
  test('adds the /24 broadcast when the subnet mask is unknown', () {
    expect(
      wakeTargets(
        const Television(host: '192.168.1.3', mac: 'D0:CD:BF:5D:FB:9A'),
      ),
      ['192.168.1.3', '192.168.1.255', '255.255.255.255'],
    );
  });
  test('keeps every MAC when the TV cannot say which adapter it uses', () {
    // Some TVs answer getStatus with 404: cable first, then Wi-Fi.
    final both = wakeIdentity(tv, info, {});
    expect(both?.mac, '20:30:40:50:60:70,AA:BB:CC:DD:EE:02');
    expect(wakeMacs(both!.mac), ['20:30:40:50:60:70', 'AA:BB:CC:DD:EE:02']);
    // Another address, one connected adapter: that one is in use.
    expect(
      wakeIdentity(tv, info, {
        'wired': {'state': 'connected', 'ipAddress': '192.168.5.41'},
      })?.mac,
      '20:30:40:50:60:70',
    );
    expect(
      wakeIdentity(
        tv,
        {'wifiInfo': info['wifiInfo']},
        {
          'wifi': {'state': 'disconnected'},
        },
      ),
      isNull,
    );
  });
  test('reads several wake MACs from one field', () {
    expect(wakeMacs('d0-cd-bf-5d-fb-9a, 90:7a:be:6d:a1:82 d0:cd:bf:5d:fb:9a'), [
      'D0:CD:BF:5D:FB:9A',
      '90:7A:BE:6D:A1:82',
    ]);
    expect(
      wakeMacList('d0:cd:bf:5d:fb:9a;90-7a-be-6d-a1-82'),
      'D0:CD:BF:5D:FB:9A,90:7A:BE:6D:A1:82',
    );
    expect(wakeMacList('d0:cd:bf:5d:fb:9a, nope'), isNull);
    expect(wakeMacList(''), isNull);
  });
  test(
    'supports older firmware with a single NIC but rejects placeholder MACs',
    () {
      expect(
        wakeIdentity(tv, {'wifiInfo': info['wifiInfo']}, {})?.mac,
        'AA:BB:CC:DD:EE:02',
      );
      for (final mac in [
        '',
        'garbage',
        '00:00:00:00:00:00',
        'FF:FF:FF:FF:FF:FF',
      ]) {
        expect(
          wakeIdentity(tv, {
            'wifiInfo': {'macAddress': mac},
          }, {}),
          isNull,
        );
      }
    },
  );
  test('preserves custom broadcast and rejects nonlocal destinations', () {
    const custom = Television(host: '192.168.5.40', broadcast: '192.168.5.255');
    expect(
      wakeIdentity(custom, {'wifiInfo': info['wifiInfo']}, {})?.broadcast,
      custom.broadcast,
    );
    expect(
      () => wakeTargets(const Television(host: '8.8.8.8')),
      throwsFormatException,
    );
    expect(
      () => wakeTargets(
        const Television(host: '192.168.1.3', broadcast: '8.8.8.8'),
      ),
      throwsFormatException,
    );
  });
  test('does not assume a /24 subnet or accept noncontiguous masks', () {
    expect(subnetBroadcast('10.20.30.40', '255.0.0.0'), '10.255.255.255');
    for (final mask in [
      '255.0.255.0',
      '0.0.0.0',
      '255.255.255.255',
      '255.255.255.254',
      'garbage',
    ]) {
      expect(subnetBroadcast(tv.host, mask), isNull);
    }
  });
}
