import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/protocol.dart';
import '../core/tv_screen.dart';
import '../core/web_video.dart';
import '../core/tv_client.dart';
import 'keyboard.dart';

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key, required this.client});
  final TVClient client;
  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  final address = TextEditingController();
  InAppWebViewController? controller;
  WebViewEnvironment? environment;
  Uri? initial;
  String? failure, lastSent;
  bool sending = false, webViewReady = !Platform.isWindows;
  double progress = 0;
  final videos = <String, WebVideo>{};
  bool videoSheetOpen = false;
  Timer? mirrorTimer;
  Directory? temporaryData;
  final screen = TVScreen.shared;
  bool wasShowing = false;
  double? lastScrollY;
  double scrollRemainder = 0;
  static const pixelsPerScrollStep = 100.0;
  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) unawaited(_prepareWindows());
    wasShowing = screen.showing;
    screen.addListener(_screenChanged);
    unawaited(screen.start());
  }

  /// A second screen that appears while a page is open picks the page up.
  void _screenChanged() {
    final showing = screen.showing;
    if (showing == wasShowing) return;
    wasShowing = showing;
    if (showing && lastSent != null) {
      unawaited(screen.show(Uri.parse(lastSent!)));
    }
  }

  /// Without a second screen the TV browser scrolls along, one wheel step per 100 px.
  void followScroll(double y) {
    final last = lastScrollY;
    lastScrollY = y;
    if (last == null || !widget.client.pointerReady) return;
    final steps = scrollSteps(y - last);
    for (var i = 0; i < steps.abs().clamp(0, 12); i++) {
      widget.client.pointer('type:scroll\ndx:0\ndy:${steps > 0 ? 1 : -1}\n\n');
    }
  }

  int scrollSteps(double moved) {
    scrollRemainder += moved;
    final steps = (scrollRemainder / pixelsPerScrollStep).truncate();
    scrollRemainder -= steps * pixelsPerScrollStep;
    return steps;
  }

  Future<void> showVideos() async {
    if (videoSheetOpen || !mounted) return;
    videoSheetOpen = true;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('TV’de video aç · deneysel'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'TV oynatıcısı her siteyi, oturum gerektiren bağlantıyı veya video biçimini desteklemez. Açılamazsa TV tarayıcısındaki dokunmatik denetimini kullan.',
                ),
                const SizedBox(height: 16),
                if (videos.isEmpty)
                  const Text(
                    'Video kaynağı henüz bulunamadı. Sayfada videoya dokunup yeniden dene.',
                  ),
                for (final video in videos.values)
                  ListTile(
                    title: Text(video.title),
                    subtitle: Text('${video.url.host} · ${video.mime}'),
                    trailing: const Icon(Icons.play_circle_outline),
                    onTap: () async {
                      if (screen.showing) {
                        Navigator.pop(context);
                        await screen.play(
                          video,
                          page: lastSent == null ? null : Uri.parse(lastSent!),
                        );
                        return;
                      }
                      try {
                        await widget.client.request(
                          'media.viewer/open',
                          video.payload,
                        );
                        if (context.mounted) Navigator.pop(context);
                      } catch (_) {
                        if (context.mounted) Navigator.pop(context);
                        widget.client.reportError(
                          'TV videoyu açamadı. TV tarayıcısındaki dokunmatik denetimini dene.',
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
    videoSheetOpen = false;
  }

  Future<void> _prepareWindows() async {
    try {
      if (await WebViewEnvironment.getAvailableVersion() == null) {
        throw StateError('WebView2 Runtime gerekiyor.');
      }
      temporaryData = await Directory.systemTemp.createTemp('lgkumanda-web-');
      final env = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: temporaryData!.path,
        ),
      );
      if (!mounted) {
        await env.dispose();
        return;
      }
      setState(() {
        environment = env;
        webViewReady = true;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => failure = 'Tarayıcı açılamadı. Windows için Microsoft Edge WebView2 Runtime kurulu olmalı. TV’ye adres göndermeyi kullanabilirsin.',
        );
      }
    }
  }

  @override
  void dispose() {
    address.dispose();
    mirrorTimer?.cancel();
    screen.removeListener(_screenChanged);
    if (screen.showing) unawaited(screen.close());
    // WebView2 owns this temporary directory until its native view has closed.
    if (environment != null) unawaited(environment!.dispose());
    super.dispose();
  }

  Future<void> open() async {
    if (sending) return;
    setState(() {
      sending = true;
      failure = null;
    });
    try {
      final target = browserTarget(address.text);
      if (screen.showing) {
        await screen.show(target);
      } else {
        await widget.client.openBrowser(target);
      }
      if (!mounted) return;
      lastSent = target.toString();
      if (controller != null) {
        await controller!.loadUrl(
          urlRequest: URLRequest(url: WebUri.uri(target)),
        );
      } else {
        setState(() => initial = target);
      }
      if (mounted) FocusScope.of(context).unfocus();
    } catch (e) {
      if (mounted) {
        setState(() => failure = e.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void mirror(WebUri? url) {
    if (url == null ||
        !['http', 'https'].contains(url.scheme) ||
        url.userInfo.isNotEmpty ||
        url.toString() == lastSent) {
      return;
    }
    mirrorTimer?.cancel();
    lastScrollY = null;
    scrollRemainder = 0;
    mirrorTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        if (screen.showing) {
          await screen.show(Uri.parse(url.toString()));
        } else {
          await widget.client.openBrowser(Uri.parse(url.toString()));
        }
        if (mounted) {
          setState(() {
            lastSent = url.toString();
            address.text = lastSent!;
            failure = null;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(
            () => failure = 'Sayfa TV’de açılamadı. TV bağlantısını kontrol et ve adresi yeniden gönder.',
          );
        }
      }
    });
  }

  Future<void> touchPad() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => AnimatedBuilder(
        animation: widget.client,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'TV’de dokunmatik',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'TV’deki oynat düğmesini veya doğrulama kutusunu hedefle ve tıkla. Telefonda yapılan doğrulama TV’ye aktarılmaz.',
              ),
              const SizedBox(height: 16),
              TouchPad(client: widget.client, forceMouse: true),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.client, screen]),
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('TV’de web'),
        actions: [
          IconButton(
            tooltip: 'TV’de dokunmatik',
            onPressed: widget.client.pointerReady ? touchPad : null,
            icon: const Icon(Icons.mouse_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: address,
                          keyboardType: TextInputType.webSearch,
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => open(),
                          decoration: const InputDecoration(
                            labelText: 'Adres veya Google araması',
                            hintText: 'example.com',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'TV’de aç',
                        onPressed:
                            sending ||
                                !(widget.client.connected || screen.showing)
                            ? null
                            : open,
                        icon: sending
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send),
                      ),
                    ],
                  ),
                  if (screen.display != null)
                    SwitchListTile(
                      key: const ValueKey('tvScreenSwitch'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.connected_tv),
                      title: Text('Sayfayı TV ekranında göster'),
                      subtitle: Text(
                        '${screen.display} ikinci ekran olarak bağlı. Burada açtığın sayfa ve videolar orada görünür.',
                      ),
                      value: screen.enabled,
                      onChanged: screen.setEnabled,
                    ),
                  if (failure != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        failure!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (initial == null)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    Text(
                      'Bağlantıyı burada seç, TV’de aç',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Sayfa hem bu cihazda hem TV’de açılır. Burada dokunduğun bağlantılar TV’ye adres olarak gönderilir. Ekran yansıtma yapılmaz; oturumlar ve sayfa içi tıklamalar paylaşılmaz.',
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Video oynatma ve güvenlik doğrulamaları için TV’de dokunmatik panelini kullan. Videonun çalışması sitenin TV tarayıcısıyla uyumuna bağlıdır.',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      Platform.isMacOS
                          ? 'TV’yi AirPlay ile ayrı ekran olarak bağlarsan (Denetim Merkezi → Ekran Yansıtma → TV, “Ayrı ekran olarak kullan”) sayfa TV’de tam ekran açılır; videolar TV’de oynar ve buradan yönetilir.'
                          : Platform.isAndroid
                          ? 'Telefonu TV’ye kablosuz ekran olarak bağlarsan (Ekran paylaşımı / Smart View / Yayınla) sayfa TV’de tam ekran açılır; videolar TV’de oynar ve buradan yönetilir.'
                          : 'Ekran yansıtma kullanılmaz; sayfa TV’nin kendi tarayıcısında açılır.',
                    ),
                    const Divider(height: 32),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Deneysel işaretçisiz web gezinmesi'),
                      subtitle: const Text(
                        'Kumandanın yön tuşları sayfadaki öğeleri işaretler. Son Claude oturumundan taşınmıştır; her sitede ve iframe oynatıcısında doğrulanmamıştır.',
                      ),
                      value: widget.client.webFocusEnabled,
                      onChanged: widget.client.setWebFocus,
                    ),
                  ],
                ),
              )
            else ...[
              if (progress < 1) LinearProgressIndicator(value: progress),
              Expanded(
                child: !webViewReady
                    ? const Center(child: Text('Yerel tarayıcı hazırlanıyor…'))
                    : InAppWebView(
                        webViewEnvironment: environment,
                        initialUrlRequest: URLRequest(
                          url: WebUri.uri(initial!),
                        ),
                        initialSettings: InAppWebViewSettings(
                          incognito: true,
                          userAgent: webOSBrowserUserAgent,
                          preferredContentMode:
                              UserPreferredContentMode.DESKTOP,
                          useShouldOverrideUrlLoading: true,
                          javaScriptCanOpenWindowsAutomatically: false,
                          supportMultipleWindows: false,
                          mediaPlaybackRequiresUserGesture: true,
                        ),
                        initialUserScripts: UnmodifiableListView([
                          UserScript(
                            source: widget.client.videoDiscoveryScript,
                            injectionTime:
                                UserScriptInjectionTime.AT_DOCUMENT_START,
                            forMainFrameOnly: false,
                          ),
                        ]),
                        onWebViewCreated: (c) {
                          controller = c;
                          c.addJavaScriptHandler(
                            handlerName: 'videoSource',
                            callback: (args) {
                              final video = args.isEmpty
                                  ? null
                                  : WebVideo.parse(args.first);
                              if (mounted &&
                                  video != null &&
                                  (videos.length < 32 ||
                                      videos.containsKey(
                                        video.url.toString(),
                                      ))) {
                                setState(
                                  () => videos[video.url.toString()] = video,
                                );
                              }
                              return null;
                            },
                          );
                          c.addJavaScriptHandler(
                            handlerName: 'pageScroll',
                            callback: (args) {
                              final value = args.isEmpty ? null : args.first;
                              if (value is! Map) return null;
                              final r = (value['r'] as num?)?.toDouble();
                              final y = (value['y'] as num?)?.toDouble();
                              if (screen.showing && r != null) {
                                unawaited(screen.scroll(r));
                              } else if (!screen.showing && y != null) {
                                followScroll(y);
                              }
                              return null;
                            },
                          );
                          c.addJavaScriptHandler(
                            handlerName: 'tvMedia',
                            callback: (args) {
                              if (screen.showing) {
                                final pressed = args.isEmpty
                                    ? null
                                    : WebVideo.parse(args.first);
                                unawaited(
                                  screen.play(
                                    TVScreen.pick(pressed, videos.values),
                                    page: lastSent == null
                                        ? null
                                        : Uri.parse(lastSent!),
                                  ),
                                );
                              } else if (!videoSheetOpen) {
                                unawaited(
                                  videos.isEmpty ? touchPad() : showVideos(),
                                );
                              }
                              return null;
                            },
                          );
                        },
                        shouldOverrideUrlLoading: (_, action) async =>
                            [
                                  'http',
                                  'https',
                                ].contains(action.request.url?.scheme) &&
                                (action.request.url?.userInfo.isEmpty ?? true)
                            ? NavigationActionPolicy.ALLOW
                            : NavigationActionPolicy.CANCEL,
                        onLoadStart: (_, url) {
                          if (mounted) setState(videos.clear);
                          mirror(url);
                        },
                        onUpdateVisitedHistory: (_, url, _) => mirror(url),
                        onProgressChanged: (_, value) {
                          if (mounted) setState(() => progress = value / 100);
                        },
                        onReceivedError: (_, request, _) {
                          if (request.isForMainFrame == true && mounted) {
                            setState(
                              () => failure = 'Sayfa bu cihazda yüklenemedi. Adresi ve internet bağlantını kontrol et.',
                            );
                          }
                        },
                      ),
              ),
              if (screen.showing && screen.video != null)
                TVScreenVideoBar(screen: screen)
              else
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Bu cihazda geri',
                        onPressed: () => controller?.goBack(),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      IconButton(
                        tooltip: 'Bu cihazda ileri',
                        onPressed: () => controller?.goForward(),
                        icon: const Icon(Icons.arrow_forward),
                      ),
                      if (!screen.showing) ...[
                        IconButton(
                          tooltip: 'TV sayfasını yukarı kaydır',
                          onPressed: widget.client.pointerReady
                              ? () => widget.client.run(
                                  () => widget.client.key('UP'),
                                )
                              : null,
                          icon: const Icon(Icons.keyboard_arrow_up),
                        ),
                        IconButton(
                          tooltip: 'TV sayfasını aşağı kaydır',
                          onPressed: widget.client.pointerReady
                              ? () => widget.client.run(
                                  () => widget.client.key('DOWN'),
                                )
                              : null,
                          icon: const Icon(Icons.keyboard_arrow_down),
                        ),
                      ],
                      TextButton.icon(
                        onPressed: showVideos,
                        icon: const Icon(Icons.video_library_outlined),
                        label: Text('Videolar (${videos.length})'),
                      ),
                      if (!screen.showing)
                        TextButton.icon(
                          onPressed: widget.client.pointerReady
                              ? touchPad
                              : null,
                          icon: const Icon(Icons.mouse_outlined),
                          label: const Text('TV’de dokunmatik'),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Controls for the video playing on the TV screen.
class TVScreenVideoBar extends StatelessWidget {
  const TVScreenVideoBar({super.key, required this.screen});
  final TVScreen screen;

  static String time(double seconds) {
    final s = seconds.isFinite ? seconds.floor() : 0;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
    return '${h > 0 ? '$h:' : ''}$mm:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final video = screen.video!;
    final live = video.duration <= 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (video.failed)
            Text(
              'TV bu videoyu oynatamadı. Sayfadaki oynatıcıyı denemek için kapatıp videoya yeniden dokun.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          else
            Row(
              children:
                  [
                      Text(time(video.position)),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: live
                              ? null
                              : (video.position / video.duration).clamp(
                                  0.0,
                                  1.0,
                                ),
                        ),
                      ),
                      Text(
                        live
                            ? (video.inPage ? 'Sayfada' : 'Canlı')
                            : time(video.duration),
                      ),
                    ].expand((w) => [w, const SizedBox(width: 8)]).toList()
                    ..removeLast(),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '10 sn geri',
                onPressed: () => screen.seek(-10),
                icon: const Icon(Icons.replay_10),
              ),
              IconButton.filled(
                key: const ValueKey('tvVideoToggle'),
                tooltip: video.playing ? 'Duraklat' : 'Oynat',
                onPressed: screen.toggle,
                icon: Icon(video.playing ? Icons.pause : Icons.play_arrow),
              ),
              IconButton(
                tooltip: '10 sn ileri',
                onPressed: () => screen.seek(10),
                icon: const Icon(Icons.forward_10),
              ),
              const SizedBox(width: 16),
              TextButton.icon(
                key: const ValueKey('tvVideoClose'),
                onPressed: screen.stopVideo,
                icon: const Icon(Icons.close),
                label: const Text('Sayfaya dön'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
