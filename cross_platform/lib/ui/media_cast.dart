import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/media_cast.dart';
import '../core/tv_client.dart';

/// "Fotoğraf ve video": the phone's gallery and picked files, shown on the TV
/// with one tap, straight from where they are.
class MediaCastPage extends StatefulWidget {
  const MediaCastPage({super.key, required this.client, this.cast});
  final TVClient client;
  final MediaCast? cast;
  @override
  State<MediaCastPage> createState() => _MediaCastPageState();
}

class _MediaCastPageState extends State<MediaCastPage> {
  late final MediaCast cast = widget.cast ?? MediaCast();
  String access = 'unknown';
  List<CastSource> gallery = [], files = [];
  bool loading = true;
  final _thumbs = <String, Uint8List?>{};

  String? get host => widget.client.selected?.host;

  @override
  void initState() {
    super.initState();
    cast.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    cast.removeListener(_changed);
    if (widget.cast == null) cast.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final error = cast.error;
    if (error != null) {
      cast.clearError();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _load({bool ask = true}) async {
    try {
      var state = await cast.library.access();
      if (state == 'denied' && ask) state = await cast.library.request();
      final list = state == 'denied'
          ? <CastSource>[]
          : await cast.library.list();
      if (!mounted) return;
      setState(() {
        access = state;
        gallery = list;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Uint8List?> _thumb(String uri) async {
    if (_thumbs.containsKey(uri)) return _thumbs[uri];
    var bytes = await cast.library.thumbnail(uri).catchError((_) => null);
    if (bytes != null && bytes.isEmpty) bytes = null;
    _thumbs[uri] = bytes;
    while (_thumbs.length > 400) {
      _thumbs.remove(_thumbs.keys.first);
    }
    return bytes;
  }

  Future<void> _pick() async {
    final picked = await cast.library.pick();
    if (!mounted || picked.isEmpty) return;
    setState(() {
      for (final item in picked) {
        if (!files.contains(item)) files.add(item);
      }
    });
    unawaited(cast.show(files.indexOf(picked.first), files, host));
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Fotoğraf ve video'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Fotoğraflar'),
            Tab(text: 'Dosyalar'),
          ],
        ),
      ),
      body: TabBarView(children: [_gallery(context), _files(context)]),
      bottomNavigationBar: cast.currentItem == null ? null : _controls(context),
    ),
  );

  Widget _gallery(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (access == 'denied') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Fotoğraflarını TV’de göstermek için Kumanda’nın fotoğraf ve videolara erişmesine izin ver.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _load(),
                child: const Text('İzin ver'),
              ),
              const SizedBox(height: 8),
              const Text('Ya da Dosyalar sekmesinden bir dosya seç.'),
            ],
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        if (access == 'partial')
          SliverToBoxAdapter(
            child: ListTile(
              dense: true,
              title: const Text('Yalnızca seçtiğin fotoğraflar görünüyor.'),
              trailing: TextButton(
                onPressed: () async {
                  await cast.library.request();
                  await _load(ask: false);
                },
                child: const Text('Değiştir'),
              ),
            ),
          ),
        if (gallery.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: Text('Fotoğraf veya video yok.')),
            ),
          ),
        SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: gallery.length,
          itemBuilder: (context, index) {
            final item = gallery[index];
            return _Tile(
              key: ValueKey(item.uri),
              item: item,
              thumb: _thumb,
              selected: cast.currentItem == item,
              onTap: () => cast.show(index, gallery, host),
            );
          },
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Dokunduğun fotoğraf veya video TV’de açılır. TV açık ve telefonla aynı Wi-Fi ağında olmalı; gönderirken Kumanda’yı açık tut.',
            ),
          ),
        ),
      ],
    );
  }

  Widget _files(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      FilledButton.icon(
        key: const ValueKey('castFiles'),
        onPressed: _pick,
        icon: const Icon(Icons.folder_open),
        label: const Text('Dosyalardan seç'),
      ),
      const SizedBox(height: 8),
      for (final (index, item) in files.indexed)
        Card(
          child: ListTile(
            leading: SizedBox(
              width: 56,
              height: 56,
              child: _Tile(item: item, thumb: _thumb, selected: false),
            ),
            title: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: cast.currentItem == item ? const Icon(Icons.tv) : null,
            onTap: () => cast.show(index, files, host),
            onLongPress: () => setState(() {
              if (cast.currentItem == item) cast.stop();
              files.removeAt(index);
            }),
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'Dosyalar kopyalanmadan, bulundukları yerden gönderilir. Listeden çıkarmak için basılı tut.',
      ),
    ],
  );

  Widget _controls(BuildContext context) {
    final item = cast.currentItem!;
    String clock(double s) {
      final t = s.isFinite ? s.round() : 0;
      final mm = (t ~/ 60 % 60).toString().padLeft(2, '0');
      final ss = (t % 60).toString().padLeft(2, '0');
      return t >= 3600 ? '${t ~/ 3600}:$mm:$ss' : '${t ~/ 60}:$ss';
    }

    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (cast.sending)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      cast.sending
                          ? 'TV’ye gönderiliyor…'
                          : 'TV’de: ${item.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (!item.video && cast.items.length > 1) ...[
                    const Text('Slayt'),
                    Switch(value: cast.slideshow, onChanged: cast.setSlideshow),
                  ],
                ],
              ),
              if (item.video) ...[
                Slider(
                  value: cast.duration > 0
                      ? cast.position.clamp(0, cast.duration)
                      : 0,
                  max: cast.duration > 0 ? cast.duration : 1,
                  onChanged: cast.duration > 0 ? (v) => cast.seek(v) : null,
                ),
                Row(
                  children: [
                    Text(clock(cast.position)),
                    const Spacer(),
                    Text(clock(cast.duration)),
                  ],
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Önceki',
                    onPressed: cast.items.length > 1 ? cast.previous : null,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  if (item.video) ...[
                    IconButton(
                      tooltip: '10 sn geri',
                      onPressed: cast.duration > 0
                          ? () => cast.seek(cast.position - 10)
                          : null,
                      icon: const Icon(Icons.replay_10),
                    ),
                    IconButton.filled(
                      tooltip: cast.playing ? 'Duraklat' : 'Oynat',
                      onPressed: cast.sending ? null : cast.toggle,
                      icon: Icon(cast.playing ? Icons.pause : Icons.play_arrow),
                    ),
                    IconButton(
                      tooltip: '30 sn ileri',
                      onPressed: cast.duration > 0
                          ? () => cast.seek(cast.position + 30)
                          : null,
                      icon: const Icon(Icons.forward_30),
                    ),
                  ],
                  IconButton(
                    tooltip: 'Sonraki',
                    onPressed: cast.items.length > 1 ? cast.next : null,
                    icon: const Icon(Icons.skip_next),
                  ),
                  IconButton(
                    tooltip: 'Durdur',
                    onPressed: cast.stop,
                    icon: const Icon(Icons.stop),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.item,
    required this.thumb,
    required this.selected,
    this.onTap,
  });
  final CastSource item;
  final Future<Uint8List?> Function(String uri) thumb;
  final bool selected;
  final VoidCallback? onTap;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  Uint8List? bytes;

  @override
  void initState() {
    super.initState();
    widget.thumb(widget.item.uri).then((b) {
      if (mounted) setState(() => bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final minutes = item.duration.inMinutes;
    final seconds = (item.duration.inSeconds % 60).toString().padLeft(2, '0');
    return Semantics(
      button: widget.onTap != null,
      label: item.video ? 'Video' : 'Fotoğraf',
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            if (bytes != null)
              Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true),
            if (item.video)
              Positioned(
                right: 4,
                bottom: 4,
                child: Text(
                  item.duration > Duration.zero ? '$minutes:$seconds' : '▶',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    shadows: [Shadow(blurRadius: 2)],
                  ),
                ),
              ),
            if (widget.selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 4,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
