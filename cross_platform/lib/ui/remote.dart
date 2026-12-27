import 'package:material_ui/material_ui.dart';

import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../core/android_tv/box_client.dart';
import '../core/protocol.dart';
import '../core/storage.dart';
import '../core/tv_client.dart';
import '../core/tv_screen.dart';
import 'box_setup.dart';
import 'browser.dart';
import 'devices.dart';
import 'shell.dart';
import 'box_remote.dart';
import 'keyboard.dart';
import 'remote_style.dart';

class RemotePage extends StatefulWidget {
  const RemotePage({
    super.key,
    required this.client,
    required this.openDevices,
  });
  final TVClient client;
  final VoidCallback openDevices;
  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> {
  String? target, _foreground;
  BoxClient? get box => BoxClient.shared;
  @override
  void initState() {
    super.initState();
    widget.client.addListener(_follow);
    box?.addListener(_boxChanged);
    _follow(initial: true);
  }

  @override
  void dispose() {
    widget.client.removeListener(_follow);
    box?.removeListener(_boxChanged);
    super.dispose();
  }

  void _follow({bool initial = false}) {
    if (!initial && _foreground == widget.client.foreground) return;
    _foreground = widget.client.foreground;
    final linked = box?.boxForForeground(_foreground);
    if (linked != null) {
      box?.suspended = false;
      box?.select(linked.id);
    }
    if (initial) {
      target = linked?.id;
    } else if (mounted) {
      setState(() => target = linked?.id);
    }
  }

  void _boxChanged() {
    if (!mounted) return;
    if (target != null && !box!.pairedBoxes.any((b) => b.id == target)) {
      target = null;
    }
    setState(() {});
  }

  Future<void> _setup({String? id, bool adding = false}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => BoxSetupPage(
          box: box!,
          client: widget.client,
          boxID: id,
          adding: adding,
        ),
      ),
    );
    if (!mounted) return;
    final linked = box?.boxForForeground(widget.client.foreground);
    if (linked != null) {
      box?.suspended = false;
      box?.select(linked.id);
      setState(() => target = linked.id);
    } else {
      setState(() {});
    }
  }

  void _choose(SavedBox? selected) {
    box?.suspended = selected == null;
    if (selected != null) {
      box?.select(selected.id);
      final input = selected.inputID;
      if (widget.client.connected &&
          input != null &&
          hdmiAppID(input) != widget.client.foreground) {
        widget.client.run(() => widget.client.activate('input', input));
      }
    }
    setState(() => target = selected?.id);
  }

  @override
  Widget build(BuildContext context) {
    final boxes = box;
    if (boxes == null) {
      return TVRemotePage(
        client: widget.client,
        openDevices: widget.openDevices,
      );
    }
    final selected = boxes.pairedBoxes.where((b) => b.id == target).firstOrNull;
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('TV'),
                selected: selected == null,
                onSelected: (_) => _choose(null),
              ),
              for (final item in boxes.pairedBoxes)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: ChoiceChip(
                    key: ValueKey('remoteTarget.${item.id}'),
                    label: Text(item.title(widget.client.inputs)),
                    selected: selected?.id == item.id,
                    onSelected: (_) => _choose(item),
                  ),
                ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('Kutu ekle'),
                onPressed: () => _setup(adding: true),
              ),
            ],
          ),
        ),
        Expanded(
          child: selected == null
              ? TVRemotePage(
                  client: widget.client,
                  openDevices: widget.openDevices,
                )
              : BoxRemotePage(
                  key: ValueKey(selected.id),
                  box: boxes,
                  saved: selected,
                  client: widget.client,
                  openSettings: () => _setup(id: selected.id),
                ),
        ),
      ],
    );
  }
}

class TVRemotePage extends StatefulWidget {
  const TVRemotePage({
    super.key,
    required this.client,
    required this.openDevices,
  });
  final TVClient client;
  final VoidCallback openDevices;
  @override
  State<TVRemotePage> createState() => _TVRemotePageState();
}

class _TVRemotePageState extends State<TVRemotePage> {
  bool touchMode = false;
  TVClient get client => widget.client;
  bool get keysReady =>
      client.connected &&
      (client.pointerReady ||
          BoxClient.shared?.handles(client.foreground) == true);
  void key(String name) => client.run(() => client.key(name));

