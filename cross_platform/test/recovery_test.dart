import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/discovery.dart';
import 'package:lg_kumanda/core/protocol.dart';

void main() {
  final pin = 'a' * 64, other = 'b' * 64;
  const uuid = 'edf365be-1c48-4995-824c-6ee1bf1b65a4';

  test('a moved TV is matched by UUID and pin', () {
    const saved = Television(
      host: '192.168.1.3',
      id: 'salon',
      deviceUUID: uuid,
    );
    const moved = Television(host: '192.168.1.44', deviceUUID: uuid);
    const impostor = Television(host: '192.168.1.45', deviceUUID: uuid);
    final found = resolveMovedTV(
      saved,
      pin,
      [moved, impostor],
      {moved.host: pin, impostor.host: other},
    );
    expect(found?.host, moved.host);
    expect(found?.storageID, 'salon');
  });

  test('a record without UUID is matched by its wake MAC', () {
    const legacy = Television(
      host: '192.168.1.3',
      id: 'salon',
      mac: '20-30-40-50-60-7a',
    );
    const moved = Television(host: '192.168.1.44');
    const second = Television(host: '192.168.1.45');
    final fingerprints = {moved.host: pin, second.host: pin};
    expect(
      resolveMovedTV(
        legacy,
        pin,
        [moved, second],
        fingerprints,
        macs: {
          moved.host: '20:30:40:50:60:7A',
          second.host: 'AA:BB:CC:DD:EE:FF',
        },
      )?.host,
      moved.host,
    );
    expect(resolveMovedTV(legacy, pin, [moved, second], fingerprints), isNull);
    expect(canRecoverTV(legacy), isTrue);
    expect(canRecoverTV(const Television(host: '192.168.1.3')), isFalse);
  });

  test('another UUID never matches, even with the same MAC', () {
    const saved = Television(
      host: '192.168.1.3',
      deviceUUID: uuid,
      mac: '20:30:40:50:60:7A',
    );
    const other = Television(
      host: '192.168.1.44',
      deviceUUID: '09c32aac-ddb8-409e-95dd-df05f2d6f746',
    );
    expect(
      resolveMovedTV(
        saved,
        pin,
        [other],
        {other.host: pin},
        macs: {other.host: saved.mac},
      ),
      isNull,
    );
  });

  test('two matches are refused', () {
    const saved = Television(host: '192.168.1.3', deviceUUID: uuid);
    const a = Television(host: '192.168.1.44', deviceUUID: uuid);
    const b = Television(host: '192.168.1.45', deviceUUID: uuid);
    expect(
      () => resolveMovedTV(saved, pin, [a, b], {a.host: pin, b.host: pin}),
      throwsStateError,
    );
  });
}
