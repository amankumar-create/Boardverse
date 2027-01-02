import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

/// Vector-art lobby tiles, drawn entirely in code (CustomPainter) — no
/// image assets. Each game gets a bold poster-style illustration on the
/// black + lime theme; unknown future games fall back to a dice tile so a
/// new plugin still gets a tile with zero lobby changes.
class GameTile extends StatelessWidget {
  final GameInfo game;
  final VoidCallback onTap;
  const GameTile({super.key, required this.game, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = gameAccent(game.id);
    return PressableScale(
      onTap: onTap,
      child: Material(
        color: context.pal.base,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: accent.withValues(alpha: 0.22),
          highlightColor: accent.withValues(alpha: 0.1),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border:
                  Border.all(color: accent.withValues(alpha: 0.55), width: 2),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                    painter:
                        gameTilePainter(game.id, light: context.pal.light)),
                // Soft dark gradient so the name stays readable over art.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.55, 1.0],
                      colors: [Colors.transparent, Color(0xB3000000)],
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: 10,
                  child: Text(
                    game.name,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.2,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '👥 ${game.minPlayers == game.maxPlayers ? game.minPlayers : '${game.minPlayers}–${game.maxPlayers}'}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The vector artwork painter for a game — reused by the waiting-room
/// centre stage so the lobby art matches the home tile exactly.
CustomPainter gameTilePainter(String gameId, {bool light = false}) =>
    switch (gameId) {
      'chess' => _ChessTilePainter(light),
      'ludo' => _LudoTilePainter(light),
      'snakes-and-ladders' => _SnakesTilePainter(light),
      'connect-four' => _ConnectFourTilePainter(light),
      'tic-tac-toe' => _TicTacToeTilePainter(light),
      'punchline' => _PunchlineTilePainter(light),
      'uno' => _UnoTilePainter(light),
      'reversi' => _ReversiTilePainter(light),
      'dots-and-boxes' => _DotsTilePainter(light),
      'battleship' => _BattleshipTilePainter(light),
      _ => _DiceTilePainter(light),
    };

/// Shared helpers in a 0..100 unit space, scaled to the tile.
abstract class _TilePainter extends CustomPainter {
  /// Light base: cream backdrop instead of near-black; saturated art
  /// stays, pale/white elements deepen so nothing washes out.
  final bool light;
  const _TilePainter(this.light);

  void paintArt(Canvas canvas, double u); // u = size.width / 100

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 100;
    // Backdrop: near-black (dark) or warm cream (light), faint radial
    // lime glow top-left either way.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = light ? const Color(0xFFFFF3DF) : const Color(0xFF0B0F04),
    );
    canvas.drawCircle(
      Offset(size.width * 0.22, size.height * 0.16),
      size.width * 0.75,
      Paint()
        ..shader = RadialGradient(colors: [
          lime.withValues(alpha: light ? 0.38 : 0.16),
          lime.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(
            center: Offset(size.width * 0.22, size.height * 0.16),
            radius: size.width * 0.75)),
    );
    paintArt(canvas, u);
  }

  @override
  bool shouldRepaint(covariant _TilePainter oldDelegate) =>
      oldDelegate.light != light;

  Paint fill(Color c) => Paint()..color = c;
  Paint stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void disc(Canvas canvas, Offset center, double r, Color color,
      {Color? ring}) {
    canvas.drawCircle(center + Offset(0, r * 0.14), r,
        fill(Colors.black.withValues(alpha: 0.45)));
    canvas.drawCircle(center, r, fill(color));
    canvas.drawCircle(center + Offset(-r * 0.32, -r * 0.36), r * 0.3,
        fill(Colors.white.withValues(alpha: 0.35)));
    if (ring != null) {
      canvas.drawCircle(center, r * 0.68, stroke(ring, r * 0.16));
    }
  }
}

class _ChessTilePainter extends _TilePainter {
  const _ChessTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Perspective-ish checkerboard floor, bottom half.
    const rows = 4, cols = 8;
    final boardTop = 52 * u, cellW = 100 * u / cols, cellH = 12.5 * u;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final light = (r + c).isEven;
        canvas.drawRect(
          Rect.fromLTWH(c * cellW, boardTop + r * cellH, cellW, cellH),
          fill(light ? const Color(0xFFD8E6A8) : const Color(0xFF3E5216)),
        );
      }
    }
    // Pawn silhouette behind, knight hero in front.
    _pawn(canvas, u, cx: 76, base: 60, h: 34, color: const Color(0xFF1A210C));
    _knight(canvas, u);
  }

  void _pawn(Canvas canvas, double u,
      {required double cx,
      required double base,
      required double h,
      required Color color}) {
    final p = fill(color);
    canvas.drawCircle(Offset(cx * u, (base - h * 0.82) * u), h * 0.2 * u, p);
    final body = Path()
      ..moveTo((cx - h * 0.16) * u, (base - h * 0.62) * u)
      ..quadraticBezierTo(cx * u, (base - h * 0.72) * u, (cx + h * 0.16) * u,
          (base - h * 0.62) * u)
      ..lineTo((cx + h * 0.3) * u, base * u)
      ..lineTo((cx - h * 0.3) * u, base * u)
      ..close();
    canvas.drawPath(body, p);
  }

  void _knight(Canvas canvas, double u) {
    // Classic knight profile (facing left), lime with black detail.
    final k = Path()
      ..moveTo(30 * u, 88 * u) // base left
      ..lineTo(30 * u, 78 * u)
      ..quadraticBezierTo(30 * u, 66 * u, 38 * u, 58 * u) // chest
      ..lineTo(24 * u, 44 * u) // muzzle underside
      ..quadraticBezierTo(20 * u, 39 * u, 24 * u, 35 * u) // nose
      ..lineTo(38 * u, 24 * u) // forehead
      ..lineTo(40 * u, 13 * u) // ear front
      ..lineTo(48 * u, 20 * u) // ear notch
      ..lineTo(54 * u, 12 * u) // mane top
      ..quadraticBezierTo(66 * u, 30 * u, 64 * u, 52 * u) // mane curve
      ..quadraticBezierTo(63 * u, 68 * u, 66 * u, 78 * u)
      ..lineTo(66 * u, 88 * u)
      ..close();
    canvas.drawPath(k.shift(Offset(1.6 * u, 2 * u)),
        fill(Colors.black.withValues(alpha: 0.5)));
    canvas.drawPath(k, fill(lime));
    // Mane ridges + eye + nostril.
    final detail = stroke(const Color(0xFF243300), 2.2 * u);
    for (var i = 0; i < 3; i++) {
      final x = (55 + i * 3.4) * u;
      canvas.drawLine(Offset(x, (24 + i * 4) * u),
          Offset(x + 3 * u, (44 + i * 5) * u), detail);
    }
    canvas.drawCircle(Offset(39 * u, 33 * u), 2.4 * u, fill(Colors.black));
    canvas.drawCircle(Offset(27 * u, 39 * u), 1.6 * u, fill(Colors.black));
    // Base plinth.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(25 * u, 86 * u, 46 * u, 6 * u), Radius.circular(3 * u)),
      fill(const Color(0xFFF4F7EC)),
    );
  }
}

