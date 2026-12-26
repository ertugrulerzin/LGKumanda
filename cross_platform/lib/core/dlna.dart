import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

import 'protocol.dart';

/// The TV's own media player over UPnP/DLNA (AVTransport). The phone serves a
/// file on the local network (MediaServer) and asks the TV to open its
/// address; no pairing is needed. Volume (RenderingControl) is never touched.
const avTransport = 'urn:schemas-upnp-org:service:AVTransport:1';

enum CastKind { photo, video }

class DlnaFailure implements Exception {
  const DlnaFailure(this.message);
  final String message;
  static const notFound = DlnaFailure(
    'TV’nin medya oynatıcısı bulunamadı. TV açık ve aynı Wi-Fi ağında olmalı.',
  );
  @override
  String toString() => message;
}

/// The description address in an SSDP answer, only when it points at [host].
Uri? dlnaLocation(String response, String host) {
  for (final line in response.split('\r\n')) {
    final colon = line.indexOf(':');
    if (colon < 0 ||
        line.substring(0, colon).trim().toLowerCase() != 'location') {
      continue;
    }
    final uri = Uri.tryParse(line.substring(colon + 1).trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'http' ||
        uri.host != host ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }
  return null;
}

/// The AVTransport control address in a device description, resolved against
/// [location] and kept on the same host.
Uri? dlnaControlUrl(String description, Uri location) {
  XmlDocument document;
  try {
    document = XmlDocument.parse(description);
  } on XmlException {
    return null;
  }
  String? control;
  for (final service in document.descendants.whereType<XmlElement>().where(
    (e) => e.localName == 'service',
  )) {
    String text(String name) =>
        service.childElements
            .where((e) => e.localName == name)
            .map((e) => e.innerText.trim())
            .firstOrNull ??
        '';
    if (text('serviceType')
        .startsWith('urn:schemas-upnp-org:service:AVTransport:')) {
      control = text('controlURL');
      break;
    }
  }
  if (control == null || control.isEmpty) return null;
  final base = document.descendants
      .whereType<XmlElement>()
      .where((e) => e.localName == 'URLBase')
      .map((e) => Uri.tryParse(e.innerText.trim()))
      .firstOrNull;
  final url = (base ?? location).resolve(control);
  if (url.scheme != 'http' || url.host != location.host) return null;
  return url;
}

String xmlEscape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String contentFeatures(CastKind kind) => kind == CastKind.video
    ? 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000'
    : 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=00f00000000000000000000000000000';

/// DIDL-Lite item describing the file; most TVs refuse an address without it.
String dlnaMetadata(
  Uri url,
  String title,
  String mime,
  CastKind kind, {
  int? size,
}) {
  final upnpClass = kind == CastKind.video
      ? 'object.item.videoItem'
      : 'object.item.imageItem.photo';
  final sizeAttribute = size == null ? '' : ' size="$size"';
  return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="kumanda" parentID="0" restricted="1">'
      '<dc:title>${xmlEscape(title)}</dc:title><upnp:class>$upnpClass</upnp:class>'
      '<res protocolInfo="http-get:*:$mime:${contentFeatures(kind)}"$sizeAttribute>'
      '${xmlEscape(url.toString())}</res></item></DIDL-Lite>';
}

String soapEnvelope(String action, List<(String, String)> arguments) {
  final body = arguments
      .map((a) => '<${a.$1}>${xmlEscape(a.$2)}</${a.$1}>')
      .join();
  return '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
      '<u:$action xmlns:u="$avTransport"><InstanceID>0</InstanceID>$body</u:$action>'
      '</s:Body></s:Envelope>';
}

/// "H:MM:SS" (optionally with a fraction) to seconds; junk gives null.
double? dlnaSeconds(String? time) {
  if (time == null) return null;
  final parts = time.trim().split(':');
  if (parts.length != 3) return null;
  final values = parts.map(double.tryParse).toList();
  if (values.any((v) => v == null || v < 0)) return null;
  return values[0]! * 3600 + values[1]! * 60 + values[2]!;
}

String dlnaTime(double seconds) {
  final total = (seconds.isFinite ? seconds : 0).clamp(0, 1e9).round();
  final m = (total ~/ 60 % 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '${total ~/ 3600}:$m:$s';
}

/// The text of each leaf element in a SOAP reply, by local name.
Map<String, String> soapValues(String reply) {
  final values = <String, String>{};
  try {
    for (final element in XmlDocument.parse(
      reply,
    ).descendants.whereType<XmlElement>()) {
      if (element.childElements.isNotEmpty) continue;
      final text = element.innerText.trim();
      if (text.isNotEmpty) values.putIfAbsent(element.localName, () => text);
    }
  } on XmlException {
    // An unreadable reply has no values.
  }
  return values;
}

/// Asks [host] (unicast, and the SSDP group) where its AVTransport
/// description is.
Future<Uri?> searchDlnaLocation(
  String host, {
  Duration wait = const Duration(seconds: 3),
}) async {
  if (!isLocalHost(host)) return null;
  RawDatagramSocket socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  } on SocketException {
    return null;
  }
  final found = Completer<Uri?>();
  final query = utf8.encode(
    'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\n'
    'MX: 1\r\nST: $avTransport\r\n\r\n',
  );
  final subscription = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    if (datagram == null || datagram.address.address != host) return;
    final location = dlnaLocation(
      utf8.decode(datagram.data, allowMalformed: true),
      host,
    );
    if (location != null && !found.isCompleted) found.complete(location);
  });
  try {
    for (final target in [host, '239.255.255.250']) {
      try {
        socket.send(query, InternetAddress(target), 1900);
      } on SocketException {
        // The other target may still work.
      }
    }
    return await found.future.timeout(wait, onTimeout: () => null);
  } finally {
    await subscription.cancel();
    socket.close();
  }
}

