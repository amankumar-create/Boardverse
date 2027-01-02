import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';
import 'battleship_renderer.dart';
import 'chess_renderer.dart';
import 'dots_renderer.dart';
import 'ludo_renderer.dart';
import 'punchline_renderer.dart';
import 'reversi_renderer.dart';
import 'snakes_renderer.dart';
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
  'reversi': reversiRenderer,
  'dots-and-boxes': dotsAndBoxesRenderer,
  'battleship': battleshipRenderer,
};

Widget unknownGameRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    const Padding(
      padding: EdgeInsets.all(24),
      child: Text('No renderer registered for this game yet.'),
    );

// ---------------------------------------------------------------- Connect Four
Widget connectFourRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _ConnectFourBoard(room: room, myUserId: myUserId, sendMove: sendMove);

class _ConnectFourBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _ConnectFourBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_ConnectFourBoard> createState() => _ConnectFourBoardState();
}

class _ConnectFourBoardState extends State<_ConnectFourBoard> {
  List<int> _boardOf(Room room) =>
      (room.state!['board'] as List).map((e) => (e as num).toInt()).toList();

  @override
  void didUpdateWidget(_ConnectFourBoard old) {
    super.didUpdateWidget(old);
    if (old.room.code != widget.room.code) return;
    // A disc appeared: own optimistic drop (tap frame) or opponent
    // broadcast. Confirm changes nothing, so no double sound.
    final before = _boardOf(old.room);
    final after = _boardOf(widget.room);
    final appeared = [
      for (var i = 0; i < after.length && i < before.length; i++)
        if (before[i] == 0 && after[i] != 0) i
    ];
    if (appeared.length == 1) {
      AudioManager.instance.play(AudioEvent.discDrop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final myUserId = widget.myUserId;
    final sendMove = widget.sendMove;
    final state = room.state!;
    final board = _boardOf(room);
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
                  color: disc == 0
                      ? const Color(0xFF05080F)
                      : seatColors[disc - 1],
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
}

// ---------------------------------------------------------------- Tic-Tac-Toe
Widget ticTacToeRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _TicTacToeBoard(room: room, myUserId: myUserId, sendMove: sendMove);

class _TicTacToeBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _TicTacToeBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_TicTacToeBoard> createState() => _TicTacToeBoardState();
}

class _TicTacToeBoardState extends State<_TicTacToeBoard> {
  List<int> _boardOf(Room room) =>
      (room.state!['board'] as List).map((e) => (e as num).toInt()).toList();

  @override
  void didUpdateWidget(_TicTacToeBoard old) {
    super.didUpdateWidget(old);
    if (old.room.code != widget.room.code) return;
    final before = _boardOf(old.room);
    final after = _boardOf(widget.room);
    final appeared = [
      for (var i = 0; i < after.length && i < before.length; i++)
        if (before[i] == 0 && after[i] != 0) i
    ];
    if (appeared.length == 1) {
      AudioManager.instance.play(AudioEvent.markPlace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final myUserId = widget.myUserId;
    final sendMove = widget.sendMove;
    final state = room.state!;
    final board = _boardOf(room);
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
                color:
                    mark == 1 ? seatColors[0] : context.pal.fg(seatColors[2]),
              ),
            ),
          ),
        );
      },
    );
  }
}