class _LudoTilePainter extends _TilePainter {
  const _LudoTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Cross board: four coloured home yards + centre home triangle.
    const yard = 34.0;
    final yards = <(Offset, Color)>[
      (const Offset(6, 6), seatColors[0]),
      (const Offset(60, 6), seatColors[1]),
      (const Offset(6, 60), seatColors[3]),
      (const Offset(60, 60), seatColors[2]),
    ];
    for (final (pos, color) in yards) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(pos.dx * u, pos.dy * u, yard * u, yard * u),
            Radius.circular(7 * u)),
        fill(color.withValues(alpha: 0.92)),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH((pos.dx + 6) * u, (pos.dy + 6) * u, 22 * u, 22 * u),
            Radius.circular(5 * u)),
        fill(light ? const Color(0xFFFFFDF6) : const Color(0xFF0B0F04)),
      );
      for (final d in const [
        Offset(11.5, 11.5),
        Offset(22.5, 11.5),
        Offset(11.5, 22.5),
        Offset(22.5, 22.5)
      ]) {
        canvas.drawCircle(Offset((pos.dx + d.dx) * u, (pos.dy + d.dy) * u),
            3.4 * u, fill(color));
        canvas.drawCircle(Offset((pos.dx + d.dx) * u, (pos.dy + d.dy) * u),
            1.5 * u, fill(Colors.white));
      }
    }
    // Track arms (pale cells) between yards.
    final cell =
        fill(light ? const Color(0xFFC9DFA3) : const Color(0xFFE8EFD2));
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 6; j++) {
        if (i == 1 && j > 0) continue; // coloured home column
        canvas.drawRect(
            Rect.fromLTWH(
                (41.5 + i * 6) * u, (4 + j * 6) * u, 5.2 * u, 5.2 * u),
            cell);
        canvas.drawRect(
            Rect.fromLTWH(
                (41.5 + i * 6) * u, (60 + j * 6) * u, 5.2 * u, 5.2 * u),
            cell);
        canvas.drawRect(
            Rect.fromLTWH(
                (4 + j * 6) * u, (41.5 + i * 6) * u, 5.2 * u, 5.2 * u),
            cell);
        canvas.drawRect(
            Rect.fromLTWH(
                (60 + j * 6) * u, (41.5 + i * 6) * u, 5.2 * u, 5.2 * u),
            cell);
      }
    }
    // Centre: four triangles meeting at home.
    final centre = Offset(50 * u, 50 * u);
    final corners = [
      Offset(41 * u, 41 * u),
      Offset(59 * u, 41 * u),
      Offset(59 * u, 59 * u),
      Offset(41 * u, 59 * u),
    ];
    for (var i = 0; i < 4; i++) {
      canvas.drawPath(
        Path()
          ..moveTo(corners[i].dx, corners[i].dy)
          ..lineTo(corners[(i + 1) % 4].dx, corners[(i + 1) % 4].dy)
          ..lineTo(centre.dx, centre.dy)
          ..close(),
        fill([seatColors[1], seatColors[2], seatColors[3], seatColors[0]][i]),
      );
    }
    // Hero die, tilted, bottom-left over the board.
    canvas.save();
    canvas.translate(24 * u, 76 * u);
    canvas.rotate(-0.28);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(1.5 * u, 2 * u), width: 30 * u, height: 30 * u),
          Radius.circular(7 * u)),
      fill(Colors.black.withValues(alpha: 0.5)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 30 * u, height: 30 * u),
          Radius.circular(7 * u)),
      fill(Colors.white),
    );
    for (final d in const [
      Offset(-8, -8),
      Offset(8, -8),
      Offset(0, 0),
      Offset(-8, 8),
      Offset(8, 8)
    ]) {
      canvas.drawCircle(
          Offset(d.dx * u, d.dy * u), 3.2 * u, fill(const Color(0xFF141A08)));
    }
    canvas.restore();
  }
}

