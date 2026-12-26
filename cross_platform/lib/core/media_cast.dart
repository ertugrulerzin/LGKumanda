import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_library.dart';
import 'dlna.dart';
import 'media_server.dart';
import 'protocol.dart';
import 'wake_on_lan.dart';

/// A photo or video on the phone, used where it is (gallery item or picked
/// document), or a video found on a web page.
class CastSource {
  const CastSource({
    required this.uri,
    required this.video,
    required this.mime,
    this.name = '',
    this.duration = Duration.zero,
    this.web = false,
  });
  final String uri;
  final bool video;
  final String mime;
  final String name;
  final Duration duration;

  /// A web address the TV opens itself.
  final bool web;

  CastKind get kind => video ? CastKind.video : CastKind.photo;
  String get title => name.isNotEmpty ? name : (video ? 'Video' : 'Fotoğraf');

  static CastSource? parse(Object? raw) {
    if (raw is! Map) return null;
    final uri = raw['uri'], mime = raw['mime'];
    if (uri is! String || mime is! String) return null;
    final ms = raw['duration'];
    return CastSource(
      uri: uri,
      video: raw['video'] == true,
      mime: mime,
      name: raw['name'] is String ? raw['name'] as String : '',
      duration: Duration(milliseconds: ms is int ? ms : 0),
    );
  }

  @override
  bool operator ==(Object other) => other is CastSource && other.uri == uri;
  @override
  int get hashCode => uri.hashCode;
}

/// iPhone and many Android videos are MOV/MP4 family; TVs that refuse
/// "video/quicktime" accept them as MP4.
String castVideoMime(String mime) => switch (mime) {
  'video/x-matroska' ||
  'video/webm' ||
  'video/mp2t' ||
  'video/x-msvideo' => mime,
  _ when mime.contains('mpegurl') => 'application/x-mpegURL',
  _ => 'video/mp4',
};

/// The Android side of the gallery and file picker (MediaLibrary.kt).
class MediaLibrary {
  MediaLibrary({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('lgkumanda/media');
  final MethodChannel _channel;

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isWindows);

  /// The gallery and picker of this platform: MediaStore on Android, the
  /// Pictures and Videos folders and the file dialog on Windows.
  static MediaLibrary platform() =>
      !kIsWeb && Platform.isWindows ? DesktopLibrary() : MediaLibrary();

  Future<String> access() async =>
      await _channel.invokeMethod<String>('access') ?? 'denied';
  Future<String> request() async =>
      await _channel.invokeMethod<String>('request') ?? 'denied';

  Future<List<CastSource>> list() async {
    final raw = await _channel.invokeListMethod<Object?>('list') ?? [];
    return raw.map(CastSource.parse).whereType<CastSource>().toList();
  }

  Future<List<CastSource>> pick() async {
    final raw = await _channel.invokeListMethod<Object?>('pick') ?? [];
    return raw.map(CastSource.parse).whereType<CastSource>().toList();
  }

  Future<Uint8List?> thumbnail(String uri, {int size = 240}) =>
      _channel.invokeMethod<Uint8List>('thumb', {'uri': uri, 'size': size});

  /// Null when the TV can take the picture as it is.
  Future<Uint8List?> prepareImage(String uri) =>
      _channel.invokeMethod<Uint8List>('prepareImage', {'uri': uri});

  MediaReader reader(String uri) => _ChannelReader(_channel, uri);
}

class _ChannelReader implements MediaReader {
  _ChannelReader(this._channel, this.uri);
  final MethodChannel _channel;
  final String uri;
  int? _size;

  @override
  Future<int> size() async =>
      _size ??= await _channel.invokeMethod<int>('size', {'uri': uri}) ?? 0;

  @override
  Future<Uint8List> read(int offset, int length) async =>
      await _channel.invokeMethod<Uint8List>('read', {
        'uri': uri,
        'offset': offset,
        'length': length,
      }) ??
      Uint8List(0);
}

/// Sends photos and videos to the TV's own player over DLNA, one at a time.
class MediaCast extends ChangeNotifier {
  MediaCast({MediaLibrary? library, MediaServer? server})
    : library = library ?? MediaLibrary.platform(),
      _server = server ?? MediaServer();

  final MediaLibrary library;
  final MediaServer _server;

  List<CastSource> items = [];
  int? current;
  bool sending = false, playing = false, slideshow = false;
  String? error;
  double position = 0, duration = 0;

  DlnaRenderer? _renderer;
  String? _rendererHost, _published, _host;
  int _generation = 0;
  Timer? _poll, _slide;
  bool _disposed = false;

  CastSource? get currentItem =>
      current != null && current! < items.length ? items[current!] : null;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void clearError() {
    error = null;
    _emit();
  }

  void setSlideshow(bool on) {
    slideshow = on;
    _scheduleSlide();
    _emit();
  }

  Future<void> show(int index, List<CastSource> list, String? host) async {
    items = list;
    await _show(index, host);
  }

