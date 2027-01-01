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
    // Pawns are vector-painted (the ♟ glyph is a grey emoji on iOS).
    int pawnCount() =>
        find.byKey(const Key('chess-pawn-white')).evaluate().length +
        find.byKey(const Key('chess-pawn-black')).evaluate().length;
    final pawnsBefore = pawnCount();
    expect(pawnsBefore, 16);
    expect(find.textContaining('♟'), findsNothing);
    expect(find.textContaining('♙'), findsNothing);

    await tester.pumpWidget(
        app(chessRoom(afterE4, {'from': 'e2', 'to': 'e4'}, ['e2e4'])));
    await tester.pump(const Duration(milliseconds: 100));
    // Mid-slide the moving pawn renders in the overlay; board still shows
    // all 16 pawns exactly once (destination hidden in static grid).
    expect(pawnCount(), pawnsBefore);
    expect(find.byKey(const Key('chess-move-overlay')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(pawnCount(), pawnsBefore);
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
    // Pawns: vector CustomPaint, cream fill/black outline for White and
    // near-black fill/cream outline for Black — never the ♟ glyph.
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<ChessPawnPainter>()
        .toList();
    expect(painters.length, 16);
    expect(painters.map((p) => p.fill).toSet(),
        containsAll([const Color(0xFFFFFBEB), const Color(0xFF0D0D0D)]));
    expect(painters.map((p) => p.outline).toSet(),
        containsAll([const Color(0xFF141414), const Color(0xFFFFF3C4)]));
    expect(find.textContaining('♟'), findsNothing);
    // Back-rank glyph pieces keep distinct fills too.
    final glyphFills = tester
        .widgetList<Text>(find.textContaining('♞'))
        .map((t) => t.style?.color)
        .whereType<Color>()
        .toSet();
    expect(glyphFills,
        containsAll([const Color(0xFFFFFBEB), const Color(0xFF0D0D0D)]));
  });

  testWidgets('captured pawns are vector too', (tester) async {
    const fen = 'rnbqkbnr/1ppp1ppp/8/4p3/4P3/8/1PPP1PPP/RNBQKBNR w KQkq - 0 2';
    final room = chessRoom(fen, {'from': 'e7', 'to': 'e5'}, ['e2e4', 'e7e5']);
    room.state!['capturedByWhite'] = ['p'];
    room.state!['capturedByBlack'] = ['P'];
    await tester.pumpWidget(app(room));
    await tester.pump();
    // 14 board pawns + 2 captured-row pawns, all painted, no glyph.
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<ChessPawnPainter>()
        .length;
    expect(painters, 16);
    expect(find.textContaining('♟'), findsNothing);
  });
}