class _SnakesTilePainter extends _TilePainter {
  const _SnakesTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Faint 5x5 board grid.
    for (var r = 0; r < 5; r++) {
      for (var c = 0; c < 5; c++) {
        if ((r + c).isEven) {
          canvas.drawRect(
            Rect.fromLTWH(
                (6 + c * 17.6) * u, (6 + r * 17.6) * u, 17.6 * u, 17.6 * u),
            fill(lime.withValues(alpha: light ? 0.22 : 0.07)),
          );
        }
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(6 * u, 6 * u, 88 * u, 88 * u), Radius.circular(6 * u)),
      stroke(
          light ? const Color(0xFFD8CDB8) : const Color(0xFF2A2E42), 1.4 * u),
    );
    // Ladder, right side, leaning.
    final rail = stroke(
        light ? const Color(0xFFE8A100) : const Color(0xFFFFD23F), 3.4 * u);
    canvas.drawLine(Offset(66 * u, 90 * u), Offset(82 * u, 18 * u), rail);
    canvas.drawLine(Offset(80 * u, 90 * u), Offset(96 * u, 18 * u), rail);
    for (var i = 0; i < 5; i++) {
      final t = i / 4;
      canvas.drawLine(
        Offset((68.5 + 13.5 * t) * u, (80 - 54 * t) * u),
        Offset((82.5 + 13.5 * t) * u, (80 - 54 * t) * u),
        stroke(
            light ? const Color(0xFFE8A100) : const Color(0xFFFFD23F), 2.6 * u),
      );
    }
    // Snake: fat S-curve body with belly stripes, head top-left.
    final body = Path()
      ..moveTo(20 * u, 16 * u)
      ..cubicTo(52 * u, 8 * u, 58 * u, 30 * u, 38 * u, 42 * u)
      ..cubicTo(16 * u, 55 * u, 20 * u, 74 * u, 46 * u, 82 * u)
      ..quadraticBezierTo(60 * u, 86 * u, 66 * u, 80 * u);
    canvas.drawPath(body.shift(Offset(1.5 * u, 2 * u)),
        stroke(Colors.black.withValues(alpha: 0.5), 11 * u));
    canvas.drawPath(body, stroke(const Color(0xFF0E5C33), 11 * u));
    canvas.drawPath(body, stroke(const Color(0xFF37D67A), 8.4 * u));
    // Pale belly highlight along the spine.
    canvas.drawPath(body, stroke(const Color(0xFF9BF0BE), 2.2 * u));
    // Head.
    canvas.save();
    canvas.translate(19 * u, 15 * u);
    canvas.rotate(-0.5);
    canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 20 * u, height: 14 * u),
        fill(const Color(0xFF37D67A)));
    canvas.drawCircle(Offset(-3 * u, -3.4 * u), 2.6 * u, fill(Colors.white));
    canvas.drawCircle(Offset(-3 * u, -3.4 * u), 1.3 * u, fill(Colors.black));
    // Forked tongue.
    final tongue = stroke(const Color(0xFFFF4747), 1.8 * u);
    canvas.drawLine(Offset(-10 * u, 1 * u), Offset(-17 * u, 1 * u), tongue);
    canvas.drawLine(Offset(-17 * u, 1 * u), Offset(-21 * u, -2.5 * u), tongue);
    canvas.drawLine(Offset(-17 * u, 1 * u), Offset(-21 * u, 4.5 * u), tongue);
    canvas.restore();
    // Tail rattle dot + a token racing up.
    disc(canvas, Offset(30 * u, 88 * u), 5.5 * u, seatColors[0],
        ring: Colors.white.withValues(alpha: 0.7));
  }
}

