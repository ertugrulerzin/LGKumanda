import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lg_kumanda/core/tv_screen.dart';
import 'package:lg_kumanda/core/web_video.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/tvscreen');
  late List<MethodCall> calls;
  String? display;
  dynamic evalResult;

  setUp(() {
    calls = [];
    display = 'LG TV';
    evalResult = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'display') return display;
          if (call.method == 'eval') return evalResult;
          return true;
        });
  });

  Future<TVScreen> started({bool enabled = true}) async {
    final screen = TVScreen(channel: channel, supported: true);
    await screen.start();
    screen.setEnabled(enabled);
    calls.clear();
    return screen;
  }

  test(
    'nothing goes to the TV without a second screen or when turned off',
    () async {
      display = null;
      final none = await started();
      await none.show(Uri.parse('https://example.com/'));
      expect(calls, isEmpty);
      display = 'LG TV';
      final off = await started(enabled: false);
      await off.show(Uri.parse('https://example.com/'));
      await off.scroll(0.5);
      expect(calls, isEmpty);
    },
  );

  test('a page is opened once; a fragment change does not reload it', () async {
    final screen = await started();
    await screen.show(Uri.parse('https://example.com/a'));
    await screen.show(Uri.parse('https://example.com/a#part'));
    await screen.show(Uri.parse('javascript:alert(1)'));
    expect(calls.map((c) => c.method), ['open']);
    expect(calls.single.arguments['url'], 'https://example.com/a');
    expect(calls.single.arguments['script'], TVScreen.quietScript);
    await screen.show(Uri.parse('https://example.com/b'));
    expect(calls.length, 2);
  });

  test('scroll position is clamped and only sent while a page shows', () async {
    final screen = await started();
    await screen.scroll(0.5);
    expect(calls, isEmpty);
    await screen.show(Uri.parse('https://example.com/'));
    await screen.scroll(3);
    expect(calls.last.arguments['js'], contains('1.0000*'));
    expect(TVScreen.scrollScript(double.nan), contains('0.0000*'));
  });

  test(
    'a pressed video plays on the TV and the page comes back after it',
    () async {
      final screen = await started();
      final page = Uri.parse('https://example.com/watch');
      await screen.show(page);
      final video = WebVideo.parse({'url': 'https://cdn.example.com/v.m3u8'});
      await screen.play(video, page: page);
      expect(calls.last.method, 'html');
      expect(calls.last.arguments['baseUrl'], page.toString());
      expect(
        calls.last.arguments['html'],
        contains('"https://cdn.example.com/v.m3u8"'),
      );
      expect(screen.video?.inPage, isFalse);
      await screen.stopVideo();
      expect(screen.video, isNull);
      expect(calls.last.method, 'open');
      expect(calls.last.arguments['url'], page.toString());
      await screen.close();
    },
  );

  test('a video without an address plays inside the TV page', () async {
    final screen = await started();
    await screen.show(Uri.parse('https://example.com/'));
    await screen.play(null);
    expect(calls.last.arguments['js'], TVScreen.playInPage);
    expect(screen.video?.inPage, isTrue);
    await screen.stopVideo();
    expect(calls.last.arguments['js'], TVScreen.pauseAll);
  });

  test('the video page never puts the address into markup', () {
    final html = TVScreen.videoPage(
      Uri.parse('https://e.com/v.mp4?a="</script><b>'),
    );
    expect(html, isNot(contains('</script><b>')));
  });

  test('losing the screen drops the page and the video', () async {
    final screen = await started();
    await screen.show(Uri.parse('https://example.com/'));
    await screen.play(null);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('display')),
          (_) {},
        );
    expect(screen.display, isNull);
    expect(screen.video, isNull);
    expect(screen.showing, isFalse);
  });

  test('pick prefers the pressed video, then the newest stream', () {
    final mp4 = WebVideo.parse({'url': 'https://e.com/a.mp4'})!;
    final hls = WebVideo.parse({'url': 'https://e.com/b.m3u8'})!;
    final mp4b = WebVideo.parse({'url': 'https://e.com/c.mp4'})!;
    expect(TVScreen.pick(mp4, [hls]), mp4);
    expect(TVScreen.pick(null, [mp4, hls, mp4b]), hls);
    expect(TVScreen.pick(null, [mp4, mp4b]), mp4b);
    expect(TVScreen.pick(null, []), isNull);
  });

  test('video state reports are read defensively', () {
    final video = TVScreenVideo(inPage: false);
    expect(video.update(null), isFalse);
    expect(video.update('not json'), isFalse);
    expect(video.update('{"p": 3.5, "d": 30, "paused": true, "e": 0}'), isTrue);
    expect(video.position, 3.5);
    expect(video.playing, isFalse);
    expect(
      video.update('{"p": 3.5, "d": 30, "paused": true, "e": 0}'),
      isFalse,
    );
    expect(video.update('{"e": 1}'), isTrue);
    expect(video.failed, isTrue);
  });
}