  String get status {
    if (!client.connected) return client.connectionLabel;
    final fg = client.foreground;
    final input = client.inputs.where((i) => hdmiAppID(i.id) == fg).firstOrNull;
    final app = client.apps.where((a) => a.id == fg).firstOrNull;
    final what = input?.title ?? app?.title;
    return what == null ? 'Açık' : 'Açık · $what';
  }

  @override
  Widget build(BuildContext context) {
    if (client.selected == null) {
      return EmptyState(
        icon: Icons.tv,
        title: 'TV kumandan elinin altında',
        message: 'LG webOS TV’ni ekle. Ses, kanallar, uygulamalar ve telefon klavyesi tek yerde olsun.',
        action: FilledButton.icon(
          onPressed: widget.openDevices,
          icon: const Icon(Icons.add),
          label: const Text('TV ekle'),
        ),
      );
    }
    return Focus(
      key: const ValueKey('remote-keyboard-focus'),
      autofocus: true,
      onKeyEvent: (node, event) {
        if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final name = {
          LogicalKeyboardKey.arrowUp: 'UP',
          LogicalKeyboardKey.arrowDown: 'DOWN',
          LogicalKeyboardKey.arrowLeft: 'LEFT',
          LogicalKeyboardKey.arrowRight: 'RIGHT',
          LogicalKeyboardKey.enter: 'ENTER',
          LogicalKeyboardKey.escape: 'BACK',
        }[event.logicalKey];
        if (name == null || !client.connected || !client.pointerReady) {
          return KeyEventResult.ignored;
        }
        key(name);
        return KeyEventResult.handled;
      },
      child: RemoteBackdrop(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth - 32;
                final pad = (width - 62 * 2 - 20 - 26).clamp(140.0, 212.0);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _header(context),
                    if (client.state == LinkState.disconnected &&
                        !client.waking)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => client.connect(client.selected!),
                            icon: const Icon(Icons.link),
                            label: const Text('TV’ye bağlan'),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _shortcuts(context, width),
                    const SizedBox(height: 12),
                    _cluster(context, pad),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        for (final (i, k) in [
                          ('Geri', Icons.undo, () => key('BACK')),
                          ('Ana ekran', Icons.home_outlined, () => key('HOME')),
                          ('Giriş', Icons.filter_none, () => _inputs(context)),
                          ('Ayarlar', Icons.settings_outlined, _settings),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(
                            child: GlassKey(
                              label: k.$1,
                              icon: k.$2,
                              onPressed: switch (i) {
                                0 || 1 => keysReady ? k.$3 : null,
                                _ => client.connected ? k.$3 : null,
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    _mediaBar(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The TV's name and state, with "Daha fazla" and the power key.
  Widget _header(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
    decoration: glass(24),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            key: const ValueKey('connectionCard'),
            onTap: widget.openDevices,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        client.selected!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.expand_more, size: 20),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: client.connected ? Kumanda.on : Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (client.state == LinkState.connecting ||
            client.state == LinkState.pairing)
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        Tooltip(
          message: 'Daha fazla',
          child: Container(
            width: 46,
            height: 46,
            decoration: glass(0, circle: true),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('remoteMore'),
                customBorder: const CircleBorder(),
                onTap: () => _more(context),
                child: const Icon(Icons.more_horiz),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        _PowerKey(client: client),
      ],
    ),
  );

  /// Favourite apps and inputs as tiles, four across, and a dashed "+" tile.
  Widget _shortcuts(BuildContext context, double width) {
    final side = ((width - 30) / 4).floorToDouble();
    final height = (side * 0.86).roundToDouble();
    Widget tile(Shortcut s) {
      final tint = Kumanda.tint(s);
      final enabled = client.connected;
      return Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: side,
          height: height,
          decoration: glass(18).copyWith(
            gradient: tint == null
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tint.withValues(alpha: 0.55),
                      tint.withValues(alpha: 0.14),
                    ],
                  ),
            border: tint == null
                ? null
                : Border.all(color: tint.withValues(alpha: 0.5)),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey('shortcut.${s.id}'),
              borderRadius: BorderRadius.circular(18),
              onTap: enabled
                  ? () => client.run(() => client.activate(s.kind, s.target))
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Kumanda.shortcutIcon(s), size: 28),
                    const SizedBox(height: 6),
                    Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final add = SizedBox(
      width: side,
      height: height,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('editShortcuts'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => client.shortcuts.isEmpty
              ? ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Uygulamalar veya HDMI / Girişler listesindeki yıldızla kısayol ekle.',
                    ),
                  ),
                )
              : showDialog<void>(
                  context: context,
                  builder: (_) => _ShortcutEditor(client: client),
                ),
          child: CustomPaint(
            painter: _DashedBorder(),
            child: Center(
              child: Icon(
                Icons.add,
                size: 28,
                color: Colors.white.withValues(alpha: 0.6),
                semanticLabel: 'Kısayolları düzenle',
              ),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      height: height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final s in client.shortcuts) ...[
            tile(s),
            const SizedBox(width: 10),
          ],
          add,
        ],
      ),
    );
  }

  /// CH | Tuşlar/Dokunmatik over the pad | SES, all the same height.
  Widget _cluster(BuildContext context, double pad) {
    final panel = pad + 34 + 10 + 24;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Rocker(
          title: 'CH',
          height: panel,
          up: 'Sonraki kanal',
          down: 'Önceki kanal',
          enabled: client.connected,
          onUp: () => client.run(() => client.channel(true)),
          onDown: () => client.run(() => client.channel(false)),
        ),
        const SizedBox(width: 10),
        Container(
          width: pad + 26,
          padding: const EdgeInsets.all(12),
          decoration: glass(26),
          child: Column(
            children: [
              _modeToggle(),
              const SizedBox(height: 10),
              if (touchMode)
                TouchPad(client: client, height: pad, showModes: false)
              else
                _DirectionPad(diameter: pad, enabled: keysReady, press: key),
            ],
          ),
        ),
        const SizedBox(width: 10),
        _Rocker(
          title: 'SES',
          value: client.volume?.toString() ?? '—',
          icon: client.muted ? Icons.volume_off : Icons.volume_up,
          height: panel,
          up: 'Sesi artır',
          down: 'Sesi azalt',
          enabled: client.connected,
          onUp: () => client.run(() async {
            await client.request('audio/volumeUp');
          }),
          onDown: () => client.run(() async {
            await client.request('audio/volumeDown');
          }),
        ),
      ],
    );
  }

  Widget _modeToggle() {
    Widget segment(String title, bool selected, bool value) => Expanded(
      child: GestureDetector(
        onTap: client.connected
            ? () => setState(() => touchMode = value)
            : null,
        child: Semantics(
          button: true,
          selected: selected,
          child: Container(
            height: 30,
            alignment: Alignment.center,
            decoration: selected
                ? BoxDecoration(
                    color: Kumanda.accent.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: Kumanda.accent.withValues(alpha: 0.35),
                    ),
                  )
                : null,
            child: Text(
              title,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: selected ? 1 : 0.55),
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      key: const ValueKey('touchModeToggle'),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          segment('Tuşlar', !touchMode, false),
          segment('Dokunmatik', touchMode, true),
        ],
      ),
    );
  }

  /// Playback keys on one glass strip, with mute at its end.
  Widget _mediaBar() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: glass(24),
    child: Row(
      children: [
        for (final action in [
          ('rewind', Icons.fast_rewind, 'Geri sar'),
          ('play', Icons.play_arrow, 'Oynat'),
          ('pause', Icons.pause, 'Duraklat'),
          ('fastForward', Icons.fast_forward, 'İleri sar'),
        ])
          Expanded(
            child: IconButton(
              tooltip: action.$3,
              iconSize: 28,
              onPressed: client.connected
                  ? () => client.run(() => client.media(action.$1))
                  : null,
              icon: Icon(action.$2),
            ),
          ),
        IconButton(
          key: const ValueKey('remoteMute'),
          tooltip: client.muted ? 'Sesi aç' : 'Sessiz',
          style: IconButton.styleFrom(
            backgroundColor: client.muted
                ? Kumanda.accent
                : Colors.white.withValues(alpha: 0.08),
            foregroundColor: client.muted ? Kumanda.onAccent : null,
          ),
          onPressed: client.connected
              ? () => client.run(() async {
                  await client.request('audio/setMute', {
                    'mute': !client.muted,
                  });
                })
              : null,
          icon: Icon(
            client.muted ? Icons.volume_off : Icons.volume_off_outlined,
          ),
        ),
      ],
    ),
  );

  /// The TV's settings app; the settings key only where it cannot be opened.
  Future<void> _settings() async {
    if (BoxClient.shared?.handles(client.foreground) == true) {
      key('QMENU');
      return;
    }
    await client.run(() async {
      try {
        await client.activate('app', 'com.palm.app.settings');
      } catch (_) {
        await client.key('QMENU');
      }
    });
  }

  Future<void> _inputs(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        const ListTile(title: Text('Giriş seç')),
        if (client.inputs.isEmpty)
          const ListTile(title: Text('Giriş listesi henüz gelmedi.')),
        for (final input in client.inputs)
          ListTile(
            leading: const Icon(Icons.settings_input_hdmi),
            title: Text(input.title),
            selected: hdmiAppID(input.id) == client.foreground,
            onTap: () {
              Navigator.pop(context);
              client.run(() => client.activate('input', input.id));
            },
          ),
      ],
    ),
  );

  /// Everything used less often: control target, numbers and other keys,
  /// the web page on the TV and the box remote.
  Future<void> _more(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ListenableBuilder(
      listenable: client,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          Text('Tüm tuşlar', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          DropdownButtonFormField<ControlMode>(
            initialValue: client.mode,
            decoration: const InputDecoration(labelText: 'Kontrol hedefi'),
            items: [
              for (final m in ControlMode.values)
                DropdownMenuItem(value: m, child: Text(m.label)),
            ],
            onChanged: client.connected ? (m) => client.setMode(m!) : null,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final number in '1234567890'.split(''))
                SizedBox(
                  width: 64,
                  child: OutlinedButton(
                    onPressed: keysReady ? () => key(number) : null,
                    child: Text(number),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in [
                ('Rehber', 'GUIDE'),
                ('Bilgi', 'INFO'),
                ('Liste', 'LIST'),
                ('Menü', 'MENU'),
                ('Çıkış', 'EXIT'),
                ('Önceki kanal', 'FLASHBK'),
                ('Altyazı', 'CC'),
                ('Teletekst', 'TEXT'),
                ('Kırmızı', 'RED'),
                ('Yeşil', 'GREEN'),
                ('Sarı', 'YELLOW'),
                ('Mavi', 'BLUE'),
                ('Durdur', 'STOP'),
              ])
                OutlinedButton(
                  onPressed: keysReady ? () => key(entry.$2) : null,
                  child: Text(entry.$1),
                ),
            ],
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: TVScreen.shared,
            builder: (context, _) => OutlinedButton.icon(
              key: const ValueKey('openBrowser'),
              onPressed: client.connected || TVScreen.shared.showing
                  ? () {
                      Navigator.pop(context);
                      Navigator.push(
                        this.context,
                        MaterialPageRoute<void>(
                          builder: (_) => BrowserPage(client: client),
                        ),
                      );
                    }
                  : null,
              icon: Icon(
                TVScreen.shared.showing ? Icons.connected_tv : Icons.language,
              ),
              label: const Text('TV’de web sayfası aç'),
            ),
          ),
          if (BoxClient.shared case final box?) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('openBoxSetup'),
              onPressed: () {
                Navigator.pop(context);
                Navigator.of(this.context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BoxSetupPage(box: box, client: client),
                  ),
                );
              },
              icon: const Icon(Icons.router_outlined),
              label: Text(
                box.box?.paired == true
                    ? 'Wi-Fi ile kutu kumandası'
                    : 'Kutuyu Wi-Fi ile kumanda et',
              ),
            ),
            if (client.isHDMI &&
                !box.handles(client.foreground) &&
                client.hdmiWithoutCEC != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${client.hdmiWithoutCEC!.title} girişinde SIMPLINK cihazı görünmüyor. Kutu yön tuşlarına yanıt vermeyebilir.',
                ),
              ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Masaüstü kısayolları: yön tuşları, Enter (OK), Esc (Geri). Komut desteği TV’ye ve açık uygulamaya bağlıdır.',
          ),
        ],
      ),
    ),
  );
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(18),
        ).deflate(1),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 11) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A tall key with + and − at the ends and its label in the middle.