class _ConnectFourTilePainter extends _TilePainter {
  const _ConnectFourTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Board frame.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(9 * u, 16 * u, 82 * u, 72 * u), Radius.circular(8 * u)),
      fill(Colors.black.withValues(alpha: 0.5)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(7 * u, 13 * u, 82 * u, 72 * u), Radius.circular(8 * u)),
      fill(const Color(0xFF1D2B5C)),
    );
    // 7x6 holes; a lime diagonal four wins, reds scattered.
    const cols = 7, rows = 6;
    final limeCells = {(1, 4), (2, 3), (3, 2), (4, 1)}; // (col,row) diagonal
    final redCells = {
      (1, 5),
      (2, 5),
      (2, 4),
      (3, 5),
      (3, 4),
      (3, 3),
      (4, 5),
      (5, 5)
    };
    final limeExtra = {(4, 4), (4, 3), (4, 2), (5, 4), (0, 5), (6, 5)};
    for (var c = 0; c < cols; c++) {
      for (var r = 0; r < rows; r++) {
        final center = Offset((16.5 + c * 11) * u, (22.5 + r * 11) * u);
        canvas.drawCircle(center, 4.6 * u, fill(const Color(0xFF0B0F04)));
        if (limeCells.contains((c, r)) || limeExtra.contains((c, r))) {
          disc(canvas, center, 4.6 * u, lime, ring: const Color(0xFF5E8F00));
        } else if (redCells.contains((c, r))) {
          disc(canvas, center, 4.6 * u, const Color(0xFFFF4747),
              ring: const Color(0xFF9E1B1B));
        }
      }
    }
    // Winning diagonal glow line.
    canvas.drawLine(Offset(27.5 * u, 66.5 * u), Offset(60.5 * u, 33.5 * u),
        stroke(Colors.white.withValues(alpha: 0.85), 1.6 * u));
    // Disc dropping in from the top.
    disc(canvas, Offset(60.5 * u, 8 * u), 5.4 * u, lime,
        ring: const Color(0xFF5E8F00));
    canvas.drawLine(Offset(60.5 * u, 15 * u), Offset(60.5 * u, 19 * u),
        stroke(lime.withValues(alpha: 0.6), 2 * u));
  }
}

class _TicTacToeTilePainter extends _TilePainter {
  const _TicTacToeTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Grid, slightly hand-drawn feel via round caps.
    final grid = stroke(const Color(0xFF3A471F), 4.5 * u);
    for (final x in [37.0, 63.0]) {
      canvas.drawLine(Offset(x * u, 12 * u), Offset(x * u, 88 * u), grid);
      canvas.drawLine(Offset(12 * u, x * u), Offset(88 * u, x * u), grid);
    }
    void xMark(double cx, double cy, Color color, double s) {
      final p = stroke(color, 6.5 * u);
      canvas.drawLine(Offset((cx - s) * u, (cy - s) * u),
          Offset((cx + s) * u, (cy + s) * u), p);
      canvas.drawLine(Offset((cx + s) * u, (cy - s) * u),
          Offset((cx - s) * u, (cy + s) * u), p);
    }

    void oMark(double cx, double cy, Color color, double r) {
      canvas.drawCircle(Offset(cx * u, cy * u), r * u, stroke(color, 6.5 * u));
    }

    // X wins on the diagonal; O fights back.
    xMark(24.5, 24.5, light ? const Color(0xFF4C9A06) : lime, 7.5);
    oMark(50, 24.5, const Color(0xFFFF4747), 8);
    oMark(75.5, 24.5, const Color(0xFFFF4747), 8);
    oMark(24.5, 50, const Color(0xFFFF4747), 8);
    xMark(50, 50, light ? const Color(0xFF4C9A06) : lime, 7.5);
    xMark(75.5, 75.5, light ? const Color(0xFF4C9A06) : lime, 7.5);
    oMark(50, 75.5, const Color(0xFFFF4747), 8);
    // Winning strike.
    canvas.drawLine(
        Offset(15 * u, 15 * u),
        Offset(85 * u, 85 * u),
        stroke(
            light
                ? const Color(0xFF2B2B2B).withValues(alpha: 0.75)
                : Colors.white.withValues(alpha: 0.9),
            2.4 * u));
  }
}

class _DiceTilePainter extends _TilePainter {
  const _DiceTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    void die(double cx, double cy, double size, double angle, int pips,
        Color face, Color pip) {
      canvas.save();
      canvas.translate(cx * u, cy * u);
      canvas.rotate(angle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(1.5 * u, 2.5 * u),
                width: size * u,
                height: size * u),
            Radius.circular(size * 0.22 * u)),
        fill(Colors.black.withValues(alpha: 0.5)),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: size * u, height: size * u),
            Radius.circular(size * 0.22 * u)),
        fill(face),
      );
      final o = size * 0.27;
      final spots = switch (pips) {
        5 => [(-o, -o), (o, -o), (0.0, 0.0), (-o, o), (o, o)],
        3 => [(-o, -o), (0.0, 0.0), (o, o)],
        _ => [(0.0, 0.0)],
      };
      for (final (x, y) in spots) {
        canvas.drawCircle(Offset(x * u, y * u), size * 0.1 * u, fill(pip));
      }
      canvas.restore();
    }

    die(38, 42, 46, -0.22, 5, lime, Colors.black);
    die(68, 66, 38, 0.3, 3, Colors.white, const Color(0xFF141A08));
    // Sparkle accents.
    for (final (x, y, s) in [(80.0, 22.0, 5.0), (16.0, 78.0, 4.0)]) {
      final p = Path()
        ..moveTo(x * u, (y - s) * u)
        ..quadraticBezierTo(x * u, y * u, (x + s) * u, y * u)
        ..quadraticBezierTo(x * u, y * u, x * u, (y + s) * u)
        ..quadraticBezierTo(x * u, y * u, (x - s) * u, y * u)
        ..quadraticBezierTo(x * u, y * u, x * u, (y - s) * u);
      canvas.drawPath(
          p,
          fill(light
              ? const Color(0xFF4C9A06).withValues(alpha: 0.85)
              : lime.withValues(alpha: 0.8)));
    }
  }
}

