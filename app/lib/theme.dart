import 'package:flutter/material.dart';

/// BoardVerse playful candy-on-black theme.
///
/// Black stays the identity/base, lime stays the primary CTA colour, but
/// every section and game now owns a candy accent so the app reads by
/// colour + icon instead of by reading boxes of text.
const lime = Color(0xFFB4FF39); // primary CTA / play
const coral = Color(0xFFFF7A59); // ludo / warm accents
const sky = Color(0xFF4DC9FF); // friends
const gold = Color(0xFFFFD23F); // ranks / wins
const violet = Color(0xFFB388FF); // profile
const teal = Color(0xFF2EE6C8); // chat
const pink = Color(0xFFFF6B9D); // punchline / likes
const orange = Color(0xFFFF9F43); // alerts / join
const panel = Color(0xFF12141C);
const panel2 = Color(0xFF1B1E2A);
const borderColor = Color(0xFF2A2E42);
const muted = Color(0xFF9BA3B8);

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
      _ => lime,
    };

ThemeData boardverseTheme() {
  const scheme = ColorScheme.dark(
    primary: lime,
    onPrimary: Colors.black,
    secondary: pink,
    surface: panel,
    onSurface: Color(0xFFF6F7FB),
    error: Color(0xFFFF5D5D),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: BorderSide.none,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.black,
    // Cards are now soft tinted blobs, not bordered boxes.
    cardTheme: CardThemeData(
      color: panel,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: const EdgeInsets.only(bottom: 12),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panel2,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: lime, width: 1.6),
      ),
      labelStyle: const TextStyle(color: muted),
      hintStyle: const TextStyle(color: muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: lime,
        foregroundColor: Colors.black,
        textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFF6F7FB),
        side: BorderSide.none,
        backgroundColor: panel2,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: panel2,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: const Color(0xFF0A0B10),
      indicatorColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected) ? Colors.white : muted,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: states.contains(WidgetState.selected) ? 27 : 24,
          color: states.contains(WidgetState.selected) ? lime : muted,
        ),
      ),
    ),
  );
}

Color hexColor(String hex) {
  final cleaned = hex.replaceAll('#', '');
  if (cleaned.length != 6) return lime;
  return Color(int.parse('FF$cleaned', radix: 16));
}

Widget avatar(String displayName, String colorHex, {double radius = 19}) {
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
          child: CustomPaint(painter: _ConfettiPainter(accent)),
        ),
      ),
      child,
    ]);
  }
}

class _ConfettiPainter extends CustomPainter {
  final Color accent;
  const _ConfettiPainter(this.accent);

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
            color.withValues(alpha: 0.20),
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
      final color = candy[i % candy.length].withValues(alpha: 0.16);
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
  bool shouldRepaint(_ConfettiPainter old) => old.accent != accent;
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
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: color, size: 21),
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
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(emoji, style: const TextStyle(fontSize: 27)),
          ),
          const SizedBox(height: 5),
          Text(caption,
              style: const TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w800, color: muted)),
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
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w900, color: color)),
        ]),
      ),
    );
  }
}
