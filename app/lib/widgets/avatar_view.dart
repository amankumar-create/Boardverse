import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';

/// Code-drawn vector avatar (CustomPainter, no binary assets). One
/// catalogue item id per category; unknown ids fall back to defaults so
/// a newer server catalogue never breaks an older client. Shapes are
/// deliberately bold — big head, thick features — so the look still
/// reads at 20px seat-chip size.
class AvatarView extends StatelessWidget {
  final AvatarConfig config;
  final double size;
  const AvatarView({super.key, required this.config, required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: CustomPaint(
          size: Size(size, size),
          painter: _AvatarPainter(config),
        ),
      ),
    );
  }
}

/// 🪙 balance pill, shared by profile / builder / shop headers.
class CoinPill extends StatelessWidget {
  final int coins;
  const CoinPill({super.key, required this.coins});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'coins $coins',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFFFD23F).withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
              color: const Color(0xFFFFD23F).withValues(alpha: 0.65),
              width: 1.4),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('🪙', style: TextStyle(fontSize: 15)),
          const SizedBox(width: 5),
          Text('$coins',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFF8A6100)
                    : const Color(0xFFFFD23F),
              )),
        ]),
      ),
    );
  }
}

const _skin = {
  'skin-1': Color(0xFFFFE3C9),
  'skin-2': Color(0xFFF7CFA5),
  'skin-3': Color(0xFFE8B07D),
  'skin-4': Color(0xFFC68642),
  'skin-5': Color(0xFF9C6642),
  'skin-6': Color(0xFF6F4527),
};
const _hairColor = {
  'haircolor-black': Color(0xFF26221F),
  'haircolor-brown': Color(0xFF6B4226),
  'haircolor-blond': Color(0xFFF2C14E),
  'haircolor-red': Color(0xFFC6532B),
  'haircolor-blue': Color(0xFF3E7BFA),
  'haircolor-pink': Color(0xFFFF6B9D),
  'haircolor-green': Color(0xFF2ED573),
  'haircolor-silver': Color(0xFFC0C8D8),
};
const _candy = {
  'lime': Color(0xFFB4FF39),
  'coral': Color(0xFFFF7A59),
  'sky': Color(0xFF4DC9FF),
  'gold': Color(0xFFFFD23F),
  'violet': Color(0xFFB388FF),
  'pink': Color(0xFFFF6B9D),
  'teal': Color(0xFF2EE6C8),
  'orange': Color(0xFFFF9F43),
};

Color _shade(Color c, double f) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness * f).clamp(0.0, 1.0)).toColor();
}

class _AvatarPainter extends CustomPainter {
  final AvatarConfig cfg;
  _AvatarPainter(this.cfg);

  Color get skin => _skin[cfg['skin']] ?? _skin['skin-3']!;
  Color get hair =>
      _hairColor[cfg['hairColor']] ?? _hairColor['haircolor-black']!;
  Color get outfitColor {
    final id = cfg['outfitColor'];
    if (id == 'outfitcolor-black') return const Color(0xFF23232B);
    if (id == 'outfitcolor-white') return Colors.white;
    return _candy[id.replaceFirst('outfitcolor-', '')] ?? _candy['lime']!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100;
    canvas.scale(s, s);
    canvas.clipPath(Path()..addOval(const Rect.fromLTWH(0, 0, 100, 100)));
    _background(canvas);
    if (cfg['hair'] == 'hair-long') _longHairBack(canvas);
    _outfit(canvas);
    _neckAndEars(canvas);
    _face(canvas);
    _hairFront(canvas);
    _features(canvas);
    _accessory(canvas);
  }