/// Punchline: big lime speech bubble with a "?", smaller bubbles laughing
/// along — anonymous answers, one gets the votes.
class _PunchlineTilePainter extends _TilePainter {
  const _PunchlineTilePainter(super.light);

  void bubble(Canvas canvas, double u, double x, double y, double w, double h,
      Color color,
      {bool tailLeft = true}) {
    final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x * u, y * u, w * u, h * u), Radius.circular(9 * u));
    // Shadow + body + tail.
    canvas.drawRRect(rect.shift(Offset(1.5 * u, 2.5 * u)),
        fill(Colors.black.withValues(alpha: 0.5)));
    final tail = Path();
    final tx = tailLeft ? x + w * 0.22 : x + w * 0.62;
    tail
      ..moveTo(tx * u, (y + h - 1) * u)
      ..lineTo((tx + (tailLeft ? -4 : 12)) * u, (y + h + 11) * u)
      ..lineTo((tx + 14) * u, (y + h - 1) * u)
      ..close();
    canvas.drawPath(tail, fill(color));
    canvas.drawRRect(rect, fill(color));
  }

  @override
  void paintArt(Canvas canvas, double u) {
    // Back bubbles (other players' anonymous answers).
    bubble(canvas, u, 52, 8, 40, 26, const Color(0xFF2A3318), tailLeft: false);
    bubble(canvas, u, 6, 58, 34, 22,
        light ? const Color(0xFFFFD6E4) : Colors.white.withValues(alpha: 0.85));
    // Main lime bubble.
    bubble(canvas, u, 14, 16, 58, 44, pink);
    // "?" in the main bubble.
    final tp = TextPainter(
      text: TextSpan(
        text: '?',
        style: TextStyle(
          fontSize: 38 * u,
          fontWeight: FontWeight.w900,
          color: Colors.black,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(43 * u - tp.width / 2, 38 * u - tp.height / 2));
    // Laugh dots in the white bubble + vote check.
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(Offset((16 + i * 8) * u, 69 * u), 2.4 * u,
          fill(const Color(0xFF141A08)));
    }
    canvas.drawCircle(Offset(76 * u, 66 * u), 11 * u, fill(lime));
    final check = Path()
      ..moveTo(70 * u, 66 * u)
      ..lineTo(74.5 * u, 70.5 * u)
      ..lineTo(82 * u, 61 * u);
    canvas.drawPath(check, stroke(Colors.black, 3.4 * u));
    // Sparkles.
    for (final (x, y, s) in [(88.0, 44.0, 4.5), (10.0, 10.0, 3.5)]) {
      final p = Path()
        ..moveTo(x * u, (y - s) * u)
        ..quadraticBezierTo(x * u, y * u, (x + s) * u, y * u)
        ..quadraticBezierTo(x * u, y * u, x * u, (y + s) * u)
        ..quadraticBezierTo(x * u, y * u, (x - s) * u, y * u)
        ..quadraticBezierTo(x * u, y * u, x * u, (y - s) * u);
      canvas.drawPath(
          p,
          fill(light
              ? const Color(0xFF4C9A06).withValues(alpha: 0.85)
              : lime.withValues(alpha: 0.85)));
    }
  }
}

/// Uno: a fanned hand of four colour cards with big glyphs, one wild
/// peeking behind — match, skip, +2, shout UNO.
class _UnoTilePainter extends _TilePainter {
  const _UnoTilePainter(super.light);

  void card(Canvas canvas, double u, double cx, double cy, double angle,
      Color color, String glyph, Color ink) {
    canvas.save();
    canvas.translate(cx * u, cy * u);
    canvas.rotate(angle);
    const w = 34.0, h = 50.0;
    final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(1.5 * u, 2.5 * u), width: w * u, height: h * u),
        Radius.circular(5 * u));
    canvas.drawRRect(rect, fill(Colors.black.withValues(alpha: 0.5)));
    final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w * u, height: h * u),
        Radius.circular(5 * u));
    canvas.drawRRect(body, fill(Colors.white));
    final inner = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset.zero, width: (w - 5) * u, height: (h - 5) * u),
        Radius.circular(4 * u));
    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: w * u, height: h * u),
        fill(color));
    canvas.save();
    canvas.rotate(-0.6);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset.zero, width: w * 1.2 * u, height: h * 0.6 * u),
        fill(Colors.white.withValues(alpha: 0.28)));
    canvas.restore();
    canvas.restore();
    final tp = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
            fontSize: 19 * u, fontWeight: FontWeight.w900, color: ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  void paintArt(Canvas canvas, double u) {
    card(canvas, u, 26, 54, -0.38, const Color(0xFF3FA9F5), '7', Colors.white);
    card(canvas, u, 44, 46, -0.13, const Color(0xFF2ED573), '⊘', Colors.white);
    card(canvas, u, 62, 46, 0.13, const Color(0xFFFFC61A), '+2',
        const Color(0xFF3A2E00));
    card(canvas, u, 79, 54, 0.38, const Color(0xFFFF4747), '★', Colors.white);
  }
}

