import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'models.dart';
import 'widgets/avatar_view.dart';

export 'widgets/avatar_view.dart' show AvatarView, CoinPill;

/// BoardVerse playful candy theme, in two bases: black (default) and a
/// warm whitish light base. Candy accents are shared; on the light base
/// they are deepened when used as text/icons ([Palette.fg]) so lime/gold/
/// sky stay readable on cream, while fills keep the bright candy colour
/// with dark text on top.
const lime = Color(0xFFB4FF39); // primary CTA / play
const coral = Color(0xFFFF7A59); // ludo / warm accents
const sky = Color(0xFF4DC9FF); // friends
const gold = Color(0xFFFFD23F); // ranks / wins
const violet = Color(0xFFB388FF); // profile
const teal = Color(0xFF2EE6C8); // chat
const pink = Color(0xFFFF6B9D); // punchline / likes
const orange = Color(0xFFFF9F43); // alerts / join
const danger = Color(0xFFFF5D5D);
const emerald = Color(0xFF2ED573); // reversi felt
const ocean = Color(0xFF00A8E8); // battleship seas

/// Candy accents in rotation — for confetti, chips, avatar rings.
const candy = [lime, coral, sky, gold, violet, teal, pink, orange];

/// Each game owns a colour; tiles, room header and sheet all use it so a
/// game is recognisable by colour alone.
Color gameAccent(String gameId) => switch (gameId) {
      'chess' => violet,
      'ludo' => coral,
      'snakes-and-ladders' => teal,
      'connect-four' => sky,
      'tic-tac-toe' => gold,
      'punchline' => pink,
      'uno' => danger,
      'reversi' => emerald,
      'dots-and-boxes' => orange,
      'battleship' => ocean,
      _ => lime,
    };

/// Theme-aware surface/text tokens. Widgets read `context.pal` instead of
/// hardcoding dark colours, so flipping the toggle restyles everything.
class Palette extends ThemeExtension<Palette> {
  final bool light;
  final Color base; // scaffold background
  final Color panel; // cards / sheets / bars
  final Color panel2; // inputs / chips / secondary blobs
  final Color border;
  final Color ink; // primary text
  final Color muted; // secondary text
  final Color nav; // bottom nav + pinned bars
  final Color warnBg; // reconnect banner background

  const Palette._({
    required this.light,
    required this.base,
    required this.panel,
    required this.panel2,
    required this.border,
    required this.ink,
    required this.muted,
    required this.nav,
    required this.warnBg,
  });

  static const dark = Palette._(
    light: false,
    base: Colors.black,
    panel: Color(0xFF12141C),
    panel2: Color(0xFF1B1E2A),
    border: Color(0xFF2A2E42),
    ink: Color(0xFFF6F7FB),
    muted: Color(0xFF9BA3B8),
    nav: Color(0xFF0A0B10),
    warnBg: Color(0xFF2A1A00),
  );

  static const lightPalette = Palette._(
    light: true,
    base: Color(0xFFFFF8F0),
    panel: Colors.white,
    panel2: Color(0xFFF6EEE1),
    border: Color(0xFFE7DCC9),
    ink: Color(0xFF23201A),
    muted: Color(0xFF7A7264),
    nav: Colors.white,
    warnBg: Color(0xFFFFE9C2),
  );

  /// Accent colour safe as text/icon on [base]/[panel]: unchanged on dark,
  /// deepened (same hue, capped lightness) on light — lime becomes a
  /// readable green, gold an amber, sky a blue, and so on.
  Color fg(Color candyColor) {
    if (!light) return candyColor;
    var hsl = HSLColor.fromColor(candyColor).withSaturation(
        math.max(HSLColor.fromColor(candyColor).saturation, 0.62));
    // Cap lightness, then keep darkening until the colour is actually
    // readable on the cream base (lime/gold hues stay luminous at the
    // same HSL lightness that works for violet/sky).
    var lightness = math.min(hsl.lightness, 0.34);
    var color = hsl.withLightness(lightness).toColor();
    while (_contrast(color, base) < 4.2 && lightness > 0.10) {
      lightness -= 0.02;
      color = hsl.withLightness(lightness).toColor();
    }
    return color;
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) =>
      t < 0.5 ? this : (other as Palette? ?? this);
}

extension PaletteContext on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>() ?? Palette.dark;
}

ThemeData boardverseTheme({bool light = false}) {
  final pal = light ? Palette.lightPalette : Palette.dark;
  final scheme = ColorScheme(
    brightness: light ? Brightness.light : Brightness.dark,
    primary: pal.fg(lime),
    onPrimary: light ? Colors.white : Colors.black,
    secondary: pal.fg(pink),
    onSecondary: light ? Colors.white : Colors.black,
    error: light ? const Color(0xFFD92D20) : danger,
    onError: Colors.white,
    surface: pal.panel,
    onSurface: pal.ink,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: BorderSide.none,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pal.base,
    extensions: [pal],
    appBarTheme: AppBarTheme(
      backgroundColor: pal.base,
      foregroundColor: pal.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    // Cards are soft tinted blobs, not bordered boxes.
    cardTheme: CardThemeData(
      color: pal.panel,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: const EdgeInsets.only(bottom: 12),
    ),
    dialogTheme: DialogThemeData(backgroundColor: pal.panel),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: pal.panel),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: pal.panel2,
      contentTextStyle: TextStyle(color: pal.ink),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pal.panel2,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: pal.fg(lime), width: 1.6),
      ),
      labelStyle: TextStyle(color: pal.muted),
      hintStyle: TextStyle(color: pal.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: lime,
        foregroundColor: Colors.black,
        disabledBackgroundColor: pal.panel2,
        disabledForegroundColor: pal.muted,
        textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: pal.ink,
        side: BorderSide.none,
        backgroundColor: pal.panel2,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: pal.fg(violet)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: pal.panel2,
        foregroundColor: pal.ink,
        selectedBackgroundColor: lime,
        selectedForegroundColor: Colors.black,
        side: BorderSide.none,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: pal.panel2,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    dividerTheme: DividerThemeData(color: pal.border),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pal.fg(lime)),
  );
}