  Paint _fill(Color c) => Paint()..color = c;
  Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  void _background(Canvas canvas) {
    final bg = cfg['background'];
    const rect = Rect.fromLTWH(0, 0, 100, 100);
    switch (bg) {
      case 'bg-sunset':
        canvas.drawRect(
            rect,
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF7B4DFF),
                  Color(0xFFFF6B9D),
                  Color(0xFFFF9F43)
                ],
              ).createShader(rect));
        canvas.drawCircle(const Offset(50, 62), 17,
            _fill(const Color(0xFFFFD23F).withValues(alpha: 0.85)));
      case 'bg-galaxy':
        canvas.drawRect(
            rect,
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1B1440),
                  Color(0xFF3B2E7A),
                  Color(0xFF123A6B)
                ],
              ).createShader(rect));
        const stars = [
          (14, 16),
          (30, 8),
          (72, 12),
          (88, 26),
          (10, 42),
          (90, 52),
          (22, 78),
          (82, 84),
          (58, 6),
          (40, 90),
        ];
        for (final (x, y) in stars) {
          canvas.drawCircle(Offset(x.toDouble(), y.toDouble()), 1.7,
              _fill(Colors.white.withValues(alpha: 0.9)));
        }
      case 'bg-dots':
        canvas.drawRect(rect, _fill(_candy['sky']!));
        for (var row = 0; row < 5; row++) {
          for (var col = 0; col < 5; col++) {
            canvas.drawCircle(
                Offset(10 + col * 20 + (row.isOdd ? 10 : 0), 10 + row * 20),
                4.2,
                _fill(Colors.white.withValues(alpha: 0.45)));
          }
        }
      case 'bg-stripes':
        canvas.drawRect(rect, _fill(_candy['gold']!));
        final p = _fill(Colors.white.withValues(alpha: 0.4));
        for (var i = -2; i < 7; i++) {
          final path = Path()
            ..moveTo(i * 22.0, 100)
            ..lineTo(i * 22.0 + 11, 100)
            ..lineTo(i * 22.0 + 61, 0)
            ..lineTo(i * 22.0 + 50, 0)
            ..close();
          canvas.drawPath(path, p);
        }
      default:
        final c = _candy[bg.replaceFirst('bg-', '')] ?? _candy['lime']!;
        canvas.drawRect(
            rect,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_shade(c, 1.12), c, _shade(c, 0.82)],
              ).createShader(rect));
    }
  }

  void _longHairBack(Canvas canvas) {
    final path = Path()
      ..moveTo(20, 96)
      ..cubicTo(14, 60, 16, 24, 50, 13)
      ..cubicTo(84, 24, 86, 60, 80, 96)
      ..cubicTo(68, 88, 32, 88, 20, 96)
      ..close();
    canvas.drawPath(path, _fill(hair));
  }

  void _outfit(Canvas canvas) {
    final c = outfitColor;
    final dark = _shade(c, 0.72);
    // Shoulders / torso block filling the bottom of the circle.
    final torso = Path()
      ..moveTo(8, 100)
      ..cubicTo(10, 82, 26, 74, 38, 71)
      ..lineTo(62, 71)
      ..cubicTo(74, 74, 90, 82, 92, 100)
      ..close();
    canvas.drawPath(torso, _fill(c));
    switch (cfg['outfit']) {
      case 'outfit-hoodie':
        canvas.drawArc(const Rect.fromLTWH(30, 58, 40, 30), 0.15, math.pi - 0.3,
            false, _stroke(dark, 7));
        canvas.drawLine(const Offset(44, 76), const Offset(43, 86),
            _stroke(Colors.white.withValues(alpha: 0.9), 2.6));
        canvas.drawLine(const Offset(56, 76), const Offset(57, 86),
            _stroke(Colors.white.withValues(alpha: 0.9), 2.6));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(38, 90, 24, 10), const Radius.circular(4)),
            _fill(dark.withValues(alpha: 0.55)));
      case 'outfit-shirt':
        final v = Path()
          ..moveTo(40, 71)
          ..lineTo(50, 84)
          ..lineTo(60, 71)
          ..lineTo(55, 71)
          ..lineTo(50, 78)
          ..lineTo(45, 71)
          ..close();
        canvas.drawPath(v, _fill(dark));
        for (final y in [88.0, 95.0]) {
          canvas.drawCircle(Offset(50, y), 1.8, _fill(dark));
        }
      case 'outfit-jersey':
        canvas.drawRect(const Rect.fromLTWH(8, 84, 84, 7),
            _fill(Colors.white.withValues(alpha: 0.92)));
        canvas.drawCircle(const Offset(50, 95), 4.6, _fill(dark));
      case 'outfit-jacket':
        final inner = Path()
          ..moveTo(40, 71)
          ..lineTo(50, 100)
          ..lineTo(60, 71)
          ..close();
        canvas.drawPath(inner, _fill(Colors.white));
        canvas.drawLine(
            const Offset(40, 71), const Offset(50, 100), _stroke(dark, 3));
        canvas.drawLine(
            const Offset(60, 71), const Offset(50, 100), _stroke(dark, 3));
      case 'outfit-dress':
        canvas.drawRect(const Rect.fromLTWH(14, 88, 72, 5), _fill(dark));
        canvas.drawCircle(
            const Offset(50, 90.5), 3.4, _fill(const Color(0xFFFFD23F)));
        canvas.drawArc(const Rect.fromLTWH(38, 64, 24, 16), 0.2, math.pi - 0.4,
            false, _stroke(dark, 3.4));
      case 'outfit-suit':
        final shirt = Path()
          ..moveTo(39, 71)
          ..lineTo(50, 92)
          ..lineTo(61, 71)
          ..close();
        canvas.drawPath(shirt, _fill(Colors.white));
        final tie = Path()
          ..moveTo(47, 73)
          ..lineTo(53, 73)
          ..lineTo(51.5, 90)
          ..lineTo(50, 93)
          ..lineTo(48.5, 90)
          ..close();
        canvas.drawPath(tie, _fill(const Color(0xFFFF4747)));
        canvas.drawLine(
            const Offset(39, 71), const Offset(50, 92), _stroke(dark, 3));
        canvas.drawLine(
            const Offset(61, 71), const Offset(50, 92), _stroke(dark, 3));
      default: // tee
        canvas.drawArc(const Rect.fromLTWH(37, 63, 26, 18), 0.25, math.pi - 0.5,
            false, _stroke(dark, 4));
    }
  }

  void _neckAndEars(Canvas canvas) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(43, 62, 14, 14), const Radius.circular(5)),
        _fill(_shade(skin, 0.88)));
    canvas.drawCircle(const Offset(23.5, 50), 5, _fill(skin));
    canvas.drawCircle(const Offset(76.5, 50), 5, _fill(skin));
  }

  void _face(Canvas canvas) {
    canvas.drawOval(const Rect.fromLTWH(22, 14, 56, 64), _fill(skin));
    final blush = _fill(const Color(0xFFFF8FA3).withValues(alpha: 0.55));
    canvas.drawOval(const Rect.fromLTWH(27, 55, 11, 6.5), blush);
    canvas.drawOval(const Rect.fromLTWH(62, 55, 11, 6.5), blush);
  }

  void _hairFront(Canvas canvas) {
    final p = _fill(hair);
    switch (cfg['hair']) {
      case 'hair-bald':
        canvas.drawArc(
            const Rect.fromLTWH(34, 18, 24, 16),
            math.pi * 1.05,
            math.pi * 0.55,
            false,
            _stroke(Colors.white.withValues(alpha: 0.5), 3.4));
      case 'hair-buzz':
        canvas.drawArc(const Rect.fromLTWH(22.5, 13.5, 55, 40), math.pi,
            math.pi, false, _stroke(hair.withValues(alpha: 0.92), 8));
      case 'hair-long':
        final cap = Path()
          ..moveTo(21, 52)
          ..cubicTo(18, 22, 32, 11, 50, 11)
          ..cubicTo(68, 11, 82, 22, 79, 52)
          ..cubicTo(74, 34, 64, 27, 50, 27)
          ..cubicTo(36, 27, 26, 34, 21, 52)
          ..close();
        canvas.drawPath(cap, p);
      case 'hair-bun':
        canvas.drawCircle(const Offset(50, 10), 10, p);
        _cropCap(canvas, p);
      case 'hair-curls':
        const bumps = [
          (27, 30, 10),
          (35, 19, 11),
          (48, 14, 12),
          (61, 16, 11),
          (71, 24, 10),
          (75, 36, 9),
          (25, 42, 8),
        ];
        for (final (x, y, r) in bumps) {
          canvas.drawCircle(
              Offset(x.toDouble(), y.toDouble()), r.toDouble(), p);
        }
      case 'hair-spikes':
        final path = Path()..moveTo(23, 38);
        const spikes = [
          (28, 14),
          (36, 30),
          (42, 8),
          (50, 27),
          (58, 8),
          (64, 30),
          (72, 14),
          (77, 38),
        ];
        for (final (x, y) in spikes) {
          path.lineTo(x.toDouble(), y.toDouble());
        }
        path
          ..cubicTo(64, 29, 36, 29, 23, 38)
          ..close();
        canvas.drawPath(path, p);
      case 'hair-mohawk':
        final path = Path()
          ..moveTo(41, 34)
          ..cubicTo(40, 14, 44, 4, 50, 2)
          ..cubicTo(56, 4, 60, 14, 59, 34)
          ..cubicTo(54, 28, 46, 28, 41, 34)
          ..close();
        canvas.drawPath(path, p);
        canvas.drawArc(const Rect.fromLTWH(23, 14, 54, 38), math.pi, math.pi,
            false, _stroke(hair.withValues(alpha: 0.35), 5));
      default: // crop
        _cropCap(canvas, p);
    }
  }

  void _cropCap(Canvas canvas, Paint p) {
    final cap = Path()
      ..moveTo(21.5, 42)
      ..cubicTo(20, 20, 33, 11, 50, 11)
      ..cubicTo(67, 11, 80, 20, 78.5, 42)
      ..cubicTo(70, 31, 60, 28.5, 50, 30)
      ..cubicTo(38, 31.5, 28, 33, 21.5, 42)
      ..close();
    canvas.drawPath(cap, p);
  }

  void _features(Canvas canvas) {
    const ink = Color(0xFF2B2118);
    // Brows
    final brow = _stroke(_shade(hair, 0.9), 2.5);
    if (cfg['accessory'] != 'acc-shades') {
      canvas.drawArc(const Rect.fromLTWH(31.5, 38, 13, 7), math.pi * 1.12,
          math.pi * 0.72, false, brow);
      canvas.drawArc(const Rect.fromLTWH(55.5, 38, 13, 7), math.pi * 1.16,
          math.pi * 0.72, false, brow);
    }
    // Eyes at (38,50) and (62,50) — big, for tiny-size readability.
    for (final cx in [38.0, 62.0]) {
      switch (cfg['eyes']) {
        case 'eyes-happy':
          canvas.drawArc(Rect.fromLTWH(cx - 6, 44, 12, 11), math.pi * 1.05,
              math.pi * 0.9, false, _stroke(ink, 3.6));
        case 'eyes-wink':
          if (cx < 50) {
            canvas.drawArc(Rect.fromLTWH(cx - 6, 44, 12, 11), math.pi * 1.05,
                math.pi * 0.9, false, _stroke(ink, 3.6));
          } else {
            _eyeDot(canvas, cx, ink);
          }
        case 'eyes-sleepy':
          canvas.drawArc(Rect.fromLTWH(cx - 6, 42, 12, 11), math.pi * 0.1,
              math.pi * 0.8, false, _stroke(ink, 3.4));
        case 'eyes-star':
          _star(canvas, Offset(cx, 50), 6.4, const Color(0xFFFFB800));
        case 'eyes-heart':
          _heart(canvas, Offset(cx, 50), 6.2, const Color(0xFFFF4D7E));
        default:
          _eyeDot(canvas, cx, ink);
      }
    }
    // Nose
    canvas.drawArc(const Rect.fromLTWH(47, 52, 6, 7), math.pi * 0.15,
        math.pi * 0.7, false, _stroke(_shade(skin, 0.72), 2.2));
    // Mouth
    switch (cfg['mouth']) {
      case 'mouth-grin':
        final m = Path()
          ..moveTo(39, 61)
          ..cubicTo(42, 72, 58, 72, 61, 61)
          ..close();
        canvas.drawPath(m, _fill(Colors.white));
        canvas.drawPath(m, _stroke(ink, 2.4));
        canvas.drawLine(const Offset(40.5, 64.5), const Offset(59.5, 64.5),
            _stroke(ink.withValues(alpha: 0.35), 1.6));
      case 'mouth-calm':
        canvas.drawLine(
            const Offset(44, 65), const Offset(56, 65), _stroke(ink, 3.2));
      case 'mouth-laugh':
        canvas.drawOval(const Rect.fromLTWH(40, 59, 20, 15),
            _fill(const Color(0xFF7A2E2E)));
        canvas.drawOval(
            const Rect.fromLTWH(44, 67, 12, 7), _fill(const Color(0xFFFF8FA3)));
        canvas.drawRect(
            const Rect.fromLTWH(42, 59.5, 16, 4.5), _fill(Colors.white));
      case 'mouth-wow':
        canvas.drawOval(const Rect.fromLTWH(45, 60, 10, 12),
            _fill(const Color(0xFF7A2E2E)));
      case 'mouth-cat':
        canvas.drawArc(const Rect.fromLTWH(40, 58, 10, 9), math.pi * 0.1,
            math.pi * 0.85, false, _stroke(ink, 3));
        canvas.drawArc(const Rect.fromLTWH(50, 58, 10, 9), math.pi * 0.05,
            math.pi * 0.85, false, _stroke(ink, 3));
      default: // smile
        canvas.drawArc(const Rect.fromLTWH(39, 56, 22, 15), math.pi * 0.12,
            math.pi * 0.76, false, _stroke(ink, 3.8));
    }
  }

  void _eyeDot(Canvas canvas, double cx, Color ink) {
    canvas.drawOval(Rect.fromLTWH(cx - 3.6, 44.5, 7.2, 10), _fill(ink));
    canvas.drawCircle(Offset(cx + 1.4, 47.4), 1.5, _fill(Colors.white));
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rad = i.isEven ? r : r * 0.45;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(c.dx + rad * math.cos(a), c.dy + rad * math.sin(a));
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    path.close();
    canvas.drawPath(path, _fill(color));
  }

  void _heart(Canvas canvas, Offset c, double r, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy + r * 0.95)
      ..cubicTo(c.dx - r * 1.5, c.dy, c.dx - r * 0.75, c.dy - r * 1.25, c.dx,
          c.dy - r * 0.35)
      ..cubicTo(c.dx + r * 0.75, c.dy - r * 1.25, c.dx + r * 1.5, c.dy, c.dx,
          c.dy + r * 0.95)
      ..close();
    canvas.drawPath(path, _fill(color));
  }

  void _accessory(Canvas canvas) {
    switch (cfg['accessory']) {
      case 'acc-glasses':
        final frame = _stroke(const Color(0xFF23232B), 3);
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(28.5, 42, 19, 16),
                const Radius.circular(6)),
            frame);
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(52.5, 42, 19, 16),
                const Radius.circular(6)),
            frame);
        canvas.drawLine(const Offset(47.5, 47), const Offset(52.5, 47), frame);
        canvas.drawLine(const Offset(28.5, 46), const Offset(22, 44), frame);
        canvas.drawLine(const Offset(71.5, 46), const Offset(78, 44), frame);
      case 'acc-shades':
        final lens = _fill(const Color(0xFF17171F));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(27, 41, 21, 15), const Radius.circular(7)),
            lens);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(52, 41, 21, 15), const Radius.circular(7)),
            lens);
        canvas.drawLine(const Offset(48, 45), const Offset(52, 45),
            _stroke(const Color(0xFF17171F), 3.4));
        final shine = _stroke(Colors.white.withValues(alpha: 0.75), 2.6);
        canvas.drawLine(const Offset(32, 53), const Offset(38, 44), shine);
        canvas.drawLine(const Offset(57, 53), const Offset(63, 44), shine);
      case 'acc-cap':
        final cap = _fill(const Color(0xFFFF4747));
        canvas.drawArc(
            const Rect.fromLTWH(24, 6, 52, 38), math.pi, math.pi, true, cap);
        canvas.drawOval(const Rect.fromLTWH(18, 24, 64, 10),
            _fill(const Color(0xFFD93636)));
        canvas.drawCircle(
            const Offset(50, 8), 4, _fill(const Color(0xFFFFD23F)));
      case 'acc-beanie':
        canvas.drawArc(const Rect.fromLTWH(23, 4, 54, 42), math.pi, math.pi,
            true, _fill(const Color(0xFF7B4DFF)));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(22, 22, 56, 10), const Radius.circular(5)),
            _fill(const Color(0xFF5E35D6)));
        canvas.drawCircle(const Offset(50, 7), 6.5, _fill(Colors.white));
      case 'acc-bow':
        final bow = _fill(const Color(0xFFFF4D7E));
        for (final dir in [-1.0, 1.0]) {
          final wing = Path()
            ..moveTo(70, 18)
            ..lineTo(70 + 15 * dir, 9)
            ..lineTo(70 + 15 * dir, 27)
            ..close();
          canvas.drawPath(wing, bow);
        }
        canvas.drawCircle(
            const Offset(70, 18), 5, _fill(const Color(0xFFD9366B)));
      case 'acc-earrings':
        final gold = _fill(const Color(0xFFFFC400));
        canvas.drawCircle(const Offset(21.5, 58), 4, gold);
        canvas.drawCircle(const Offset(78.5, 58), 4, gold);
        canvas.drawCircle(const Offset(20.2, 56.6), 1.3, _fill(Colors.white));
        canvas.drawCircle(const Offset(77.2, 56.6), 1.3, _fill(Colors.white));
      case 'acc-headphones':
        canvas.drawArc(const Rect.fromLTWH(17, 8, 66, 62), math.pi * 1.02,
            math.pi * 0.96, false, _stroke(const Color(0xFF23232B), 6));
        final cup = _fill(const Color(0xFFFF7A59));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(12, 40, 13, 24), const Radius.circular(6)),
            cup);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(75, 40, 13, 24), const Radius.circular(6)),
            cup);
        canvas.drawCircle(const Offset(18.5, 52), 3.4, _fill(Colors.white));
        canvas.drawCircle(const Offset(81.5, 52), 3.4, _fill(Colors.white));
      case 'acc-crown':
        final crown = Path()
          ..moveTo(31, 26)
          ..lineTo(29, 8)
          ..lineTo(41, 17)
          ..lineTo(50, 4)
          ..lineTo(59, 17)
          ..lineTo(71, 8)
          ..lineTo(69, 26)
          ..close();
        canvas.drawPath(crown, _fill(const Color(0xFFFFC400)));
        canvas.drawPath(crown, _stroke(const Color(0xFFE09E00), 2));
        canvas.drawCircle(
            const Offset(50, 20), 3.2, _fill(const Color(0xFFFF4D7E)));
        canvas.drawCircle(
            const Offset(38, 21), 2.4, _fill(const Color(0xFF4DC9FF)));
        canvas.drawCircle(
            const Offset(62, 21), 2.4, _fill(const Color(0xFF2ED573)));
    }
  }

  @override
  bool shouldRepaint(_AvatarPainter old) => old.cfg != cfg;
}