/// Reversi: green-felt 8x8 mini board, centre four discs, a black disc
/// just landed (gold ring) with its flip wave rolling out — one disc
/// caught mid-flip as a squashed ellipse — and legal-move dots waiting.
class _ReversiTilePainter extends _TilePainter {
  const _ReversiTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    const origin = 8.0, boardSize = 84.0, cell = boardSize / 8;
    Offset centre(int row, int col) => Offset(
        (origin + (col + 0.5) * cell) * u, (origin + (row + 0.5) * cell) * u);

    // Felt board with soft shadow and rounded corners.
    final boardRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(origin * u, origin * u, boardSize * u, boardSize * u),
        Radius.circular(9 * u));
    canvas.drawRRect(boardRect.shift(Offset(1.5 * u, 2.5 * u)),
        fill(Colors.black.withValues(alpha: 0.5)));
    canvas.save();
    canvas.clipRRect(boardRect);
    canvas.drawRect(
      Rect.fromLTWH(origin * u, origin * u, boardSize * u, boardSize * u),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: light
              ? const [Color(0xFF2FA85C), Color(0xFF1C7A40)]
              : const [Color(0xFF176B41), Color(0xFF0B4426)],
        ).createShader(Rect.fromLTWH(
            origin * u, origin * u, boardSize * u, boardSize * u)),
    );
    // Subtle checker + grid lines.
    for (var r = 0; r < 8; r++) {
      for (var c = 0; c < 8; c++) {
        if ((r + c).isEven) {
          canvas.drawRect(
            Rect.fromLTWH((origin + c * cell) * u, (origin + r * cell) * u,
                cell * u, cell * u),
            fill(Colors.white.withValues(alpha: light ? 0.10 : 0.06)),
          );
        }
      }
    }
    final grid = stroke(Colors.black.withValues(alpha: 0.28), 0.9 * u);
    for (var i = 1; i < 8; i++) {
      canvas.drawLine(Offset((origin + i * cell) * u, origin * u),
          Offset((origin + i * cell) * u, (origin + boardSize) * u), grid);
      canvas.drawLine(Offset(origin * u, (origin + i * cell) * u),
          Offset((origin + boardSize) * u, (origin + i * cell) * u), grid);
    }
    canvas.restore();
    canvas.drawRRect(
        boardRect, stroke(emerald.withValues(alpha: 0.65), 1.6 * u));

    const black = Color(0xFF14161C);
    const white = Color(0xFFF4F6FA);
    // Centre four (white main diagonal) + a small mid-game cluster.
    disc(canvas, centre(3, 3), 4.8 * u, white);
    disc(canvas, centre(3, 4), 4.8 * u, black);
    disc(canvas, centre(4, 3), 4.8 * u, black);
    disc(canvas, centre(4, 4), 4.8 * u, white);
    disc(canvas, centre(5, 5), 4.8 * u, white);
    disc(canvas, centre(2, 5), 4.8 * u, white);
    disc(canvas, centre(1, 4), 4.8 * u, white);
    disc(canvas, centre(5, 2), 4.8 * u, black);
    disc(canvas, centre(6, 4), 4.8 * u, black);
    // Just-placed black disc, gold last-move ring.
    disc(canvas, centre(2, 3), 4.8 * u, black);
    canvas.drawCircle(centre(2, 3), 5.6 * u, stroke(gold, 1.7 * u));
    // Disc caught mid-flip: squashed ellipse, half black half white.
    final flipCentre = centre(4, 5);
    canvas.drawOval(
        Rect.fromCenter(
            center: flipCentre + Offset(0, 0.8 * u),
            width: 4.4 * u,
            height: 8.6 * u),
        fill(Colors.black.withValues(alpha: 0.45)));
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(
        flipCentre.dx - 2.2 * u, flipCentre.dy - 4.3 * u, 2.2 * u, 8.6 * u));
    canvas.drawOval(
        Rect.fromCenter(center: flipCentre, width: 4.4 * u, height: 8.6 * u),
        fill(black));
    canvas.restore();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(
        flipCentre.dx, flipCentre.dy - 4.3 * u, 2.2 * u, 8.6 * u));
    canvas.drawOval(
        Rect.fromCenter(center: flipCentre, width: 4.4 * u, height: 8.6 * u),
        fill(white));
    canvas.restore();
    // Legal-move dots for the next player.
    for (final (r, c) in [(2, 2), (5, 3), (3, 6), (6, 6)]) {
      canvas.drawCircle(
          centre(r, c), 2.1 * u, fill(Colors.white.withValues(alpha: 0.55)));
    }
  }
}

/// Dots and Boxes: 5x5 dot grid, a few boxes already claimed in seat
/// colours, one three-sided box glowing gold with its missing edge
/// dashed in white — the next tap takes it.
class _DotsTilePainter extends _TilePainter {
  const _DotsTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    // Grid stops at 80 units so the name/badge strip stays clear.
    const origin = 11.0, cell = 17.25;
    Offset dot(int row, int col) =>
        Offset((origin + col * cell) * u, (origin + row * cell) * u);
    // Edge ids mirror the game: h row * 4 + col, v 20 + row * 5 + col.
    (Offset, Offset) ends(int edge) {
      if (edge < 20) {
        final row = edge ~/ 4, col = edge % 4;
        return (dot(row, col), dot(row, col + 1));
      }
      final v = edge - 20;
      final row = v ~/ 5, col = v % 5;
      return (dot(row, col), dot(row + 1, col));
    }

