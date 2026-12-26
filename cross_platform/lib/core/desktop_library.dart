import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';

import 'media_cast.dart';
import 'media_server.dart';

/// Extensions the TV's player takes from the computer as they are.
const desktopImageTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
};
const desktopVideoTypes = {
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mov': 'video/mp4',
  'mkv': 'video/x-matroska',
  'webm': 'video/webm',
  'avi': 'video/x-msvideo',
  'ts': 'video/mp2t',
};

/// The source for a file on disk, or null when the TV would not open it.
CastSource? desktopSource(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return null;
  final extension = path.substring(dot + 1).toLowerCase();
  final name = path.split(RegExp(r'[\\/]')).last;
  final image = desktopImageTypes[extension];
  final video = desktopVideoTypes[extension];
  if (image == null && video == null) return null;
  return CastSource(
    uri: path,
    video: video != null,
    mime: image ?? video!,
    name: name,
  );
}

/// Newest first, at most [limit] entries, from [folders] and below.
List<String> scanFolders(List<String> folders, {int limit = 3000}) {
  final found = <(String, DateTime)>[];
  for (final folder in folders) {
    final directory = Directory(folder);
    if (!directory.existsSync()) continue;
    try {
      for (final entity in directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File || desktopSource(entity.path) == null) continue;
        final name = entity.path.split(RegExp(r'[\\/]')).last;
        if (name.startsWith('.')) continue;
        found.add((entity.path, entity.statSync().modified));
        if (found.length >= limit * 2) break;
      }
    } on FileSystemException {
      // A folder the user cannot read is skipped.
    }
  }
  found.sort((a, b) => b.$2.compareTo(a.$2));
  return found.take(limit).map((e) => e.$1).toList();
}

/// Windows: the Pictures and Videos folders and the system file dialog. Files
/// stay where they are; the TV reads them through the phone-style server.
class DesktopLibrary extends MediaLibrary {
  DesktopLibrary({this.roots});

  /// Folders to list; the user's Pictures and Videos when not given.
  final List<String>? roots;

  List<String> get folders {
    final given = roots;
    if (given != null) return given;
    final home =
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    return [
      '$home${Platform.pathSeparator}Pictures',
      '$home${Platform.pathSeparator}Videos',
    ];
  }

  @override
  Future<String> access() async => 'full';
  @override
  Future<String> request() async => 'full';

  @override
  Future<List<CastSource>> list() async {
    final roots = folders;
    final paths = await Isolate.run(() => scanFolders(roots));
    return paths.map(desktopSource).whereType<CastSource>().toList();
  }

  @override
  Future<List<CastSource>> pick() async {
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: 'Fotoğraf ve video',
          extensions: [...desktopImageTypes.keys, ...desktopVideoTypes.keys],
        ),
      ],
    );
    return files
        .map((f) => desktopSource(f.path))
        .whereType<CastSource>()
        .toList();
  }

  @override
  Future<Uint8List?> thumbnail(String uri, {int size = 240}) async {
    if (desktopSource(uri)?.video != false) return null;
    try {
      final codec = await ui.instantiateImageCodec(
        await File(uri).readAsBytes(),
        targetWidth: size,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// JPEG and PNG go to the TV as they are; nothing else is listed.
  @override
  Future<Uint8List?> prepareImage(String uri) async => null;

  @override
  MediaReader reader(String uri) => FileReader(File(uri));
}

/// Reads a file on disk in place.
class FileReader implements MediaReader {
  FileReader(this.file);
  final File file;
  Future<RandomAccessFile>? _open;
  Future<void> _queue = Future.value();

  @override
  Future<int> size() => file.length();

  /// The TV often reads two ranges at once; positioned reads are taken in
  /// turn so one never moves the other's position.
  @override
  Future<Uint8List> read(int offset, int length) {
    final result = _queue.then((_) async {
      final handle = await (_open ??= file.open());
      await handle.setPosition(offset);
      return handle.read(length);
    });
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }
}
