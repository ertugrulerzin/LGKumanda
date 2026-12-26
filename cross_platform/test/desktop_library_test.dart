import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/desktop_library.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('kumanda'));
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'only files the TV opens are listed, newest first, from subfolders',
    () async {
      final older = File('${root.path}/Tatil/eski.JPG')
        ..createSync(recursive: true);
      older.setLastModifiedSync(DateTime(2024));
      File('${root.path}/yeni.mov').createSync();
      File('${root.path}/not.txt').createSync();
      File('${root.path}/foto.heic').createSync();
      File('${root.path}/.gizli.jpg').createSync();
      final list = await DesktopLibrary(roots: [root.path, '${root.path}/yok'])
          .list();
      expect(list.map((s) => s.name), ['yeni.mov', 'eski.JPG']);
      expect(list.first.video, isTrue);
      expect(list.first.mime, 'video/mp4');
      expect(list.last.mime, 'image/jpeg');
    },
  );

  test('files are read in place, ranges taken in turn', () async {
    final file = File('${root.path}/v.mp4')
      ..writeAsBytesSync(
        Uint8List.fromList(List.generate(1000, (i) => i % 256)),
      );
    final reader = FileReader(file);
    expect(await reader.size(), 1000);
    final parts = await Future.wait([
      reader.read(100, 10),
      reader.read(900, 10),
      reader.read(0, 5),
    ]);
    expect(parts[0], List.generate(10, (i) => 100 + i));
    expect(parts[1], List.generate(10, (i) => (900 + i) % 256));
    expect(parts[2], [0, 1, 2, 3, 4]);
  });
}