    int h(int row, int col) => row * 4 + col;
    int v(int row, int col) => 20 + row * 5 + col;

    // Claimed boxes (row, col, seat) and their four edges.
    const claimedBoxes = [(0, 1, 2), (1, 0, 0), (2, 2, 3), (3, 1, 1)];
    // Extra claimed edges around the glowing three-sided box (2, 0)
    // and a couple of stray moves elsewhere.
    final claimedEdges = <int, Color>{
      h(2, 0): seatColors[1], // top of the glowing box
      v(2, 0): seatColors[0], // its left
      h(3, 0): seatColors[2], // its bottom; right edge still missing
      h(0, 3): seatColors[3],
      v(0, 4): seatColors[0],
      h(4, 3): seatColors[2],
    };
    for (final (row, col, seat) in claimedBoxes) {
      claimedEdges[h(row, col)] = seatColors[seat];
      claimedEdges[h(row + 1, col)] = seatColors[seat];
      claimedEdges[v(row, col)] = seatColors[seat];
      claimedEdges[v(row, col + 1)] = seatColors[seat];
    }

    // Box fills first: claimed in seat colour, glowing box in gold.
    for (final (row, col, seat) in claimedBoxes) {
      final rect = Rect.fromLTWH((origin + col * cell + 1.6) * u,
          (origin + row * cell + 1.6) * u, (cell - 3.2) * u, (cell - 3.2) * u);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(3.5 * u)),
        fill(seatColors[seat].withValues(alpha: light ? 0.55 : 0.5)),
      );
    }
    final glowRect = Rect.fromLTWH((origin + 1.6) * u,
        (origin + 2 * cell + 1.6) * u, (cell - 3.2) * u, (cell - 3.2) * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(glowRect, Radius.circular(3.5 * u)),
      fill(gold.withValues(alpha: light ? 0.45 : 0.35)),
    );

    // Faint guides for every unclaimed edge.
    final guide = stroke(
        (light ? const Color(0xFF8A7D63) : Colors.white)
            .withValues(alpha: light ? 0.45 : 0.28),
        1.8 * u);
    for (var edge = 0; edge < 40; edge++) {
      if (claimedEdges.containsKey(edge)) continue;
      final (a, b) = ends(edge);
      canvas.drawLine(
          Offset.lerp(a, b, 0.16)!, Offset.lerp(b, a, 0.16)!, guide);
    }

    // Claimed edges: thick rounded seat-colour lines with shadow.
    for (final entry in claimedEdges.entries) {
      final (a, b) = ends(entry.key);
      canvas.drawLine(a + Offset(0, 1.2 * u), b + Offset(0, 1.2 * u),
          stroke(Colors.black.withValues(alpha: 0.4), 4.6 * u));
      canvas.drawLine(a, b, stroke(entry.value, 4.2 * u));
    }

    // The missing edge of the glowing box, dashed white: tap here.
    final (ma, mb) = ends(v(2, 1));
    final dash =
        stroke(light ? const Color(0xFF3A2E00) : Colors.white, 3.4 * u);
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        Offset.lerp(ma, mb, 0.08 + i * 0.32)!,
        Offset.lerp(ma, mb, 0.30 + i * 0.32)!,
        dash,
      );
    }

    // Dots on top of every joint.
    for (var row = 0; row <= 4; row++) {
      for (var col = 0; col <= 4; col++) {
        canvas.drawCircle(dot(row, col) + Offset(0, 0.8 * u), 2.7 * u,
            fill(Colors.black.withValues(alpha: 0.4)));
        canvas.drawCircle(dot(row, col), 2.7 * u,
            fill(light ? const Color(0xFF2B2118) : const Color(0xFFF6F7FB)));
      }
    }
  }
}

/// Battleship: ocean targeting grid, a steel warship under a red
/// crosshair, splash rings where the last shell missed and an
/// explosion star where one hit.
class _BattleshipTilePainter extends _TilePainter {
  const _BattleshipTilePainter(super.light);

