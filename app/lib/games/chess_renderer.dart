import 'package:flutter/material.dart';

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
  'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟',
};
const _values = {'p': 1, 'n': 3, 'b': 3, 'r': 5, 'q': 9, 'k': 0};

class _ChessBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _ChessBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<_ChessBoard> {
  String? _selected;

  @override
  void didUpdateWidget(_ChessBoard old) {
    super.didUpdateWidget(old);
    // New position arrived (opponent/bot moved, or our move landed): the old
    // selection no longer means anything.
    if (old.room.state?['fen'] != widget.room.state?['fen']) {
      _selected = null;
    }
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
          widget.sendMove(
              {'from': selected, 'to': square, 'promotion': promo});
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
        backgroundColor: panel,
        title: const Text('Promote to'),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final p in ['q', 'r', 'b', 'n'])
              IconButton(
                iconSize: 44,
                onPressed: () => Navigator.pop(context, p),
                icon: Text(_glyphs[p]!,
                    style: TextStyle(
                      fontSize: 44,
                      color: iAmWhite ? Colors.white : Colors.black,
                      shadows: [
                        Shadow(
                            color: iAmWhite ? Colors.black : Colors.white70,
                            blurRadius: 3),
                      ],
                    )),
              ),
          ],
        ),
      ),
    );
  }

  Widget _capturedRow(String label, List<String> captured, int materialDiff) {
    final sorted = [...captured]
      ..sort((a, b) => (_values[b.toLowerCase()] ?? 0)
          .compareTo(_values[a.toLowerCase()] ?? 0));
    return Row(
      children: [
        Text(label,
            style: const TextStyle(color: muted, fontWeight: FontWeight.w700)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            sorted.map((p) => _glyphs[p.toLowerCase()]).join(),
            style: const TextStyle(fontSize: 18, color: Color(0xFFD8E2C4)),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (materialDiff != 0)
          Text(materialDiff > 0 ? '+$materialDiff' : '$materialDiff',
              style: const TextStyle(color: lime, fontWeight: FontWeight.w800)),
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
    final ranks = iAmWhite
        ? [8, 7, 6, 5, 4, 3, 2, 1]
        : [1, 2, 3, 4, 5, 6, 7, 8];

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
              : 'Waiting for opponent…',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _capturedRow(
          '${topSeat == 0 ? '♔' : '♚'} ${seatName(topSeat)}',
          topSeat == 0 ? capturedByWhite : capturedByBlack,
          topSeat == 0 ? whiteDiff : -whiteDiff,
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFF0A0D05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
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
                    (lastMove['from'] == square || lastMove['to'] == square);
                final isChecked = square == checkedKing;
                final base = light
                    ? const Color(0xFFB9C98A) // lime-tinted light square
                    : const Color(0xFF3A4A22); // deep olive dark square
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
                                        ? const Color(0xFF3A4A22)
                                        : const Color(0xFFB9C98A))),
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
                                        ? const Color(0xFF3A4A22)
                                        : const Color(0xFFB9C98A))),
                          ),
                        if (isDest && piece == null)
                          Center(
                            child: FractionallySizedBox(
                              widthFactor: 0.28,
                              heightFactor: 0.28,
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.35),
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
                                    color: Colors.black.withValues(alpha: 0.45),
                                    width: 4),
                              ),
                            ),
                          ),
                        if (piece != null)
                          Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _glyphs[piece.toLowerCase()]!,
                                style: TextStyle(
                                  fontSize: 40,
                                  height: 1,
                                  color: piece == piece.toUpperCase()
                                      ? Colors.white
                                      : const Color(0xFF111111),
                                  shadows: [
                                    Shadow(
                                      color: piece == piece.toUpperCase()
                                          ? Colors.black
                                          : Colors.white70,
                                      blurRadius: 2,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        _capturedRow(
          '${bottomSeat == 0 ? '♔' : '♚'} ${seatName(bottomSeat)}',
          bottomSeat == 0 ? capturedByWhite : capturedByBlack,
          bottomSeat == 0 ? whiteDiff : -whiteDiff,
        ),
        const SizedBox(height: 8),
        Text(statusText,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: status == 'check' || status == 'checkmate'
                    ? const Color(0xFFFF5D5D)
                    : muted,
                fontWeight: FontWeight.w700)),
      ],
    );
  }
}
