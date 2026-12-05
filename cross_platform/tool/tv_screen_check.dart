// Native check of the second-screen web view, without the app UI. Not part of release builds.
// Run a debug build with KUMANDA_TV_SCREEN_TEST=1 on a Mac with one display; pages come from
// a local test server (TV_SCREEN_BASE, default http://127.0.0.1:8765/).
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lg_kumanda/core/tv_screen.dart';
import 'package:lg_kumanda/core/web_video.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('TV ekranı denetimi'))),
    ),
  );
  final base = Uri.parse(
    Platform.environment['TV_SCREEN_BASE'] ?? 'http://127.0.0.1:8765/',
  );
  final screen = TVScreen.shared;
  Future<void> step(String name, [int seconds = 4]) async {
    print('STEP $name');
    await Future<void>.delayed(Duration(seconds: seconds));
  }

  await screen.start();
  print('DISPLAY ${screen.display}');
  screen.setEnabled(true);
  await screen.show(base.resolve('article.html'));
  await step('article');
  await screen.scroll(0.6);
  await step('scrolled', 2);
  final page = base.resolve('video.html');
  await screen.show(page);
  await step('video-page', 3);
  await screen.play(
    WebVideo.parse({'url': base.resolve('video.mp4').toString()}),
    page: page,
  );
  await step('playing', 5);
  print(
    'VIDEO ${screen.video?.position} / ${screen.video?.duration} playing=${screen.video?.playing}',
  );
  await screen.toggle();
  await step('paused', 2);
  print(
    'VIDEO ${screen.video?.position} / ${screen.video?.duration} playing=${screen.video?.playing}',
  );
  await screen.seek(10);
  await step('seeked', 2);
  print(
    'VIDEO ${screen.video?.position} / ${screen.video?.duration} playing=${screen.video?.playing}',
  );
  await screen.stopVideo();
  await step('back-to-page', 3);
  await screen.play(null, page: page);
  await step('in-page', 4);
  print(
    'VIDEO inPage=${screen.video?.inPage} ${screen.video?.position} playing=${screen.video?.playing}',
  );
  await screen.stopVideo();
  await screen.close();
  await step('idle', 2);
  print('DONE');
  exit(0);
}