  @override
  void paintArt(Canvas canvas, double u) {
    const origin = 7.0, boardSize = 86.0, cell = boardSize / 6;
    final boardRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(origin * u, origin * u, boardSize * u, boardSize * u),
        Radius.circular(10 * u));
    canvas.drawRRect(boardRect.shift(Offset(1.5 * u, 2.5 * u)),
        fill(Colors.black.withValues(alpha: 0.5)));
    canvas.save();
    canvas.clipRRect(boardRect);
    canvas.drawRect(
      Rect.fromLTWH(origin * u, origin * u, boardSize * u, boardSize * u),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: light
              ? const [Color(0xFF7ED6F2), Color(0xFF2FA8D8)]
              : const [Color(0xFF0B4A75), Color(0xFF062544)],
        ).createShader(Rect.fromLTWH(
            origin * u, origin * u, boardSize * u, boardSize * u)),
    );
    // Targeting grid + checker shimmer.
    for (var r = 0; r < 6; r++) {
      for (var c = 0; c < 6; c++) {
        if ((r + c).isEven) {
          canvas.drawRect(
            Rect.fromLTWH((origin + c * cell) * u, (origin + r * cell) * u,
                cell * u, cell * u),
            fill(Colors.white.withValues(alpha: light ? 0.14 : 0.07)),
          );
        }
      }
    }
    final grid = stroke(Colors.white.withValues(alpha: 0.30), 0.9 * u);
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset((origin + i * cell) * u, origin * u),
          Offset((origin + i * cell) * u, (origin + boardSize) * u), grid);
      canvas.drawLine(Offset(origin * u, (origin + i * cell) * u),
          Offset((origin + boardSize) * u, (origin + i * cell) * u), grid);
    }
    // Wave squiggles.
    final wave = stroke(Colors.white.withValues(alpha: 0.5), 1.8 * u);
    for (final (wx, wy) in [(16.0, 82.0), (58.0, 86.0), (80.0, 74.0)]) {
      final path = Path()..moveTo(wx * u, wy * u);
      for (var i = 0; i < 3; i++) {
        path.quadraticBezierTo((wx + 3 + i * 6) * u, (wy - 3) * u,
            (wx + 6 + i * 6) * u, wy * u);
      }
      canvas.drawPath(path, wave);
    }
    canvas.restore();
    canvas.drawRRect(
        boardRect, stroke(ocean.withValues(alpha: 0.7), 1.6 * u));

    // Warship, bow to the right, riding mid-board.
    final hull = Path()
      ..moveTo(14 * u, 58 * u)
      ..lineTo(74 * u, 58 * u)
      ..quadraticBezierTo(86 * u, 58 * u, 88 * u, 50 * u) // bow point
      ..lineTo(80 * u, 64 * u)
      ..quadraticBezierTo(78 * u, 69 * u, 70 * u, 69 * u)
      ..lineTo(24 * u, 69 * u)
      ..quadraticBezierTo(16 * u, 69 * u, 14 * u, 58 * u)
      ..close();
    canvas.drawPath(hull.shift(Offset(1.2 * u, 2 * u)),
        fill(Colors.black.withValues(alpha: 0.45)));
    canvas.drawPath(
        hull,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: light
                ? const [Color(0xFF8FA6BC), Color(0xFF54687E)]
                : const [Color(0xFFB8C7D9), Color(0xFF6E87A3)],
          ).createShader(Rect.fromLTWH(14 * u, 50 * u, 74 * u, 20 * u)));
    // Deck stripe + portholes.
    canvas.drawLine(Offset(16 * u, 60.5 * u), Offset(82 * u, 60.5 * u),
        stroke(const Color(0xFF33475E), 1.6 * u));
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(Offset((26 + i * 9) * u, 65 * u), 1.7 * u,
          fill(const Color(0xFF22344A)));
    }
    // Bridge tower + mast.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(42 * u, 40 * u, 14 * u, 18 * u),
            Radius.circular(2.5 * u)),
        fill(light ? const Color(0xFF54687E) : const Color(0xFF93A9BF)));
    canvas.drawRect(Rect.fromLTWH(44.5 * u, 43 * u, 9 * u, 3.4 * u),
        fill(const Color(0xFF22344A)));
    canvas.drawLine(Offset(49 * u, 40 * u), Offset(49 * u, 29 * u),
        stroke(light ? const Color(0xFF33475E) : const Color(0xFFD7E3EF), 2 * u));
    canvas.drawPath(
        Path()
          ..moveTo(49 * u, 29 * u)
          ..lineTo(58 * u, 32 * u)
          ..lineTo(49 * u, 35 * u)
          ..close(),
        fill(danger));
    // Turrets with barrels (fore + aft).
    for (final tx in [30.0, 66.0]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH((tx - 6) * u, 51 * u, 12 * u, 7 * u),
              Radius.circular(3 * u)),
          fill(light ? const Color(0xFF54687E) : const Color(0xFF93A9BF)));
      canvas.drawLine(
          Offset((tx + 4) * u, 53 * u),
          Offset((tx + 14) * u, 47 * u),
          stroke(const Color(0xFF33475E), 2.6 * u));
    }

    // Red crosshair locked on the bow.
    final target = Offset(78 * u, 30 * u);
    final cross = stroke(danger, 2.6 * u);
    canvas.drawCircle(target, 10 * u, cross);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(target + d * 12 * u, target + d * 17 * u, cross);
    }
    canvas.drawCircle(target, 2 * u, fill(danger));

    // Explosion star on the stern deck.
    final boom = Offset(24 * u, 44 * u);
    Path star(double outer, double inner, double rotation) {
      final path = Path();
      for (var k = 0; k < 16; k++) {
        final angle = rotation + k * 3.14159265 / 8;
        final r = k.isEven ? outer : inner;
        final point =
            boom + Offset(r * u * math.cos(angle), r * u * math.sin(angle));
        if (k == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      return path..close();
    }

    canvas.drawPath(star(11, 5, 0.2), fill(const Color(0xFFFF7A1A)));
    canvas.drawPath(star(7, 3.2, 0.55), fill(gold));

    // Splash rings top-left: the miss (clear of the name/badge strip).
    for (final r in [3.5, 6.5, 9.5]) {
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(20 * u, 24 * u), width: r * 2 * u, height: r * 1.1 * u),
          stroke(Colors.white.withValues(alpha: 0.75), 1.8 * u));
    }
  }

}
