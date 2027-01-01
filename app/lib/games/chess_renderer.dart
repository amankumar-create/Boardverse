import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Chess board renderer. The server is authoritative: it sends the position
/// as FEN plus `legalMoves` (from-square -> destinations) for the side to
/// move, so this widget only renders and collects tap intents — no chess
/// rules are duplicated in Dart. Seat 0 is White, seat 1 is Black; the board
/// flips so your pieces are always at the bottom.
Widget chessRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _ChessBoard(room: room, myUserId: myUserId, sendMove: sendMove);

const _glyphs = {
  'k': '♚',
  'q': '♛',
  'r': '♜',
  'b': '♝',
  'n': '♞',
  'p': '♟',
};
const _values = {'p': 1, 'n': 3, 'b': 3, 'r': 5, 'q': 9, 'k': 0};

// Piece colours: cream-white with a near-black outline vs near-black with a
// cream outline, so both sides read instantly on light and dark squares.
const _whiteFill = Color(0xFFFFFBEB);
const _whiteOutline = Color(0xFF141414);
const _blackFill = Color(0xFF0D0D0D);
const _blackOutline = Color(0xFFFFF3C4);
// Board squares: pale lime-cream light, deep olive dark.
const _lightSquare = Color(0xFFDCE8B4);
const _darkSquare = Color(0xFF3F5226);

class _ChessBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _ChessBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_ChessBoard> createState() => _ChessBoardState();
}

/// One piece sliding from [from] to [to] during a move animation.
class _Slider {
  final String piece;
  final String from;
  final String to;
  const _Slider(this.piece, this.from, this.to);
}

