import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import 'chess_renderer.dart';
import 'ludo_renderer.dart';
import 'punchline_renderer.dart';
import 'uno_renderer.dart';

/// Board renderer registry — the Dart mirror of the backend GamePlugin SPI.
///
/// Adding a game to BoardVerse =
///   1. one Java class implementing GamePlugin (@Component) on the backend
///   2. one renderer function here, registered in [gameRenderers]
/// The lobby, rooms, WebSocket, chat, feed and leaderboard need no changes:
/// the lobby lists whatever /api/games returns, and the room screen looks the
/// renderer up by game id.
typedef GameRenderer = Widget Function(
  BuildContext context,
  Room room,
  String myUserId,
  void Function(Map<String, dynamic> move) sendMove,
);

final Map<String, GameRenderer> gameRenderers = {
  'connect-four': connectFourRenderer,
  'snakes-and-ladders': snakesRenderer,
  'ludo': ludoRenderer,
  'tic-tac-toe': ticTacToeRenderer,
  'chess': chessRenderer,
  'punchline': punchlineRenderer,
  'uno': unoRenderer,
};

Widget unknownGameRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    const Padding(
      padding: EdgeInsets.all(24),
      child: Text('No renderer registered for this game yet.'),
    );

// ---------------------------------------------------------------- Connect Four
Widget connectFourRenderer(BuildContext context, Room room, String myUserId,
    void Function(Map<String, dynamic> move) sendMove) {
  final state = room.state!;
  final board =
      (state['board'] as List).map((e) => (e as num).toInt()).toList();
  final winCells = ((state['winCells'] as List?) ?? [])
      .map((e) => (e as num).toInt())
      .toSet();
  final myTurn = room.isMyTurn(myUserId);
  const cols = 7;

  return Column(
    children: [
      Row(
        children: List.generate(
          cols,
          (col) => Expanded(
            child: IconButton(
              onPressed: myTurn ? () => sendMove({'col': col}) : null,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minHeight: 36),
              iconSize: 26,
              icon: Icon(Icons.arrow_drop_down_circle,
                  color: myTurn
                      ? context.pal.fg(lime)
                      : context.pal.muted.withValues(alpha: 0.45)),
            ),
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF0D1B3E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF1D3570)),
        ),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols, crossAxisSpacing: 5, mainAxisSpacing: 5),
          itemCount: board.length,
          itemBuilder: (_, i) {
            final disc = board[i];
            return Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    disc == 0 ? const Color(0xFF05080F) : seatColors[disc - 1],
                border: winCells.contains(i)
                    ? Border.all(color: Colors.white, width: 3)
                    : null,
                boxShadow: winCells.contains(i)
                    ? [const BoxShadow(color: lime, blurRadius: 12)]
                    : null,
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 6),
      Text(myTurn ? 'Your move — pick a column ▼' : 'Waiting for opponent…',
          style: TextStyle(color: context.pal.muted, fontSize: 13)),
    ],
  );
}

// ---------------------------------------------------------------- Tic-Tac-Toe
Widget ticTacToeRenderer(BuildContext context, Room room, String myUserId,
    void Function(Map<String, dynamic> move) sendMove) {
  final state = room.state!;
  final board =
      (state['board'] as List).map((e) => (e as num).toInt()).toList();
  final winCells = ((state['winCells'] as List?) ?? [])
      .map((e) => (e as num).toInt())
      .toSet();
  final myTurn = room.isMyTurn(myUserId);

  return GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8),
    itemCount: 9,
    itemBuilder: (_, i) {
      final mark = board[i];
      final isWin = winCells.contains(i);
      return OutlinedButton(
        onPressed: (myTurn && mark == 0) ? () => sendMove({'cell': i}) : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: context.pal.panel,
          side: BorderSide(
              color: isWin ? context.pal.fg(lime) : context.pal.border,
              width: isWin ? 2 : 1),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            mark == 0 ? '' : (mark == 1 ? '✕' : '○'),
            style: TextStyle(
              fontSize: 96,
              fontWeight: FontWeight.w900,
              color: mark == 1 ? seatColors[0] : context.pal.fg(seatColors[2]),
            ),
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------- Snakes & Ladders
Widget snakesRenderer(BuildContext context, Room room, String myUserId,
    void Function(Map<String, dynamic> move) sendMove) {
  final state = room.state!;
  final positions =
      (state['positions'] as List).map((e) => (e as num).toInt()).toList();
  final dice = (state['dice'] as num?)?.toInt() ?? 0;
  final snakes = (state['snakes'] as Map?) ?? {};
  final ladders = (state['ladders'] as Map?) ?? {};
  final myTurn = room.isMyTurn(myUserId);

  // Square numbers in display order (top row 100..91 alternating direction).
  final squares = <int>[];
  for (var row = 9; row >= 0; row--) {
    final base = row * 10;
    if (row.isOdd) {
      for (var c = 10; c >= 1; c--) {
        squares.add(base + c);
      }
    } else {
      for (var c = 1; c <= 10; c++) {
        squares.add(base + c);
      }
    }
  }

  return Column(
    children: [
      LayoutBuilder(builder: (context, constraints) {
        final cell = constraints.maxWidth / 10;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 10, crossAxisSpacing: 3, mainAxisSpacing: 3),
          itemCount: 100,
          itemBuilder: (_, i) {
            final sq = squares[i];
            final marker = snakes.containsKey('$sq')
                ? '🐍'
                : ladders.containsKey('$sq')
                    ? '🪜'
                    : sq == 100
                        ? '🏆'
                        : '';
            final tokensHere = <int>[
              for (var s = 0; s < positions.length; s++)
                if (positions[s] == sq) s,
            ];
            return Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: i.isEven ? context.pal.panel : context.pal.panel2,
                border: Border.all(color: context.pal.border),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Stack(
                children: [
                  Text('$sq',
                      style: TextStyle(
                          fontSize: cell * 0.3, color: context.pal.muted)),
                  if (marker.isNotEmpty)
                    Positioned(
                        right: 0,
                        top: 0,
                        child: Text(marker,
                            style: TextStyle(fontSize: cell * 0.38))),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Row(
                      children: tokensHere
                          .map((s) => Container(
                                width: cell * 0.4,
                                height: cell * 0.4,
                                margin: const EdgeInsets.only(right: 2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: seatColors[s % seatColors.length],
                                  border: Border.all(
                                      color: Colors.black, width: 1.5),
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      }),
      const SizedBox(height: 10),
      _diceRow(dice, myTurn, () => sendMove({'action': 'roll'})),
    ],
  );
}

Widget _diceRow(int dice, bool canRoll, VoidCallback onRoll, {String? label}) {
  const faces = ['⚀', '⚁', '⚂', '⚃', '⚄', '⚅'];
  return Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(dice >= 1 && dice <= 6 ? faces[dice - 1] : '🎲',
          style: const TextStyle(fontSize: 44)),
      const SizedBox(width: 16),
      Flexible(
        child: FilledButton(
          onPressed: canRoll ? onRoll : null,
          child: Text(label ?? (canRoll ? 'Roll dice' : 'Waiting…'),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ],
  );
}