/// One TV's AVTransport service.
class DlnaRenderer {
  DlnaRenderer(this.control);
  final Uri control;

  static Future<DlnaRenderer> find(String host) async {
    final location = await searchDlnaLocation(host);
    if (location == null) throw DlnaFailure.notFound;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(location);
      request.headers.set(HttpHeaders.userAgentHeader, 'Kumanda');
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      final body = await response.transform(utf8.decoder).join();
      final control = dlnaControlUrl(body, location);
      if (control == null) throw DlnaFailure.notFound;
      return DlnaRenderer(control);
    } on DlnaFailure {
      rethrow;
    } catch (_) {
      throw DlnaFailure.notFound;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, String>> call(
    String action, [
    List<(String, String)> arguments = const [],
  ]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(control);
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
        ..set('SOAPAction', '"$avTransport#$action"');
      request.add(utf8.encode(soapEnvelope(action, arguments)));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      final body = await response.transform(utf8.decoder).join();
      final values = soapValues(body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final reason = [
          values['errorCode'],
          values['errorDescription'],
        ].whereType<String>().join(' ');
        throw DlnaFailure(
          'TV dosyayı açmadı. (${reason.isEmpty ? 'HTTP ${response.statusCode}' : reason})',
        );
      }
      return values;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> open(
    Uri url,
    String title,
    String mime,
    CastKind kind, {
    int? size,
  }) async {
    final arguments = [
      ('CurrentURI', url.toString()),
      ('CurrentURIMetaData', dlnaMetadata(url, title, mime, kind, size: size)),
    ];
    try {
      await call('SetAVTransportURI', arguments);
    } catch (_) {
      // Some TVs refuse a new address while something plays.
      try {
        await call('Stop');
      } catch (_) {}
      await call('SetAVTransportURI', arguments);
    }
    await play();
  }

  Future<void> play() => call('Play', [('Speed', '1')]);
  Future<void> pause() => call('Pause');
  Future<void> stop() => call('Stop');
  Future<void> seek(double seconds) =>
      call('Seek', [('Unit', 'REL_TIME'), ('Target', dlnaTime(seconds))]);

  Future<(double, double)> position() async {
    final values = await call('GetPositionInfo');
    return (
      dlnaSeconds(values['RelTime']) ?? 0,
      dlnaSeconds(values['TrackDuration']) ?? 0,
    );
  }

  Future<String> state() async =>
      (await call('GetTransportInfo'))['CurrentTransportState'] ?? '';
}