class _ChessBoardState extends State<_ChessBoard>
    with SingleTickerProviderStateMixin {
  String? _selected;

  // Move animation: pieces slide in an overlay above the static grid.
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _sliders = const [];
          _victim = null;
        });
        // Check sting lands with the piece, then queued turn/win
        // sounds release.
        if (_pendingCheckSound) {
          _pendingCheckSound = false;
          AudioManager.instance.play(AudioEvent.check);
        }
        AudioManager.instance.endAnimation('chess-slide-$hashCode');
      }
    });
  bool _pendingCheckSound = false;
  List<_Slider> _sliders = const [];
  ({String piece, String square})? _victim;

  @override
  void dispose() {
    AudioManager.instance.endAnimation('chess-slide-$hashCode');
    _anim.dispose();
    super.dispose();
  }

  static String _placement(String? fen) => (fen ?? '').split(' ').first;

  @override
  void didUpdateWidget(_ChessBoard old) {
    super.didUpdateWidget(old);
    final oldFen = old.room.state?['fen'] as String?;
    final newFen = widget.room.state?['fen'] as String?;
    if (_placement(oldFen) == _placement(newFen)) {
      // Server confirm of my optimistic move: placement unchanged, but
      // check may newly be true (optimistic state can't know). The
      // piece already landed, so the sting is in sync now.
      if (old.room.state?['check'] != true &&
          widget.room.state?['check'] == true &&
          !_anim.isAnimating) {
        AudioManager.instance.play(AudioEvent.check);
      }
      return;
    }
    // New position arrived: the old selection no longer means anything.
    _selected = null;
    _maybeAnimate(old, oldFen, newFen);
  }

  /// Starts a slide animation if this update is exactly one move from the
  /// previously shown position. Skips first load, room change, multi-move
  /// jumps (reconnect catch-up) and optimistic rollback (source square is
  /// empty in the optimistic position, so no slider is found).
  void _maybeAnimate(_ChessBoard old, String? oldFen, String? newFen) {
    if (old.room.code != widget.room.code) return;
    if (oldFen == null || oldFen.isEmpty || newFen == null) return;
    final oldMoves = (old.room.state?['moves'] as List?)?.length;
    final newMoves = (widget.room.state?['moves'] as List?)?.length;
    if (oldMoves != null && newMoves != null && newMoves - oldMoves != 1) {
      // Optimistic state may not append to moves; only reject clear jumps.
      if (newMoves - oldMoves > 1) return;
    }
    final lastMove = widget.room.state?['lastMove'] as Map?;
    final from = lastMove?['from'] as String?;
    final to = lastMove?['to'] as String?;
    if (from == null || to == null || from == to) return;
    final oldPieces = _pieces(oldFen);
    final newPieces = _pieces(newFen);
    final moving = oldPieces[from];
    final landed = newPieces[to];
    if (moving == null || landed == null) return;
    if (_isMine(moving, true) != _isMine(landed, true)) return;

    final sliders = [_Slider(moving, from, to)];
    ({String piece, String square})? victim;
    final captured = oldPieces[to];
    if (captured != null && _isMine(captured, true) != _isMine(moving, true)) {
      victim = (piece: captured, square: to);
    }
    final fromFile = from.codeUnitAt(0) - 97;
    final toFile = to.codeUnitAt(0) - 97;
    if (moving.toLowerCase() == 'k' && (toFile - fromFile).abs() == 2) {
      // Castling: rook swings over the king.
      final rank = from[1];
      final rookFrom = toFile > fromFile ? 'h$rank' : 'a$rank';
      final rookTo = toFile > fromFile ? 'f$rank' : 'd$rank';
      final rook = oldPieces[rookFrom];
      if (rook != null) sliders.add(_Slider(rook, rookFrom, rookTo));
    } else if (moving.toLowerCase() == 'p' &&
        fromFile != toFile &&
        captured == null) {
      // En passant: victim pawn sits beside the mover's origin.
      final victimSquare = '${to[0]}${from[1]}';
      final pawn = oldPieces[victimSquare];
      if (pawn != null) victim = (piece: pawn, square: victimSquare);
    }
    _sliders = sliders;
    _victim = victim;
    // Thock/capture at slide start — own optimistic move and opponent
    // broadcast both animate through here, so one hook, no double.
    // (Server confirm doesn't re-animate: placement is unchanged.)
    AudioManager.instance.beginAnimation('chess-slide-$hashCode');
    AudioManager.instance
        .play(victim != null ? AudioEvent.pieceCapture : AudioEvent.pieceMove);
    _pendingCheckSound = widget.room.state?['check'] == true;
    // Restart even if a previous slide is mid-flight (rapid bot reply):
    // the static grid already shows the newest position underneath.
    _anim.forward(from: 0);
  }

  /// square name ("e4") -> piece char (uppercase = White), from FEN.
  Map<String, String> _pieces(String fen) {
    final pieces = <String, String>{};
    final rows = fen.split(' ').first.split('/');
    for (var r = 0; r < rows.length && r < 8; r++) {
      var f = 0;
      for (final ch in rows[r].split('')) {
        final empty = int.tryParse(ch);
        if (empty != null) {
          f += empty;
        } else {
          pieces['${'abcdefgh'[f]}${8 - r}'] = ch;
          f++;
        }
      }
    }
    return pieces;
  }

  /// from-square -> list of {to, promotion?} for the side to move.
  Map<String, List<Map<String, dynamic>>> _legalMoves(Json state) {
    final raw = (state['legalMoves'] as Map?) ?? {};
    return raw.map((k, v) => MapEntry(
          '$k',
          ((v as List?) ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
        ));
  }

  bool _isMine(String piece, bool iAmWhite) =>
      iAmWhite == (piece == piece.toUpperCase());

  Future<void> _tapSquare(
    String square,
    Map<String, String> pieces,
    Map<String, List<Map<String, dynamic>>> legal,
    bool myTurn,
    bool iAmWhite,
  ) async {
    if (!myTurn) return;
    final selected = _selected;
    if (selected != null && selected != square) {
      final dests =
          (legal[selected] ?? []).where((d) => d['to'] == square).toList();
      if (dests.isNotEmpty) {
        if (dests.any((d) => d['promotion'] != null)) {
          final promo = await _promotionPicker(iAmWhite);
          if (promo == null || !mounted) return;
          widget.sendMove({'from': selected, 'to': square, 'promotion': promo});
        } else {
          widget.sendMove({'from': selected, 'to': square});
        }
        setState(() => _selected = null);
        return;
      }
    }
    final piece = pieces[square];
    setState(() {
      _selected = (piece != null &&
              _isMine(piece, iAmWhite) &&
              (legal[square]?.isNotEmpty ?? false))
          ? (selected == square ? null : square)
          : null;
    });
  }

  Future<String?> _promotionPicker(bool iAmWhite) {
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.pal.panel,
        title: const Text('Promote to'),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final p in ['q', 'r', 'b', 'n'])
              IconButton(
                iconSize: 44,
                onPressed: () => Navigator.pop(context, p),
                icon: _pieceGlyph(iAmWhite ? p.toUpperCase() : p, fontSize: 44),
              ),
          ],
        ),
      ),
    );
  }

  /// One chess piece: filled glyph painted twice — contrasting outline
  /// (stroke) behind, fill in front — so White (cream/black outline) and
  /// Black (near-black/cream outline) are unmistakable on either square
  /// colour. U+FE0E forces text presentation so platforms don't substitute
  /// a grey colour-emoji glyph that ignores [TextStyle.color].
  Widget _pieceGlyph(String piece,
      {double opacity = 1, double scale = 1, double fontSize = 40}) {
    final isWhite = piece == piece.toUpperCase();
    // Pawns are drawn as vectors, never the ♟/♙ glyph: on iOS that code
    // point resolves to a grey colour-emoji pawn for BOTH sides, ignoring
    // text colour and U+FE0E (back-rank glyphs render as text fine).
    if (piece.toLowerCase() == 'p') {
      return Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: CustomPaint(
            key: Key(isWhite ? 'chess-pawn-white' : 'chess-pawn-black'),
            size: Size(fontSize * 0.58, fontSize * 0.78),
            painter: ChessPawnPainter(
              fill: isWhite ? _whiteFill : _blackFill,
              outline: isWhite ? _whiteOutline : _blackOutline,
            ),
          ),
        ),
      );
    }
    final glyph = '${_glyphs[piece.toLowerCase()]}'
        '\uFE0E';
    final strokeWidth = (fontSize * 0.09).clamp(1.2, 4.0);
    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                glyph,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = strokeWidth
                    ..strokeJoin = StrokeJoin.round
                    ..color = isWhite ? _whiteOutline : _blackOutline,
                  shadows: const [
                    Shadow(
                        color: Color(0x66000000),
                        blurRadius: 2,
                        offset: Offset(0, 1)),
                  ],
                ),
              ),
              Text(
                glyph,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1,
                  color: isWhite ? _whiteFill : _blackFill,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _capturedRow(
      String name, String kingPiece, List<String> captured, int materialDiff) {
    final sorted = [...captured]..sort((a, b) => (_values[b.toLowerCase()] ?? 0)
        .compareTo(_values[a.toLowerCase()] ?? 0));
    return Row(
      children: [
        _pieceGlyph(kingPiece, fontSize: 16),
        const SizedBox(width: 2),
        Text(name,
            style: TextStyle(
                color: context.pal.muted,
                fontWeight: FontWeight.w700,
                fontSize: 12.5)),
        const SizedBox(width: 6),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final p in sorted) _pieceGlyph(p, fontSize: 18),
              ],
            ),
          ),
        ),
        if (materialDiff != 0)
          Text(materialDiff > 0 ? '+$materialDiff' : '$materialDiff',
              style: TextStyle(
                  color: context.pal.fg(lime),
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final fen = state['fen'] as String? ?? '';
    final pieces = _pieces(fen);
    final legal = _legalMoves(state);
    final mySeat = room.seatOf(widget.myUserId);
    final iAmWhite = mySeat != 1; // spectators see White's view
    final myTurn = room.isMyTurn(widget.myUserId);
    final status = state['status'] as String? ?? 'playing';
    final inCheck = state['check'] == true;
    final lastMove = state['lastMove'] as Map?;
    final capturedByWhite =
        ((state['capturedByWhite'] as List?) ?? []).map((e) => '$e').toList();
    final capturedByBlack =
        ((state['capturedByBlack'] as List?) ?? []).map((e) => '$e').toList();
    int material(List<String> bag) =>
        bag.fold(0, (sum, p) => sum + (_values[p.toLowerCase()] ?? 0));
    final whiteDiff = material(capturedByWhite) - material(capturedByBlack);

    final destsOfSelected = _selected == null
        ? const <String>{}
        : (legal[_selected] ?? []).map((d) => '${d['to']}').toSet();

    // King of the side to move glows red when in check.
    String? checkedKing;
    if (inCheck) {
      final whiteToMove = fen.split(' ').length > 1 && fen.split(' ')[1] == 'w';
      checkedKing = pieces.entries
          .where((e) => e.value == (whiteToMove ? 'K' : 'k'))
          .map((e) => e.key)
          .firstOrNull;
    }

    final files = iAmWhite ? 'abcdefgh' : 'hgfedcba';
    final ranks =
        iAmWhite ? [8, 7, 6, 5, 4, 3, 2, 1] : [1, 2, 3, 4, 5, 6, 7, 8];

    String seatName(int seat) =>
        seat < room.seats.length ? room.seats[seat].displayName : '?';
    final topSeat = iAmWhite ? 1 : 0;
    final bottomSeat = iAmWhite ? 0 : 1;

    final statusText = switch (status) {
      'checkmate' => 'Checkmate 🏆',
      'stalemate' => 'Stalemate — draw',
      'draw' => 'Draw',
      'check' => myTurn ? 'Check! Your move' : 'Check!',
      _ => state['optimistic'] == true
          ? 'Move sent…'
          : myTurn
              ? (_selected == null
                  ? 'Your move — tap a piece'
                  : 'Tap a highlighted square')
              : (room.seats.any((s) => s.bot && s.id != widget.myUserId)
                  ? '🤖 thinking…'
                  : 'Waiting for opponent…'),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _capturedRow(
          seatName(topSeat),
          topSeat == 0 ? 'K' : 'k',
          topSeat == 0 ? capturedByWhite : capturedByBlack,
          topSeat == 0 ? whiteDiff : -whiteDiff,
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.pal.light
                ? const Color(0xFF66713F)
                : const Color(0xFF0A0D05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.pal.border),
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              children: [
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 8),
                  itemCount: 64,
                  itemBuilder: (_, i) {
                    final file = files[i % 8];
                    final rank = ranks[i ~/ 8];
                    final square = '$file$rank';
                    final piece = pieces[square];
                    final light = (file.codeUnitAt(0) - 97 + rank) % 2 == 1;
                    final isSelected = square == _selected;
                    final isDest = destsOfSelected.contains(square);
                    final isLast = lastMove != null &&
                        (lastMove['from'] == square ||
                            lastMove['to'] == square);
                    final isChecked = square == checkedKing;
                    final base = light ? _lightSquare : _darkSquare;
                    return GestureDetector(
                      onTap: () =>
                          _tapSquare(square, pieces, legal, myTurn, iAmWhite),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isChecked
                              ? const Color(0xFFFF5D5D)
                              : isSelected
                                  ? lime
                                  : isLast
                                      ? Color.alphaBlend(
                                          lime.withValues(alpha: 0.45), base)
                                      : base,
                        ),
                        child: Stack(
                          children: [
                            if (i % 8 == 0)
                              Positioned(
                                left: 2,
                                top: 1,
                                child: Text('$rank',
                                    style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: light
                                            ? _darkSquare
                                            : _lightSquare)),
                              ),
                            if (i ~/ 8 == 7)
                              Positioned(
                                right: 2,
                                bottom: 1,
                                child: Text(file,
                                    style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: light
                                            ? _darkSquare
                                            : _lightSquare)),
                              ),
                            if (isDest && piece == null)
                              Center(
                                child: FractionallySizedBox(
                                  widthFactor: 0.28,
                                  heightFactor: 0.28,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.black.withValues(alpha: 0.35),
                                    ),
                                  ),
                                ),
                              ),
                            if (isDest && piece != null)
                              Positioned.fill(
                                child: Container(
                                  margin: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: Colors.black
                                            .withValues(alpha: 0.45),
                                        width: 4),
                                  ),
                                ),
                              ),
                            if (piece != null &&
                                !_sliders.any((s) => s.to == square))
                              Center(child: _pieceGlyph(piece)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (_sliders.isNotEmpty || _victim != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      key: const Key('chess-move-overlay'),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final sq = constraints.maxWidth / 8;
                          Offset offsetOf(String square) {
                            final file = square.codeUnitAt(0) - 97;
                            final rank = int.parse(square[1]);
                            final col = iAmWhite ? file : 7 - file;
                            final row = iAmWhite ? 8 - rank : rank - 1;
                            return Offset(col * sq, row * sq);
                          }

                          return AnimatedBuilder(
                            animation: _anim,
                            builder: (context, _) {
                              final t =
                                  Curves.easeOutCubic.transform(_anim.value);
                              return Stack(
                                children: [
                                  if (_victim != null)
                                    Positioned(
                                      left: offsetOf(_victim!.square).dx,
                                      top: offsetOf(_victim!.square).dy,
                                      width: sq,
                                      height: sq,
                                      child: Center(
                                        child: _pieceGlyph(_victim!.piece,
                                            opacity: 1 - t, scale: 1 - 0.3 * t),
                                      ),
                                    ),
                                  for (final s in _sliders)
                                    Positioned(
                                      left: Offset.lerp(offsetOf(s.from),
                                              offsetOf(s.to), t)!
                                          .dx,
                                      top: Offset.lerp(offsetOf(s.from),
                                              offsetOf(s.to), t)!
                                          .dy,
                                      width: sq,
                                      height: sq,
                                      child: Center(
                                          child: _pieceGlyph(s.piece,
                                              scale:
                                                  1 + 0.08 * t * (1 - t) * 4)),
                                    ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        _capturedRow(
          seatName(bottomSeat),
          bottomSeat == 0 ? 'K' : 'k',
          bottomSeat == 0 ? capturedByWhite : capturedByBlack,
          bottomSeat == 0 ? whiteDiff : -whiteDiff,
        ),
        const SizedBox(height: 5),
        Text(statusText,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: status == 'check' || status == 'checkmate'
                    ? context.pal.fg(danger)
                    : context.pal.muted,
                fontSize: 13,
                fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// Vector pawn: circle head, collar, tapered stem and base, filled with the
/// side's colour and outlined in the contrasting colour — matching the
/// cream/black-outline vs black/cream-outline glyph pieces. Drawn in code
/// because the ♟ glyph renders as a grey colour emoji on iOS for both sides.
class ChessPawnPainter extends CustomPainter {
  final Color fill;
  final Color outline;
  const ChessPawnPainter({required this.fill, required this.outline});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = (h * 0.055).clamp(1.0, 3.0);

    Path head() => Path()
      ..addOval(
          Rect.fromCircle(center: Offset(w * 0.5, h * 0.24), radius: h * 0.20));
    Path collar() => Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.20, h * 0.44, w * 0.80, h * 0.56),
        Radius.circular(h * 0.05),
      ));
    Path stem() => Path()
      ..moveTo(w * 0.34, h * 0.56)
      ..lineTo(w * 0.66, h * 0.56)
      ..quadraticBezierTo(w * 0.72, h * 0.72, w * 0.80, h * 0.82)
      ..lineTo(w * 0.20, h * 0.82)
      ..quadraticBezierTo(w * 0.28, h * 0.72, w * 0.34, h * 0.56)
      ..close();
    Path base() => Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.10, h * 0.82, w * 0.90, h * 0.97),
        Radius.circular(h * 0.06),
      ));

    final parts = [stem(), base(), collar(), head()];
    // Soft drop shadow, then fill, then outline on top so internal joins
    // (collar/stem) read as the classic pawn's detail lines.
    canvas.save();
    canvas.translate(0, h * 0.03);
    final shadowPaint = Paint()..color = const Color(0x66000000);
    for (final p in parts) {
      canvas.drawPath(p, shadowPaint);
    }
    canvas.restore();
    final fillPaint = Paint()..color = fill;
    for (final p in parts) {
      canvas.drawPath(p, fillPaint);
    }
    final outlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round
      ..color = outline;
    for (final p in parts) {
      canvas.drawPath(p, outlinePaint);
    }
  }

  @override
  bool shouldRepaint(ChessPawnPainter old) =>
      old.fill != fill || old.outline != outline;
}
