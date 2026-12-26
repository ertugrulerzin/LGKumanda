import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/dlna.dart';
import 'package:lg_kumanda/core/media_cast.dart';
import 'package:lg_kumanda/core/media_server.dart';

class _MemoryReader implements MediaReader {
  _MemoryReader(this.bytes);
  final Uint8List bytes;
  @override
  Future<int> size() async => bytes.length;
  @override
  Future<Uint8List> read(int offset, int length) async => Uint8List.sublistView(
    bytes,
    offset,
    (offset + length).clamp(0, bytes.length),
  );
}

void main() {
  test('the SSDP location must point at the TV', () {
    const reply =
        'HTTP/1.1 200 OK\r\nST: urn:schemas-upnp-org:service:AVTransport:1\r\n'
        'LOCATION: http://192.168.1.9:1086/\r\n\r\n';
    expect(
      dlnaLocation(reply, '192.168.1.9').toString(),
      'http://192.168.1.9:1086/',
    );
    expect(dlnaLocation(reply, '192.168.1.10'), isNull);
    expect(
      dlnaLocation('LOCATION: https://192.168.1.9/\r\n', '192.168.1.9'),
      isNull,
    );
  });

  test('the control address is the AVTransport service on the same host', () {
    const description = '''
<root xmlns="urn:schemas-upnp-org:device-1-0"><device><serviceList>
<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/rc</controlURL></service>
<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>upnp/control/AVTransport1</controlURL></service>
</serviceList></device></root>''';
    final location = Uri.parse('http://192.168.1.9:1086/dmr/desc.xml');
    expect(
      dlnaControlUrl(description, location).toString(),
      'http://192.168.1.9:1086/dmr/upnp/control/AVTransport1',
    );
    expect(
      dlnaControlUrl(
        description.replaceAll(
          'upnp/control/AVTransport1',
          'http://10.0.0.1/x',
        ),
        location,
      ),
      isNull,
    );
  });

  test('messages escape titles and addresses', () {
    final metadata = dlnaMetadata(
      Uri.parse('http://192.168.1.4:5000/m/a.jpg?x=1&y=2'),
      '<Tatil & deniz>',
      'image/jpeg',
      CastKind.photo,
      size: 1234,
    );
    expect(metadata, contains('&lt;Tatil &amp; deniz&gt;'));
    expect(metadata, contains('x=1&amp;y=2'));
    final envelope = soapEnvelope('SetAVTransportURI', [
      ('CurrentURIMetaData', metadata),
    ]);
    expect(envelope, isNot(contains('<DIDL-Lite')));
    expect(soapValues(envelope)['CurrentURIMetaData'], metadata);
  });

  test('times and video types', () {
    expect(dlnaSeconds('1:02:03'), 3723);
    expect(dlnaSeconds('NOT_IMPLEMENTED'), isNull);
    expect(dlnaTime(3723), '1:02:03');
    expect(dlnaTime(double.nan), '0:00:00');
    expect(castVideoMime('video/quicktime'), 'video/mp4');
    expect(castVideoMime('video/x-matroska'), 'video/x-matroska');
    expect(
      castVideoMime('application/vnd.apple.mpegurl'),
      'application/x-mpegURL',
    );
  });

  test('byte ranges are clamped to the file', () {
    expect(byteRange(null, 1000), (0, 999));
    expect(byteRange('bytes=100-', 1000), (100, 999));
    expect(byteRange('bytes=900-5000', 1000), (900, 999));
    expect(byteRange('bytes=-100', 1000), (900, 999));
    expect(byteRange('bytes=1000-', 1000), isNull);
    expect(byteRange('bytes=200-100', 1000), isNull);
  });

  test('the server gives only published items, with ranges', () async {
    final server = MediaServer();
    final port = await server.start();
    addTearDown(server.stop);
    final bytes = Uint8List.fromList(List.generate(300000, (i) => i % 251));
    final path = server.publish(
      MediaItem.reader(_MemoryReader(bytes), 'video/mp4', CastKind.video),
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<(int, List<int>, HttpHeaders)> get(String p, {String? range}) async {
      final request = await client.get('127.0.0.1', port, p);
      if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
      request.headers.set('getcontentFeatures.dlna.org', '1');
      final response = await request.close();
      final body = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      return (response.statusCode, body, response.headers);
    }

    final (status, body, _) = await get(path);
    expect(status, 200);
    expect(body, bytes);
    final (partStatus, part, headers) = await get(
      path,
      range: 'bytes=1000-1999',
    );
    expect(partStatus, 206);
    expect(part, bytes.sublist(1000, 2000));
    expect(
      headers.value(HttpHeaders.contentRangeHeader),
      'bytes 1000-1999/300000',
    );
    expect(headers.value('transferMode.dlna.org'), 'Streaming');
    expect(
      headers.value('contentFeatures.dlna.org'),
      startsWith('DLNA.ORG_OP=01'),
    );
    expect((await get('/m/other.mp4')).$1, 404);
    server.withdraw(path);
    expect((await get(path)).$1, 404);

    final photo = server.publish(
      MediaItem.bytes(
        Uint8List.fromList(utf8.encode('jpeg')),
        'image/jpeg',
        CastKind.photo,
      ),
    );
    expect(photo, endsWith('.jpg'));
    expect((await get(photo)).$2, utf8.encode('jpeg'));
  });

  test('gallery entries are read defensively', () {
    final item = CastSource.parse({
      'uri': 'content://media/external/video/media/7',
      'video': true,
      'mime': 'video/mp4',
      'duration': 61000,
      'name': 'tatil.mp4',
    });
    expect(item?.kind, CastKind.video);
    expect(item?.duration, const Duration(seconds: 61));
    expect(item?.title, 'tatil.mp4');
    expect(CastSource.parse({'uri': 1}), isNull);
    expect(CastSource.parse(null), isNull);
  });
}
