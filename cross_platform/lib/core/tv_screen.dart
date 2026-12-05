import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'protocol.dart';
import 'web_video.dart';

/// The page opened here, shown on the TV when the TV is this device's second screen:
/// an Android presentation display (Miracast, Screen Share) or a Mac display
/// (AirPlay "Use as separate display"). The native side owns one web view on that
/// screen; everything it shows is driven from here.
class TVScreen extends ChangeNotifier {
  TVScreen({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel('lgkumanda/tvscreen'),
      supported = supported ?? (Platform.isAndroid || Platform.isMacOS);

  static final shared = TVScreen();

  final MethodChannel _channel;
  final bool supported;

  /// The second screen's name while one is attached.
  String? display;

  /// Whether the page goes to the second screen. On Android a presentation display is
  /// there only because the user cast to it; a Mac display may be an ordinary monitor.
  bool enabled = Platform.isAndroid;

  /// What the screen plays: null while it shows the page.
  TVScreenVideo? video;
  Uri? _shown;
  bool _started = false;
  Timer? _poll;

  bool get showing => display != null && enabled;

  Future<void> start() async {
    if (!supported || _started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'display') _setDisplay(call.arguments as String?);
      return null;
    });
    try {
      _setDisplay(await _channel.invokeMethod<String>('display'));
    } on MissingPluginException {
      _started = false;
    } on PlatformException {
      // No second screen support on this device.
    }
  }

  void _setDisplay(String? name) {
    if (name == display) return;
    display = name;
    if (name == null) {
      _shown = null;
      _stopPolling();
      video = null;
    }
    notifyListeners();
  }

  void setEnabled(bool value) {
    if (enabled == value) return;
    enabled = value;
    if (!value) unawaited(close());
    notifyListeners();
  }

  /// Shows [url] on the TV; the same document twice is not reloaded.
  Future<void> show(Uri url) async {
    if (!showing || !['http', 'https'].contains(url.scheme)) return;
    if (video == null && _shown != null && sameDocument(_shown!, url)) return;
    _shown = url;
    _stopPolling();
    video = null;
    notifyListeners();
    await _call('open', {
      'url': url.toString(),
      'userAgent': webOSBrowserUserAgent,
      'script': quietScript,
    });
  }

  Future<void> scroll(double ratio) async {
    if (!showing || video != null || _shown == null) return;
    await _call('eval', {'js': scrollScript(ratio)});
  }

  /// Plays the pressed video on the TV. A stream the page builds in memory (blob:)
  /// has no address to hand over, so the TV page plays its own copy instead.
  Future<void> play(WebVideo? source, {Uri? page}) async {
    if (!showing) return;
    if (source == null) {
      if (_shown == null && page != null) await show(page);
      await _call('eval', {'js': playInPage});
      video = TVScreenVideo(inPage: true);
    } else {
      await _call('html', {
        'html': videoPage(source.url),
        'baseUrl': (page ?? _shown ?? source.url).toString(),
        'userAgent': webOSBrowserUserAgent,
      });
      video = TVScreenVideo(inPage: false);
    }
    notifyListeners();
    _startPolling();
  }

  Future<void> toggle() => _call('eval', {
    'js': '$_videoLookup; if (v) { v.paused ? v.play() : v.pause(); }',
  });

  Future<void> seek(int seconds) => _call('eval', {
    'js':
        '$_videoLookup; if (v && isFinite(v.duration)) { v.currentTime = Math.max(0, Math.min(v.duration, v.currentTime + ($seconds))); }',
  });

  /// Back to the page the video came from.
  Future<void> stopVideo() async {
    final wasPage = video?.inPage ?? true;
    _stopPolling();
    video = null;
    notifyListeners();
    if (wasPage) {
      await _call('eval', {'js': pauseAll});
    } else if (_shown != null) {
      final page = _shown!;
      _shown = null;
      await show(page);
    }
  }

