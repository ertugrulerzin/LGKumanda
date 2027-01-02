import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// A newer version published at the developer's own update address.
class UpdateOffer {
  const UpdateOffer(
    this.version,
    this.notes, [
    this.file,
    this.sha256,
    this.size,
  ]);
  final String version, notes;

  /// Android only: the package itself.
  final String? file, sha256;
  final int? size;
}

/// "Güncelleme var": only for the builds the developer installs by hand. They
/// carry an update helper (Mac, Windows) or are built with KUMANDA_SELF_UPDATE
/// (Android); store and GitHub builds have neither and never ask.
class Updater extends ChangeNotifier {
  Updater(this.source);
  final UpdateSource? source;
  static final shared = Updater(UpdateSource.forThisBuild());

  UpdateOffer? offer;
  bool busy = false;
  int? percent;
  String? error;
  DateTime? _checked;
  Timer? _hourly;

  void start() {
    if (source == null) return;
    check();
    _hourly ??= Timer.periodic(const Duration(minutes: 61), (_) => check());
  }

  /// At most once an hour. No connection is not worth a message.
  Future<void> check() async {
    final now = DateTime.now();
    if (source == null ||
        busy ||
        (_checked != null &&
            now.difference(_checked!) < const Duration(hours: 1))) {
      return;
    }
    _checked = now;
    try {
      final found = await source!.check();
      if (busy) return;
      offer = found;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> install() async {
    final wanted = offer;
    if (wanted == null || busy) return;
    busy = true;
    percent = null;
    error = null;
    notifyListeners();
    try {
      await source!.install(wanted, (p) {
        if (p == percent) return;
        percent = p;
        notifyListeners();
      });
    } on UpdateFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Güncelleme kurulamadı; yeniden dene.';
    }
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _hourly?.cancel();
    super.dispose();
  }
}

class UpdateFailure implements Exception {
  const UpdateFailure(this.message);
  final String message;
}

abstract class UpdateSource {
  Future<UpdateOffer?> check();

  /// Ends when the system or the helper has taken over.
  Future<void> install(UpdateOffer offer, void Function(int percent) progress);

  static UpdateSource? forThisBuild() {
    if (kIsWeb) return null;
    final program = File(Platform.resolvedExecutable);
    if (Platform.isMacOS) {
      final app = program.parent.parent.parent.path;
      final helper = '$app/Contents/Helpers/Guncelle.app';
      return Directory(helper).existsSync() ? MacHelper(helper) : null;
    }
    if (Platform.isWindows) {
      final helper = File('${program.parent.path}\\guncelle.exe');
      return helper.existsSync() ? WindowsHelper(helper.path, program) : null;
    }
    if (Platform.isAndroid &&
        const bool.fromEnvironment('KUMANDA_SELF_UPDATE')) {
      return AndroidUpdate();
    }
    return null;
  }
}

/// 1.3.1 with build 43 is published as 1.3.1.43.
Future<String> _runningVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}.${info.buildNumber}';
}

UpdateOffer? offerFrom(Json answer) =>
    answer['error'] == null &&
        answer['available'] == true &&
        answer['version'] is String
    ? UpdateOffer(answer['version'] as String, answer['notes'] as String? ?? '')
    : null;

typedef Json = Map<String, dynamic>;

Json? decodeLine(String line) {
  try {
    final value = jsonDecode(line);
    return value is Json ? value : null;
  } on FormatException {
    return null;
  }
}

Future<UpdateOffer?> _ask(String helper, String feed) async {
  final result = await Process.run(helper, [
    'check',
    '-app',
    feed,
    '-version',
    await _runningVersion(),
  ], stdoutEncoding: utf8);
  final answer = decodeLine((result.stdout as String).trim());
  return answer == null ? null : offerFrom(answer);
}

/// The app is sandboxed and cannot replace itself: macOS opens the helper as
/// an app of its own, which closes Kumanda when the new version is ready.
class MacHelper implements UpdateSource {
  MacHelper(this.app);
  final String app;
  static const _channel = MethodChannel('lgkumanda/updater');

  @override
  Future<UpdateOffer?> check() =>
      _ask('$app/Contents/MacOS/guncelle', 'kumanda-mac');

  @override
  Future<void> install(UpdateOffer offer, void Function(int) progress) async {
    // Returns when the helper has ended; by then this app was closed, or the
    // helper has told why not.
    final ok = await _channel.invokeMethod<bool>('openHelper', app);
    throw UpdateFailure(
      ok == true ? 'Güncelleme kurulamadı.' : 'Güncelleme başlatılamadı.',
    );
  }
}

/// The helper replaces the program's folder once the app has ended.
class WindowsHelper implements UpdateSource {
  WindowsHelper(this.helper, this.program, {this.quit = _exit});
  final String helper;
  final File program;
  final void Function() quit;
  static void _exit() => exit(0);

