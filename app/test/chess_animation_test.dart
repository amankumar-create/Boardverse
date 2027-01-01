import 'package:boardverse_app/games/chess_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Room chessRoom(String fen, Map<String, String>? lastMove, List<String> moves) {
  return Room.fromJson({
    'code': 'ABC123',
    'gameId': 'chess',
    'gameName': 'Chess',
    'hostId': '1',
    'status': 'PLAYING',
    'minPlayers': 2,
    'maxPlayers': 2,
    'seats': [
      {'id': '1', 'displayName': 'Aman', 'bot': false, 'online': true},
      {'id': 'bot-1', 'displayName': 'BoardBot', 'bot': true, 'online': true},
    ],
    'state': {
      'fen': fen,
      'legalMoves': <String, dynamic>{},
      'lastMove': lastMove,
      'moves': moves,
      'status': 'playing',
      'check': false,
      'capturedByWhite': <String>[],
      'capturedByBlack': <String>[],
      'players': ['1', 'bot-1'],
      'turn': moves.length % 2,
      'finished': false,
      'winner': null,
      'lastEvent': '',
    },
  });
}

Widget app(Room room) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) => chessRenderer(context, room, '1', (_) {}),
          ),
        ),
      ),
    );

void main() {
  testWidgets('piece slides on move, then settles', (tester) async {
    const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

    await tester.pumpWidget(app(chessRoom(start, null, [])));
    await tester.pump();
    // 16 white + 16 black glyphs on the board (plus captured-row labels).
    final pawnsBefore = find.text('♟\uFE0E').evaluate().length;

    await tester.pumpWidget(
        app(chessRoom(afterE4, {'from': 'e2', 'to': 'e4'}, ['e2e4'])));
    await tester.pump(const Duration(milliseconds: 100));
    // Mid-slide the moving pawn renders in the overlay; board still shows
    // all 16 pawns exactly once (destination hidden in static grid).
    expect(find.text('♟\uFE0E').evaluate().length, pawnsBefore);
    expect(find.byKey(const Key('chess-move-overlay')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('♟\uFE0E').evaluate().length, pawnsBefore);
  });

  testWidgets('no animation on first load mid-game', (tester) async {
    const mid = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    await tester
        .pumpWidget(app(chessRoom(mid, {'from': 'e2', 'to': 'e4'}, ['e2e4'])));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('chess-move-overlay')), findsNothing);
  });

  testWidgets('white and black pieces have distinct fill colours',
      (tester) async {
    const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    await tester.pumpWidget(app(chessRoom(start, null, [])));
    await tester.pump();
    final pawnFills = tester
        .widgetList<Text>(find.text('♟\uFE0E'))
        .map((t) => t.style?.color)
        .whereType<Color>()
        .toSet();
    // Cream-white fill for White pawns, near-black fill for Black pawns.
    expect(pawnFills, contains(const Color(0xFFFFFBEB)));
    expect(pawnFills, contains(const Color(0xFF0D0D0D)));
    // Outline layer present for both sides (stroke paint, no fill colour).
    final outlines = tester
        .widgetList<Text>(find.text('♟\uFE0E'))
        .where((t) => t.style?.foreground != null)
        .length;
    expect(outlines, greaterThanOrEqualTo(16));
  });
}
