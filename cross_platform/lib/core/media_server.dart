import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'dlna.dart';

/// Reads part of a file that stays where it is (a gallery item or a picked
/// document on Android, read through the system).
abstract class MediaReader {
  Future<int> size();
  Future<Uint8List> read(int offset, int length);
}

/// One thing the TV may fetch: bytes made in memory (a photo turned into
/// JPEG) or a file read in place.
class MediaItem {
  MediaItem.bytes(Uint8List this.bytes, this.mime, this.kind) : reader = null;
  MediaItem.reader(MediaReader this.reader, this.mime, this.kind)
    : bytes = null;
  final Uint8List? bytes;
  final MediaReader? reader;
  final String mime;
  final CastKind kind;

  Future<int> size() async => bytes?.length ?? await reader!.size();
  String get extension => switch (mime) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'video/mp4' => 'mp4',
    'video/x-matroska' => 'mkv',
    'video/webm' => 'webm',
    _ => 'bin',
  };
}

/// The byte range asked for, clamped to the file; null when it cannot be
/// satisfied.
(int, int)? byteRange(String? header, int size) {
  if (size <= 0) return null;
  if (header == null || !header.toLowerCase().startsWith('bytes=')) {
    return (0, size - 1);
  }
  final spec = header.substring(6).split(',').first.trim();
  final parts = spec.split('-');
  if (parts.length != 2) return null;
  if (parts[0].isEmpty) {
    final suffix = int.tryParse(parts[1]);
    if (suffix == null || suffix <= 0) return null;
    return (max(0, size - suffix), size - 1);
  }
  final start = int.tryParse(parts[0]);
  if (start == null || start >= size) return null;
  final end = parts[1].isEmpty
      ? size - 1
      : min(int.tryParse(parts[1]) ?? -1, size - 1);
  if (end < start) return null;
  return (start, end);
}

/// A tiny HTTP server that gives the TV what the user picked. Only published
/// items are served, each under an unguessable path, with byte ranges so the
/// TV can seek.
class MediaServer {
  HttpServer? _server;
  final _items = <String, MediaItem>{};
  final _random = Random.secure();

  int? get port => _server?.port;

  Future<int> start() async {
    final running = _server;
    if (running != null) return running.port;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    server.listen(_handle, onError: (_) {});
    _server = server;
    return server.port;
  }

  Future<void> stop() async {
    _items.clear();
    await _server?.close(force: true);
    _server = null;
  }

  String publish(MediaItem item) {
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final path = '/m/$id.${item.extension}';
    _items[path] = item;
    return path;
  }

  void withdraw(String path) => _items.remove(path);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final item = _items[request.uri.path];
      if (item == null ||
          !(request.method == 'GET' || request.method == 'HEAD')) {
        response.statusCode = HttpStatus.notFound;
        response.contentLength = 0;
        await response.close();
        return;
      }
      final size = await item.size();
      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      final range = byteRange(rangeHeader, size);
      if (range == null) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        response.contentLength = 0;
        await response.close();
        return;
      }
      final (start, end) = range;
      response.statusCode = rangeHeader == null
          ? HttpStatus.ok
          : HttpStatus.partialContent;
      response.headers
        ..contentType = ContentType.parse(item.mime)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set(
          'transferMode.dlna.org',
          item.kind == CastKind.video ? 'Streaming' : 'Interactive',
        );
      if (rangeHeader != null) {
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$size',
        );
      }
      if (request.headers.value('getcontentFeatures.dlna.org') == '1') {
        response.headers.set(
          'contentFeatures.dlna.org',
          contentFeatures(item.kind),
        );
      }
      response.contentLength = end - start + 1;
      if (request.method == 'HEAD') {
        await response.close();
        return;
      }
      final bytes = item.bytes;
      if (bytes != null) {
        response.add(Uint8List.sublistView(bytes, start, end + 1));
      } else {
        var offset = start;
        while (offset <= end) {
          final chunk = await item.reader!.read(
            offset,
            min(256 * 1024, end - offset + 1),
          );
          if (chunk.isEmpty) break;
          response.add(chunk);
          await response.flush();
          offset += chunk.length;
        }
      }
      await response.close();
    } catch (_) {
      // The TV dropped the connection (it often does while seeking).
      try {
        await response.close();
      } catch (_) {}
    }
  }
}