class _Rocker extends StatelessWidget {
  const _Rocker({
    required this.title,
    required this.height,
    required this.up,
    required this.down,
    required this.enabled,
    required this.onUp,
    required this.onDown,
    this.value,
    this.icon,
  });
  final String title, up, down;
  final String? value;
  final IconData? icon;
  final double height;
  final bool enabled;
  final VoidCallback onUp, onDown;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: enabled ? 1 : 0.5,
    child: Container(
      width: 62,
      height: height,
      decoration: glass(22),
      child: Column(
        children: [
          IconButton(
            tooltip: up,
            iconSize: 30,
            constraints: const BoxConstraints.tightFor(width: 62, height: 60),
            onPressed: enabled ? onUp : null,
            icon: const Icon(Icons.add),
          ),
          const Spacer(),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.6),
            ),
          ),
          if (value != null)
            Text(
              value!,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
          if (icon != null)
            Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.7)),
          const Spacer(),
          IconButton(
            tooltip: down,
            iconSize: 30,
            constraints: const BoxConstraints.tightFor(width: 62, height: 60),
            onPressed: enabled ? onDown : null,
            icon: const Icon(Icons.remove),
          ),
        ],
      ),
    ),
  );
}

/// A round pad of four keys around a teal-ringed OK.
class _DirectionPad extends StatelessWidget {
  const _DirectionPad({
    required this.diameter,
    required this.enabled,
    required this.press,
  });
  final double diameter;
  final bool enabled;
  final void Function(String key) press;
  @override
  Widget build(BuildContext context) {
    final center = diameter * 0.40;
    final edge = (diameter - center) / 2;
    Widget arrow(String label, IconData icon, String name) => Tooltip(
      message: label,
      child: InkResponse(
        onTap: enabled ? () => press(name) : null,
        radius: edge * 0.7,
        child: Center(
          child: Icon(
            icon,
            size: 32,
            color: Colors.white.withValues(alpha: enabled ? 0.8 : 0.35),
            semanticLabel: label,
          ),
        ),
      ),
    );
    return SizedBox.square(
      dimension: diameter,
      child: CustomPaint(
        painter: _PadPainter(center: center),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              SizedBox(
                height: edge,
                width: center,
                child: arrow('Yukarı', Icons.keyboard_arrow_up, 'UP'),
              ),
              Row(
                children: [
                  SizedBox(
                    width: edge,
                    height: center,
                    child: arrow('Sol', Icons.keyboard_arrow_left, 'LEFT'),
                  ),
                  SizedBox.square(
                    dimension: center,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xff213333), Color(0xff0f1719)],
                          ),
                          border: Border.all(
                            color: Kumanda.accent.withValues(alpha: 0.85),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Kumanda.accent.withValues(alpha: 0.3),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: enabled ? () => press('ENTER') : null,
                          child: const Center(
                            child: Text(
                              'OK',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: edge,
                    height: center,
                    child: arrow('Sağ', Icons.keyboard_arrow_right, 'RIGHT'),
                  ),
                ],
              ),
              SizedBox(
                height: edge,
                width: center,
                child: arrow('Aşağı', Icons.keyboard_arrow_down, 'DOWN'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter({required this.center});
  final double center;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(
      c + const Offset(0, 10),
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.6),
          radius: 1.1,
          colors: [Color(0xff454545), Color(0xff262626), Color(0xff1a1a1a)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white.withValues(alpha: 0.14),
    );
    final seam = Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..strokeWidth = 3;
    for (var a = 45.0; a < 360; a += 90) {
      final rad = a * 3.141592653589793 / 180;
      final dir = Offset(math.cos(rad), math.sin(rad));
      canvas.drawLine(c + dir * (center / 2), c + dir * r, seam);
    }
    canvas.drawCircle(
      c,
      center / 2 + 1,
      Paint()..color = const Color(0xff0f0f0f),
    );
  }

  @override
  bool shouldRepaint(covariant _PadPainter oldDelegate) =>
      oldDelegate.center != center;
}

/// The round power key: filled teal while the TV is on.
class _PowerKey extends StatelessWidget {
  const _PowerKey({required this.client});
  final TVClient client;
  @override
  Widget build(BuildContext context) {
    final on = client.isOn;
    final busy = client.waking;
    return Tooltip(
      message: on ? 'Kapat' : (busy ? 'Açılıyor…' : 'Aç'),
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: on
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff5cf0cc), Kumanda.on],
                )
              : null,
          color: on ? null : Colors.white.withValues(alpha: 0.07),
          border: Border.all(
            color: Colors.white.withValues(alpha: on ? 0.35 : 0.18),
            width: 1.5,
          ),
          boxShadow: on
              ? [
                  BoxShadow(
                    color: Kumanda.on.withValues(alpha: 0.5),
                    blurRadius: 14,
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('tvPower'),
            customBorder: const CircleBorder(),
            onTap: client.selected == null || (busy && !on)
                ? null
                : () async {
                    HapticFeedback.mediumImpact();
                    if (on) {
                      if (await confirm(
                        context,
                        'TV kapatılsın mı?',
                        'Aynı tuşla yeniden açabilirsin. Açmak için TV’de ağ üzerinden açma (Mobil ile TV Açma) ayarı açık olmalı.',
                      )) {
                        await client.run(client.powerOff);
                      }
                    } else {
                      await client.run(client.wake);
                    }
                  },
            child: Center(
              child: busy && !on
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.power_settings_new,
                      size: 28,
                      color: on ? Kumanda.onAccent : Colors.white,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class RemoteButton extends StatelessWidget {
  const RemoteButton({
    super.key,
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onPressed,
    this.prominent = false,
  });
  final bool prominent;
  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(48, 64),
      padding: const EdgeInsets.all(8),
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon),
        const SizedBox(height: 4),
        Text(label, textAlign: TextAlign.center),
      ],
    );
    return SizedBox(
      width: double.infinity,
      child: prominent
          ? FilledButton(
              onPressed: enabled ? onPressed : null,
              style: style,
              child: content,
            )
          : OutlinedButton(
              onPressed: enabled ? onPressed : null,
              style: style.copyWith(
                backgroundColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: content,
            ),
    );
  }
}

class _ShortcutEditor extends StatefulWidget {
  const _ShortcutEditor({required this.client});
  final TVClient client;
  @override
  State<_ShortcutEditor> createState() => _ShortcutEditorState();
}

class _ShortcutEditorState extends State<_ShortcutEditor> {
  late List<Shortcut> items = [...widget.client.shortcuts];
  final Map<String, TextEditingController> names = {};
  @override
  void dispose() {
    for (final c in names.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Kısayolları düzenle'),
    content: SizedBox(
      width: 460,
      height: 340,
      child: ReorderableListView.builder(
        itemCount: items.length,
        onReorderItem: (a, b) => setState(() {
          items.insert(b, items.removeAt(a));
        }),
        itemBuilder: (context, index) {
          final s = items[index];
          final controller = names.putIfAbsent(
            s.id,
            () => TextEditingController(text: s.title),
          );
          return ListTile(
            key: ValueKey(s.id),
            contentPadding: const EdgeInsets.only(right: 32),
            title: TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Kısayol adı'),
            ),
            leading: IconButton(
              tooltip: 'Kaldır',
              onPressed: () => setState(() => items.removeAt(index)),
              icon: const Icon(Icons.remove_circle_outline),
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      FilledButton(
        onPressed: () async {
          final updated = items
              .map(
                (s) => Shortcut(
                  s.kind,
                  s.target,
                  names[s.id]?.text.trim() ?? s.title,
                ),
              )
              .toList();
          if (updated.any((s) => s.title.isEmpty)) return;
          await widget.client.run(
            () => widget.client.reorderShortcuts(updated),
          );
          if (context.mounted && widget.client.error == null) {
            Navigator.pop(context);
          }
        },
        child: const Text('Kaydet'),
      ),
    ],
  );
}

/// One power key for every remote tab: turns the TV off while it is on and
/// wakes it while it is off. Android TV boxes stay powered when the TV
/// sleeps, so on a box tab the key also controls the TV.
class TVPowerButton extends StatelessWidget {
  const TVPowerButton({super.key, required this.client});
  final TVClient client;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: client,
    builder: (context, _) {
      final on = client.isOn;
      final busy = client.waking || client.state == LinkState.connecting;
      return FilledButton.tonalIcon(
        key: const ValueKey('tvPower'),
        // Still searching for a switched-off TV must not lock the key that turns it on.
        onPressed: client.selected == null || (client.waking && !on)
            ? null
            : () async {
                if (on) {
                  if (await confirm(
                    context,
                    'TV kapatılsın mı?',
                    'Aynı tuşla yeniden açabilirsin. Açmak için TV’de ağ üzerinden açma (Mobil ile TV Açma) ayarı açık olmalı.',
                  )) {
                    await client.run(client.powerOff);
                  }
                } else {
                  await client.run(client.wake);
                }
              },
        icon: busy && !on
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.power_settings_new),
        label: Text(on ? 'Kapat' : (busy ? 'Açılıyor…' : 'Aç')),
      );
    },
  );
}
