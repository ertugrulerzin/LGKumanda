import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/storage.dart';

/// The dark look shared with the iPhone app: a near-black page, glassy keys
/// and one teal accent.
abstract final class Kumanda {
  static const accent = Color(0xff29d6b3);
  static const background = Color(0xff080b0e);
  static const glow = Color(0xff0f7366);
  static const on = Color(0xff29e0b3);

  /// Text and symbols on a filled accent surface.
  static const onAccent = Color(0xff05211c);

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      primary: accent,
      onPrimary: onAccent,
      surface: const Color(0xff101519),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xff0d1215),
        indicatorColor: accent.withValues(alpha: 0.22),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: background,
        indicatorColor: accent.withValues(alpha: 0.22),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
      ),
    );
  }

  /// The colour a shortcut tile is washed in: the app's own where known,
  /// grey for inputs.
  static Color? tint(Shortcut s) {
    if (s.kind == 'input') return const Color(0xff6b7390);
    final name = '${s.target} ${s.title}'.toLowerCase();
    const table = <(List<String>, Color)>[
      (['netflix'], Color(0xffe50914)),
      (['youtube'], Color(0xffff0000)),
      (['spotify'], Color(0xff1db954)),
      (['amazon', 'prime video', 'primevideo'], Color(0xff00a8e1)),
      (['disney'], Color(0xff113ccf)),
      (['appletv', 'apple tv'], Color(0xff8c8c94)),
      (['browser', 'tarayıcı'], Color(0xff297aff)),
      (['exxen'], Color(0xfffac700)),
      (['blutv', 'blu tv'], Color(0xff0078f2)),
      (['tabii'], Color(0xffed1f42)),
      (['tod', 'beinconnect'], Color(0xff6b2ea6)),
      (['gain'], Color(0xfffa5421)),
      (['mubi'], Color(0xff1a1a1a)),
      (['twitch'], Color(0xff9146ff)),
      (['tvplus', 'tv+'], Color(0xfff28c1a)),
    ];
    for (final (names, color) in table) {
      if (names.any(name.contains)) return color;
    }
    return null;
  }

  static IconData shortcutIcon(Shortcut s) {
    if (s.kind == 'input') {
      return s.target.toUpperCase().contains('HDMI')
          ? Icons.settings_input_hdmi
          : Icons.input;
    }
    final name = '${s.target} ${s.title}'.toLowerCase();
    if (name.contains('browser') || name.contains('tarayıcı')) {
      return Icons.language;
    }
    if (name.contains('youtube') || name.contains('netflix')) {
      return Icons.smart_display_outlined;
    }
    if (name.contains('livetv') || name.contains('canlı')) return Icons.live_tv;
    if (name.contains('spotify') || name.contains('music')) {
      return Icons.music_note;
    }
    return Icons.apps;
  }
}

/// The remote's page: near black with a faint teal light at the top and
/// lower left.
class RemoteBackdrop extends StatelessWidget {
  const RemoteBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: Kumanda.background),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-1, 0.7),
          radius: 0.9,
          colors: [Kumanda.glow.withValues(alpha: 0.28), Colors.transparent],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 0.9,
            colors: [Kumanda.glow.withValues(alpha: 0.25), Colors.transparent],
          ),
        ),
        child: child,
      ),
    ),
  );
}

/// A key's surface: frosted glass with a light top edge.
BoxDecoration glass(double radius, {bool circle = false}) => BoxDecoration(
  shape: circle ? BoxShape.circle : BoxShape.rectangle,
  borderRadius: circle ? null : BorderRadius.circular(radius),
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.white.withValues(alpha: 0.11),
      Colors.white.withValues(alpha: 0.045),
    ],
  ),
  border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.35),
      blurRadius: 8,
      offset: const Offset(0, 4),
    ),
  ],
);

/// A glass key with an icon; the label is for screen readers and tooltips.
class GlassKey extends StatelessWidget {
  const GlassKey({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.height = 56,
    this.radius = 16,
    this.color,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double height, radius;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Container(
          height: height,
          decoration: glass(radius),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onPressed == null
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      onPressed!();
                    },
              child: Center(
                child: Icon(
                  icon,
                  size: 26,
                  color: color ?? Colors.white.withValues(alpha: 0.9),
                  semanticLabel: label,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
