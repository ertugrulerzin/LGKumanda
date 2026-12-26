import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'protocol.dart';
import 'network_access.dart';
import 'transport.dart';
import 'wake_on_lan.dart';

import 'package:crypto/crypto.dart';

({String name, String? identity})? deviceDescription(String body) {
  try {
    final xml = XmlDocument.parse(body);
    String text(String tag) =>
        xml.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == tag)
            .firstOrNull
            ?.innerText
            .trim() ??
        '';
    if (text('manufacturer').toLowerCase() != 'lg electronics' ||
        !xml.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'serviceType')
            .any(
              (e) => e.innerText.contains(
                'urn:lge-com:service:webos-second-screen:',
              ),
            )) {
      return null;
    }
    return (
      name: text('friendlyName').isEmpty ? 'LG webOS TV' : text('friendlyName'),
      identity: text('UDN').isEmpty ? null : text('UDN').toLowerCase(),
    );
  } catch (_) {
    return null;
  }
}

/// True when a TLS certificate subject or issuer belongs to an LG webOS TV
/// (e.g. `/O=LG Electronics Inc./CN=LGE TV SSG`).
bool isLGTelevisionCertificate(String subject, String issuer) {
  bool lg(String value) => value.toLowerCase().contains('lg electronics');
  return lg(subject) || lg(issuer);
}

/// Some webOS TVs keep the 1311 description server closed. They still serve
/// their LG-signed certificate on the remote-control port 3001.
Future<({bool isLG, String fingerprint})?> inspectTelevisionCertificate(
  String host, {
  int port = 3001,
}) async {
  X509Certificate? certificate;
  SecureSocket? socket;
  try {
    socket = await SecureSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 1),
      onBadCertificate: (c) {
        certificate = c;
        return true;
      },
    ).timeout(const Duration(seconds: 2));
    final peer = certificate ?? socket.peerCertificate;
    return peer == null
        ? null
        : (
            isLG: isLGTelevisionCertificate(peer.subject, peer.issuer),
            fingerprint: sha256.convert(peer.der).toString(),
          );
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

Future<bool> answersAsLGTelevision(String host, {int port = 3001}) async =>
    (await inspectTelevisionCertificate(host, port: port))?.isLG == true;

class TVDiscovery extends ChangeNotifier {
  bool searching = false;
  int checked = 0, total = 0, _generation = 0;
  String? message;
  List<Television> found = [];
  final fingerprints = <String, String>{};
  HttpClient? _http;
  bool _disposed = false;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void cancel() {
    _generation++;
    _http?.close(force: true);
    _http = null;
    searching = false;
    _emit();
  }