  /// The browser closed: the TV goes back to its idle picture.
  Future<void> close() async {
    _shown = null;
    _stopPolling();
    video = null;
    notifyListeners();
    await _call('close', const {});
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  Future<void> _refresh() async {
    final current = video;
    if (current == null) return;
    final raw = await _call('eval', {
      'js':
          '(function(){ $_videoLookup; return v ? JSON.stringify({p: v.currentTime || 0, d: isFinite(v.duration) ? v.duration : 0, paused: v.paused, e: v.error ? 1 : 0}) : ""; })()',
    });
    if (video != current) return;
    if (current.update(raw)) notifyListeners();
  }

  Future<dynamic> _call(String method, Map<String, Object?> arguments) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<dynamic>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static bool sameDocument(Uri a, Uri b) =>
      a.removeFragment().toString() == b.removeFragment().toString();

  static String scrollScript(double ratio) {
    final r = ratio.isFinite ? ratio.clamp(0.0, 1.0) : 0.0;
    return '(function(){var e=document.scrollingElement||document.documentElement;'
        'window.scrollTo(0,${r.toStringAsFixed(4)}*Math.max(0,e.scrollHeight-window.innerHeight));})()';
  }

  /// A full-screen player for one address; the address goes in as JSON, never as markup.
  static String videoPage(Uri url) =>
      '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}'
      'video{width:100vw;height:100vh;object-fit:contain;background:#000}</style></head>'
      '<body><video id="kumanda-video" autoplay playsinline></video><script>'
      'var v=document.getElementById("kumanda-video");v.src=${jsonEncode(url.toString())};'
      'v.play().catch(function(){v.muted=true;v.play();});</script></body></html>';

  static const _videoLookup =
      'var v = document.getElementById("kumanda-video"); if (!v) { var s = 0; document.querySelectorAll("video").forEach(function (x) { var r = x.getBoundingClientRect(); if (r.width * r.height > s) { s = r.width * r.height; v = x; } }); }';

  /// The TV page stays silent until asked to play: sites that start videos by
  /// themselves would otherwise play twice, once on each screen.
  static const quietScript = '''
(function () {
  if (window.__kumandaQuiet) return; window.__kumandaQuiet = true;
  window.__kumandaPlay = false;
  document.addEventListener('play', function (e) {
    if (!window.__kumandaPlay && e.target && e.target.pause && e.target.id !== 'kumanda-video') { e.target.pause(); }
  }, true);
  window.addEventListener('message', function (e) {
    if (!e.data) return;
    if (e.data.kumanda === 'pause') {
      window.__kumandaPlay = false;
      document.querySelectorAll('video,audio').forEach(function (v) { try { v.pause(); } catch (_) {} });
      for (var j = 0; j < window.frames.length; j++) { try { window.frames[j].postMessage({kumanda:'pause'}, '*'); } catch (_) {} }
      return;
    }
    if (e.data.kumanda !== 'play') return;
    window.__kumandaPlay = true;
    var best = null, size = 0;
    document.querySelectorAll('video').forEach(function (v) {
      var r = v.getBoundingClientRect(), s = r.width * r.height;
      if (s > size) { size = s; best = v; }
    });
    if (best) { best.muted = false; try { best.play(); } catch (_) {} }
    for (var i = 0; i < window.frames.length; i++) { try { window.frames[i].postMessage({kumanda:'play'}, '*'); } catch (_) {} }
  });
})();''';

  static const playInPage = "window.postMessage({kumanda:'play'}, '*');";
  static const pauseAll = "window.postMessage({kumanda:'pause'}, '*');";

  /// The pressed video when its address is usable, else the newest stream the page listed.
  static WebVideo? pick(WebVideo? pressed, Iterable<WebVideo> found) {
    if (pressed != null) return pressed;
    final list = found.toList();
    for (final video in list.reversed) {
      if (video.mime.contains('mpegurl')) return video;
    }
    return list.isEmpty ? null : list.last;
  }
}

class TVScreenVideo {
  TVScreenVideo({required this.inPage});
  final bool inPage;
  double position = 0, duration = 0;
  bool playing = true, failed = false;

  /// Applies a state report from the screen; true when anything changed.
  bool update(dynamic raw) {
    if (raw is! String || raw.isEmpty) return false;
    final Object? value;
    try {
      value = jsonDecode(raw);
    } on FormatException {
      return false;
    }
    if (value is! Map) return false;
    final p = (value['p'] as num?)?.toDouble() ?? position;
    final d = (value['d'] as num?)?.toDouble() ?? duration;
    final nowPlaying = value['paused'] != true;
    final nowFailed = value['e'] == 1;
    final changed =
        p != position ||
        d != duration ||
        nowPlaying != playing ||
        nowFailed != failed;
    position = p;
    duration = d;
    playing = nowPlaying;
    failed = nowFailed;
    return changed;
  }
}