  Future<void> _show(int index, String? host) async {
    if (index < 0 || index >= items.length) return;
    if (host == null || !isLocalHost(host)) {
      error = 'Önce Cihazlar’dan bir TV seç.';
      _emit();
      return;
    }
    _host = host;
    final run = ++_generation;
    final source = items[index];
    current = index;
    sending = true;
    error = null;
    _poll?.cancel();
    _slide?.cancel();
    position = 0;
    duration = 0;
    playing = false;
    _emit();
    try {
      final renderer = await _rendererFor(host);
      if (run != _generation) return;
      if (source.web) {
        await renderer.open(
          Uri.parse(source.uri),
          source.title,
          castVideoMime(source.mime),
          CastKind.video,
        );
      } else {
        final item = await _servable(source);
        final port = await _server.start();
        final phone = await localAddressFacing(host);
        if (phone == null) throw DlnaFailure.notFound;
        final path = _server.publish(item);
        final url = Uri.parse('http://${phone.address}:$port$path');
        await renderer.open(
          url,
          source.title,
          item.mime,
          source.kind,
          size: await item.size(),
        );
        if (run != _generation) {
          _server.withdraw(path);
          return;
        }
        final previous = _published;
        if (previous != null) _server.withdraw(previous);
        _published = path;
      }
      if (run != _generation) return;
      playing = true;
      if (source.video) {
        _follow(renderer, run);
      } else {
        _scheduleSlide();
      }
    } catch (e) {
      if (run != _generation) return;
      if (e is! DlnaFailure) _renderer = null;
      error = e is DlnaFailure ? e.message : 'TV’ye gönderilemedi. $e';
      current = null;
    } finally {
      if (run == _generation) sending = false;
      _emit();
    }
  }

  Future<MediaItem> _servable(CastSource source) async {
    if (source.video) {
      return MediaItem.reader(
        library.reader(source.uri),
        castVideoMime(source.mime),
        CastKind.video,
      );
    }
    final jpeg = await library.prepareImage(source.uri);
    if (jpeg != null) {
      return MediaItem.bytes(jpeg, 'image/jpeg', CastKind.photo);
    }
    return MediaItem.reader(
      library.reader(source.uri),
      source.mime == 'image/png' ? 'image/png' : 'image/jpeg',
      CastKind.photo,
    );
  }

  Future<DlnaRenderer> _rendererFor(String host) async {
    final known = _renderer;
    if (known != null && _rendererHost == host) return known;
    final found = await DlnaRenderer.find(host);
    _renderer = found;
    _rendererHost = host;
    return found;
  }

  Future<void> next() async {
    if (items.isEmpty) return;
    await _show(((current ?? -1) + 1) % items.length, _host);
  }

  Future<void> previous() async {
    if (items.isEmpty) return;
    await _show(((current ?? 1) - 1 + items.length) % items.length, _host);
  }

  Future<void> toggle() async {
    final renderer = _renderer;
    if (renderer == null) return;
    try {
      if (playing) {
        await renderer.pause();
        playing = false;
      } else {
        await renderer.play();
        playing = true;
      }
    } catch (e) {
      error = e is DlnaFailure ? e.message : '$e';
    }
    _emit();
  }

  Future<void> seek(double seconds) async {
    final renderer = _renderer;
    if (renderer == null || duration <= 0) return;
    position = seconds.clamp(0, duration);
    _emit();
    try {
      await renderer.seek(position);
    } catch (e) {
      error = e is DlnaFailure ? e.message : '$e';
      _emit();
    }
  }

  void stop() {
    _generation++;
    _poll?.cancel();
    _slide?.cancel();
    final renderer = _renderer;
    if (current != null && renderer != null) {
      unawaited(renderer.stop().catchError((_) {}));
    }
    current = null;
    playing = false;
    sending = false;
    final published = _published;
    if (published != null) _server.withdraw(published);
    _published = null;
    _emit();
  }

  void _follow(DlnaRenderer renderer, int run) {
    var idle = 0;
    var busy = false;
    _poll = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (run != _generation) {
        timer.cancel();
        return;
      }
      if (busy) return;
      busy = true;
      try {
        final (now, total) = await renderer.position();
        if (run != _generation) return;
        position = now;
        if (total > 0) duration = total;
        final state = await renderer.state();
        if (run != _generation) return;
        playing = state == 'PLAYING' || state == 'TRANSITIONING';
        idle = state == 'STOPPED' || state == 'NO_MEDIA_PRESENT' ? idle + 1 : 0;
        if (idle >= 3 && duration > 0) timer.cancel();
        _emit();
      } catch (_) {
        // A missed answer is retried on the next tick.
      } finally {
        busy = false;
      }
    });
  }

  void _scheduleSlide() {
    _slide?.cancel();
    if (!slideshow || currentItem?.video != false || items.length < 2) return;
    final run = _generation;
    _slide = Timer(const Duration(seconds: 6), () {
      if (run == _generation) unawaited(next());
    });
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    unawaited(_server.stop());
    super.dispose();
  }
}