  Future<void> search(List<String> knownHosts) async {
    cancel();
    final generation = _generation;
    searching = true;
    found = [];
    fingerprints.clear();
    checked = 0;
    total = 0;
    message = null;
    _emit();
    final http = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 900);
    http.findProxy = (_) => 'DIRECT';
    _http = http;
    try {
      await requireNetworkAccess();
      if (generation != _generation) return;
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      final local = interfaces
          .expand((i) => i.addresses)
          .map((a) => a.address)
          .where(isLocalHost)
          .toSet();
      final prefixes = local
          .map((a) => a.substring(0, a.lastIndexOf('.')))
          .toSet()
          .take(4);
      final hosts = {
        ...knownHosts.where(isLocalHost),
        for (final prefix in prefixes)
          for (var i = 1; i < 255; i++) '$prefix.$i',
      }.where((h) => !local.contains(h)).toList();
      if (hosts.isEmpty) {
        message = 'Yerel ağ bulunamadı. TV ile aynı Wi-Fi veya Ethernet ağına bağlan.';
        return;
      }
      total = hosts.length;
      _emit();
      var next = 0;
      final identities = <String>{};
      Future<void> worker() async {
        while (next < hosts.length && generation == _generation) {
          final host = hosts[next++];
          try {
            if (await _identify(http, host, generation, identities)) continue;
            if (generation != _generation) return;
            final certificate = await inspectTelevisionCertificate(host);
            if (certificate?.isLG == true &&
                generation == _generation &&
                !found.any((t) => t.host == host)) {
              final uuid = await readTVIdentity(host, certificate!.fingerprint);
              if (generation != _generation) return;
              fingerprints[host] = certificate.fingerprint;
              found.add(
                Television(host: host, id: uuid ?? host, deviceUUID: uuid),
              );
            }
          } finally {
            if (generation == _generation) {
              checked++;
              _emit();
            }
          }
        }
      }

      await Future.wait(List.generate(24, (_) => worker()));
      if (generation == _generation && found.isEmpty) {
        message = 'TV bulunamadı. TV’yi aç, ağ iznini ve güvenlik duvarını kontrol et veya IP adresiyle ekle.';
      }
    } catch (_) {
      if (generation == _generation) message = 'Ağ taranamadı. Ağ izinlerini kontrol et veya TV’yi IP adresiyle ekle.';
    } finally {
      http.close(force: true);
      if (generation == _generation) {
        searching = false;
        _http = null;
        _emit();
      }
    }
  }

  /// Reads the UPnP description on port 1311. Returns true when that port
  /// answered with an LG description (added to [found]).
  Future<bool> _identify(
    HttpClient http,
    String host,
    int generation,
    Set<String> identities,
  ) async {
    try {
      final request = await http
          .getUrl(Uri.http('$host:1311', '/'))
          .timeout(const Duration(seconds: 1));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 1),
      );
      if (response.statusCode != 200) return false;
      final data = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 1))) {
        data.addAll(chunk);
        if (data.length > 65536) return false;
      }
      final description = deviceDescription(utf8.decode(data));
      if (description == null || generation != _generation) return false;
      if (description.identity == null ||
          identities.add(description.identity!)) {
        final certificate = await inspectTelevisionCertificate(host);
        final uuid = certificate == null
            ? null
            : await readTVIdentity(host, certificate.fingerprint);
        if (generation != _generation) return false;
        if (certificate != null) fingerprints[host] = certificate.fingerprint;
        found.add(
          Television(
            host: host,
            id: uuid ?? host,
            name: description.name,
            deviceUUID: uuid,
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

/// Whether a saved TV can be found again after its address changed: the TLS
/// pin plus its device UUID or, for records saved before the UUID was known,
/// its wake MAC.
bool canRecoverTV(Television tv) =>
    tv.secure && (tv.deviceUUID != null || wakeMacs(tv.mac).isNotEmpty);

String? normalizedMac(String value) {
  final mac = value.trim().toUpperCase().replaceAll('-', ':');
  if (!RegExp(r'^[0-9A-F]{2}(:[0-9A-F]{2}){5}$').hasMatch(mac)) return null;
  if (mac == '00:00:00:00:00:00' || mac == 'FF:FF:FF:FF:FF:FF') return null;
  return mac;
}

/// Picks the saved TV among [candidates]: the pin must match, then the device
/// UUID decides; without a UUID on either side the wake MAC does. A TV that
/// reports another UUID is never taken, even with the same MAC.
Television? resolveMovedTV(
  Television saved,
  String fingerprint,
  List<Television> candidates,
  Map<String, String> fingerprints, {
  Map<String, String> macs = const {},
}) {
  if (!canRecoverTV(saved)) return null;
  final savedMacs = wakeMacs(saved.mac);
  final hosts = candidates
      .where((c) {
        if (!isLocalHost(c.host) || fingerprints[c.host] != fingerprint) {
          return false;
        }
        if (saved.deviceUUID != null && c.deviceUUID == saved.deviceUUID) {
          return true;
        }
        if (saved.deviceUUID != null && c.deviceUUID != null) return false;
        final announced = normalizedMac(macs[c.host] ?? '');
        return announced != null && savedMacs.contains(announced);
      })
      .map((c) => c.host)
      .toSet();
  if (hosts.length > 1) {
    throw StateError('Birden fazla TV eşleşti. Cihazlar’dan doğru TV’yi seç.');
  }
  return hosts.isEmpty ? null : copyTelevision(saved, host: hosts.single);
}

/// Addresses that answer an SSDP search for a webOS TV or a DIAL screen. A TV
/// that is on answers within a second at whatever address it now has.
Future<List<String>> announcedHosts({
  Duration wait = const Duration(milliseconds: 2500),
}) async {
  RawDatagramSocket socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  } on SocketException {
    return [];
  }
  final hosts = <String>[];
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    final host = datagram?.address.address;
    if (host != null && isLocalHost(host) && !hosts.contains(host)) {
      hosts.add(host);
    }
  }, onError: (Object _) {});
  try {
    for (final service in [
      'urn:lge-com:service:webos-second-screen:1',
      'urn:dial-multiscreen-org:service:dial:1',
    ]) {
      final query =
          'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: 1\r\nST: $service\r\n\r\n';
      try {
        socket.send(query.codeUnits, InternetAddress('239.255.255.250'), 1900);
      } on SocketException {
        // The network may refuse multicast; the scan still runs.
      }
    }
    await Future<void>.delayed(wait);
    return hosts.take(32).toList();
  } finally {
    await sub.cancel();
    socket.close();
  }
}

Future<Map<String, String>> _macsFor(
  Television saved,
  String fingerprint,
  List<Television> candidates,
  Map<String, String> fingerprints,
) async {
  if (wakeMacs(saved.mac).isEmpty) return {};
  final hosts = candidates
      .where(
        (c) =>
            fingerprints[c.host] == fingerprint &&
            (c.deviceUUID == null || saved.deviceUUID == null),
      )
      .map((c) => c.host)
      .take(16);
  final result = <String, String>{};
  await Future.wait(
    hosts.map((host) async {
      final mac = await discoverWakeMac(host, wait: const Duration(seconds: 2));
      if (mac != null) result[host] = mac;
    }),
  );
  return result;
}

/// Only the SSDP answer: cheap enough to repeat while a TV is waking.
Future<Television?> quickFindMovedTV(
  Television saved,
  String fingerprint,
) async {
  if (!canRecoverTV(saved)) return null;
  final hosts = await announcedHosts();
  final candidates = <Television>[];
  final fingerprints = <String, String>{};
  await Future.wait(
    hosts.take(16).map((host) async {
      final certificate = await inspectTelevisionCertificate(host);
      if (certificate == null || certificate.fingerprint != fingerprint) return;
      final uuid = await readTVIdentity(host, fingerprint);
      fingerprints[host] = certificate.fingerprint;
      candidates.add(
        Television(host: host, name: saved.name, deviceUUID: uuid),
      );
    }),
  );
  final macs = await _macsFor(saved, fingerprint, candidates, fingerprints);
  return resolveMovedTV(
    saved,
    fingerprint,
    candidates,
    fingerprints,
    macs: macs,
  );
}

/// Asks the network first (SSDP), then scans the local /24 networks.
Future<Television?> findMovedTV(Television saved, String fingerprint) async {
  if (!canRecoverTV(saved)) return null;
  final quick = await quickFindMovedTV(saved, fingerprint);
  if (quick != null) return quick;
  final discovery = TVDiscovery();
  try {
    await discovery.search([saved.host]);
    final macs = await _macsFor(
      saved,
      fingerprint,
      discovery.found,
      discovery.fingerprints,
    );
    return resolveMovedTV(
      saved,
      fingerprint,
      discovery.found,
      discovery.fingerprints,
      macs: macs,
    );
  } finally {
    discovery.dispose();
  }
}