Color hexColor(String hex) {
  final cleaned = hex.replaceAll('#', '');
  if (cleaned.length != 6) return lime;
  return Color(int.parse('FF$cleaned', radix: 16));
}

/// Avatar everywhere: renders the equipped vector look when [config] is
/// present, otherwise the legacy initial-on-colour disc (bots, old
/// payloads). Same outer size either way — no layout shift.
Widget avatar(String displayName, String colorHex,
    {double radius = 19, AvatarConfig? config}) {
  if (config != null) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            hexColor(colorHex),
            hexColor(colorHex).withValues(alpha: 0.45)
          ],
        ),
      ),
      child: AvatarView(config: config, size: radius * 2),
    );
  }
  final initial =
      displayName.trim().isEmpty ? '?' : displayName.trim()[0].toUpperCase();
  final color = hexColor(colorHex);
  return Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color, color.withValues(alpha: 0.45)],
      ),
    ),
    child: CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Text(initial,
          style: TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w900,
              fontSize: radius * 0.85)),
    ),
  );
}

const seatColors = [
  Color(0xFFFF4747), // red
  Color(0xFFFFD23F), // yellow
  Color(0xFF4DC9FF), // blue
  Color(0xFF7CFF6B), // green
];

// ------------------------------------------------------------ playful bits

/// Faint confetti dots + colour blobs behind a screen. Pure decoration,
/// never intercepts taps.
class PlayfulBackground extends StatelessWidget {
  final Color accent;
  final Widget child;
  const PlayfulBackground(
      {super.key, required this.accent, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: IgnorePointer(
          child:
              CustomPaint(painter: _ConfettiPainter(accent, context.pal.light)),
        ),
      ),
      child,
    ]);
  }
}

class _ConfettiPainter extends CustomPainter {
  final Color accent;
  final bool light;
  const _ConfettiPainter(this.accent, this.light);

  @override
  void paint(Canvas canvas, Size size) {
    // Two soft colour glows, top corners.
    for (final (center, color) in [
      (Offset(size.width * 0.08, -40), accent),
      (Offset(size.width * 0.95, 60), pink),
    ]) {
      canvas.drawCircle(
        center,
        170,
        Paint()
          ..shader = RadialGradient(colors: [
            color.withValues(alpha: light ? 0.30 : 0.20),
            color.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: center, radius: 170)),
      );
    }
    // Deterministic confetti sprinkles (fixed pseudo-random pattern).
    var seed = 42;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    for (var i = 0; i < 46; i++) {
      final x = next() * size.width;
      final y = next() * size.height;
      final color =
          candy[i % candy.length].withValues(alpha: light ? 0.32 : 0.16);
      if (i % 3 == 0) {
        canvas.drawCircle(Offset(x, y), 2.6, Paint()..color = color);
      } else if (i % 3 == 1) {
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(next() * 3);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              const Rect.fromLTWH(-4, -1.6, 8, 3.2), const Radius.circular(2)),
          Paint()..color = color,
        );
        canvas.restore();
      } else {
        canvas.drawCircle(Offset(x, y), 1.8, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) =>
      old.accent != accent || old.light != light;
}

/// Icon in a coloured blob + 1-2 word label. Replaces text headings.
class SectionHeader extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final Widget? trailing;
  const SectionHeader({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.pal.light ? 0.26 : 0.18),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: context.pal.fg(color), size: 21),
      ),
      const SizedBox(width: 10),
      Text(label,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
      const Spacer(),
      if (trailing != null) trailing!,
    ]);
  }
}

/// Big tappable emoji/icon button with a tiny caption under it.
class IconAction extends StatelessWidget {
  final String emoji;
  final String caption;
  final Color color;
  final VoidCallback? onTap;
  const IconAction({
    super.key,
    required this.emoji,
    required this.caption,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: caption,
      child: PressableScale(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: color.withValues(alpha: context.pal.light ? 0.24 : 0.16),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(emoji, style: const TextStyle(fontSize: 27)),
          ),
          const SizedBox(height: 5),
          Text(caption,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: context.pal.muted)),
        ]),
      ),
    );
  }
}

/// Bouncy press feedback: scales down briefly on tap.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const PressableScale({super.key, required this.child, required this.onTap});

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.9 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Stat as icon + number in a tinted pill. No label sentence needed.
class StatPill extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color color;
  final String semanticsLabel;
  const StatPill({
    super.key,
    required this.icon,
    required this.value,
    required this.color,
    required this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$semanticsLabel $value',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.pal.light ? 0.22 : 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: context.pal.fg(color)),
          const SizedBox(width: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: context.pal.fg(color))),
        ]),
      ),
    );
  }
}