  @override
  Future<UpdateOffer?> check() => _ask(helper, 'kumanda-windows');

  @override
  Future<void> install(UpdateOffer offer, void Function(int) progress) async {
    final process = await Process.start(helper, [
      'install',
      '-app',
      'kumanda-windows',
      '-version',
      await _runningVersion(),
      '-path',
      program.parent.path,
      '-exe',
      program.uri.pathSegments.last,
      '-pid',
      '$pid',
    ], workingDirectory: Directory.systemTemp.path);
    unawaited(process.stderr.drain<void>());
    await followInstall(process.stdout, progress);
    quit();
  }
}

/// Reads the helper's lines until the new version is ready.
Future<void> followInstall(
  Stream<List<int>> lines,
  void Function(int) progress,
) async {
  await for (final text
      in lines.transform(utf8.decoder).transform(const LineSplitter())) {
    final line = decodeLine(text);
    if (line == null) continue;
    if (line['percent'] is int) progress(line['percent'] as int);
    if (line['error'] is String) throw UpdateFailure(line['error'] as String);
    if (line['ready'] == true) return;
  }
  throw const UpdateFailure('Güncelleme kurulamadı.');
}

/// Android downloads the package and hands it to the system's installer, which
/// takes only a package signed with this app's own key and a higher version
/// code. That, not this code, is what keeps a foreign package out.
class AndroidUpdate implements UpdateSource {
  AndroidUpdate({
    this.address =
        'https://ert-web-13.localcan.dev/guncelleme/kumanda-android/',
    Future<int> Function()? build,
    Future<void> Function(String path)? open,
  }) : _build = build ?? _runningBuild,
       _open = open ?? _openInstaller;
  final String address;
  final Future<int> Function() _build;
  final Future<void> Function(String) _open;
  static const _channel = MethodChannel('lgkumanda/updater');

  static Future<int> _runningBuild() async =>
      int.parse((await PackageInfo.fromPlatform()).buildNumber);
  static Future<void> _openInstaller(String path) =>
      _channel.invokeMethod<void>('installPackage', path);

  @override
  Future<UpdateOffer?> check() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await (await client.getUrl(
        Uri.parse('${address}latest.json'),
      )).close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final body = BytesBuilder(copy: false);
      await for (final part in response.timeout(const Duration(seconds: 20))) {
        body.add(part);
        if (body.length > 65536) return null;
      }
      return packageOffer(utf8.decode(body.takeBytes()), await _build());
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> install(UpdateOffer offer, void Function(int) progress) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/guncelleme');
    await _open((await download(offer, dir, progress)).path);
  }

  Future<File> download(
    UpdateOffer offer,
    Directory dir,
    void Function(int) progress,
  ) async {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/Kumanda.apk');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final out = file.openWrite();
    var done = 0;
    final digest = _Digest();
    final hash = sha256.startChunkedConversion(digest);
    try {
      final response = await (await client.getUrl(
        Uri.parse('$address${offer.file}'),
      )).close();
      if (response.statusCode != 200) {
        throw const UpdateFailure('Güncelleme sunucusu yanıt vermedi.');
      }
      await for (final part in response.timeout(const Duration(minutes: 1))) {
        done += part.length;
        if (done > offer.size!) break;
        hash.add(part);
        out.add(part);
        progress(done * 100 ~/ offer.size!);
      }
    } on UpdateFailure {
      rethrow;
    } catch (_) {
      throw const UpdateFailure('İndirme yarıda kesildi; yeniden dene.');
    } finally {
      client.close(force: true);
      await out.close();
    }
    hash.close();
    if (done != offer.size || digest.value.toString() != offer.sha256) {
      file.deleteSync();
      throw const UpdateFailure('İnen dosya doğrulanamadı; kurulmadı.');
    }
    return file;
  }
}

class _Digest implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Reads latest.json for Android; null when nothing in it is newer.
UpdateOffer? packageOffer(String text, int running) {
  final outer = decodeLine(text);
  final m = decodeLine(outer?['manifest'] as String? ?? '');
  if (m == null || m['app'] != 'kumanda-android') return null;
  final build = m['build'], version = m['version'], files = m['files'];
  final f = files is Json ? files['android-apk'] : null;
  if (build is! int || build <= running || version is! String || f is! Json) {
    return null;
  }
  final name = f['name'], sum = f['sha256'], size = f['size'];
  if (name is! String ||
      !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,120}$').hasMatch(name)) {
    return null;
  }
  if (sum is! String ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(sum) ||
      size is! int ||
      size <= 0) {
    return null;
  }
  return UpdateOffer(version, m['notes'] as String? ?? '', name, sum, size);
}
