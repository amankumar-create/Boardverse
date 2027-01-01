import 'package:boardverse_app/games/ludo_renderer.dart';
import 'package:boardverse_app/games/renderers.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Offset at(int offset, int token, int pos) =>
    ludoCellCenter(startOffset: offset, tokenIndex: token, pos: pos);

void main() {
  group('ludo board mapping', () {
    test('track has 52 unique cells on the cross arms', () {
      expect(ludoTrackCells.length, 52);
      expect(ludoTrackCells.toSet().length, 52);
      for (final (c, r) in ludoTrackCells) {
        expect(c, inInclusiveRange(0, 14));
        expect(r, inInclusiveRange(0, 14));
        // Arms only: never inside a yard or the centre.
        final inYard = (c < 6 || c > 8) && (r < 6 || r > 8);
        final inCentre = c >= 6 && c <= 8 && r >= 6 && r <= 8;
        expect(inYard || inCentre, isFalse, reason: 'cell ($c,$r)');
      }
    });

    test('start cells are the classic coloured squares', () {
      expect(at(0, 0, 0), const Offset(1.5, 6.5)); // red TL
      expect(at(13, 0, 0), const Offset(8.5, 1.5)); // TR
      expect(at(26, 0, 0), const Offset(13.5, 8.5)); // yellow BR (2P rival)
      expect(at(39, 0, 0), const Offset(6.5, 13.5)); // BL
    });

    test('mid-track and safe star cells', () {
      // Red rel 8 = absolute 8, the star on the top arm.
      expect(at(0, 0, 8), const Offset(6.5, 2.5));
      // Yellow (offset 26) rel 8 = absolute 34, star on bottom arm.
      expect(at(26, 0, 8), const Offset(8.5, 12.5));
      // Both players land on the same visual cell when absolutes match
      // (capture coherence): red rel 26 == yellow rel 0.
      expect(at(0, 0, 26), at(26, 1, 0));
    });

    test('home entry, home column and finish', () {
      // Red: rel 50 is (0,7), then straight into the red home row.
      expect(at(0, 0, 50), const Offset(0.5, 7.5));
      expect(at(0, 0, 51), const Offset(1.5, 7.5));
      expect(at(0, 0, 55), const Offset(5.5, 7.5));
      // Yellow: rel 50 is (14,7), home row runs right-to-left.
      expect(at(26, 0, 50), const Offset(14.5, 7.5));
      expect(at(26, 0, 51), const Offset(13.5, 7.5));
      expect(at(26, 0, 55), const Offset(9.5, 7.5));
      // Finished tokens sit in the centre triangles.
      final redHome = at(0, 0, 56);
      expect(redHome.dx, lessThan(7.5));
      expect(redHome.dy, closeTo(7.5, 0.3));
      final yellowHome = at(26, 0, 56);
      expect(yellowHome.dx, greaterThan(7.5));
    });

    test('base tokens sit in yard slots', () {
      expect(at(0, 0, -1), const Offset(2, 2));
      expect(at(0, 3, -1), const Offset(4, 4));
      expect(at(26, 0, -1), const Offset(11, 11)); // BR yard
      expect(at(13, 1, -1), const Offset(13, 2)); // TR yard
    });
  });

  testWidgets('board renders, movable token tap sends move', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final moves = <Map<String, dynamic>>[];
    final room = Room.fromJson({
      'code': 'LUDO42',
      'gameId': 'ludo',
      'gameName': 'Ludo',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 2,
      'seats': [
        {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
        {'id': 'bot-1', 'displayName': 'BoardBot', 'bot': true, 'online': true},
      ],
      'state': {
        'players': ['1', 'bot-1'],
        'turn': 0,
        'finished': false,
        'winner': null,
        'lastEvent': 'Rolled 6 — choose a token',
        'tokens': [
          [-1, -1, -1, 10],
          [-1, 20, -1, -1],
        ],
        'startOffsets': [0, 26],
        'dice': 6,
        'awaitingMove': true,
        'movableTokens': [0, 1, 2, 3],
      },
    });
    await tester.pumpWidget(MaterialApp(
      theme: boardverseTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => ludoRenderer(context, room, '1', moves.add),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Pick a glowing token'), findsOneWidget);
    expect(find.text('Main track (★ = safe square)'), findsNothing);
    expect(find.byKey(const ValueKey('ludo-token-0-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('ludo-token-1-3')), findsOneWidget);

    // Base token is movable on a 6: tap sends the move payload.
    await tester.tap(find.byKey(const ValueKey('ludo-token-0-0')));
    expect(moves, [
      {'action': 'move', 'token': 0}
    ]);
    // Opponent token tap does nothing.
    await tester.tap(find.byKey(const ValueKey('ludo-token-1-1')));
    expect(moves.length, 1);
    expect(gameRenderers['ludo'], isNotNull);
  });

  testWidgets('stacked movable token tap is not blocked by opponents',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final moves = <Map<String, dynamic>>[];
    // My token 0 (rel 26, offset 0) and two bot tokens (rel 0, offset 26)
    // all sit on absolute square 26 = cell (13, 8), shrunk in a stack.
    final room = Room.fromJson({
      'code': 'LUDO43',
      'gameId': 'ludo',
      'gameName': 'Ludo',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 2,
      'seats': [
        {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
        {'id': 'bot-1', 'displayName': 'BoardBot', 'bot': true, 'online': true},
      ],
      'state': {
        'players': ['1', 'bot-1'],
        'turn': 0,
        'finished': false,
        'winner': null,
        'lastEvent': 'Rolled 5 — choose a token',
        'tokens': [
          [26, -1, -1, -1],
          [0, 0, -1, -1],
        ],
        'startOffsets': [0, 26],
        'dice': 5,
        'awaitingMove': true,
        'movableTokens': [0],
      },
    });
    await tester.pumpWidget(MaterialApp(
      theme: boardverseTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => ludoRenderer(context, room, '1', moves.add),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    final boardTopLeft =
        tester.getTopLeft(find.byKey(const ValueKey('ludo-board')));
    final cell =
        tester.getSize(find.byKey(const ValueKey('ludo-board'))).width / 15;

    // Tap the shared cell's centre: moves my token.
    await tester.tapAt(boardTopLeft + Offset(13.5 * cell, 8.5 * cell));
    expect(moves, [
      {'action': 'move', 'token': 0}
    ]);

    // Tap offset toward a bot token in the stack: still moves mine.
    moves.clear();
    await tester.tapAt(boardTopLeft + Offset(13.69 * cell, 8.31 * cell));
    expect(moves, [
      {'action': 'move', 'token': 0}
    ]);

    // Tap far from any movable token: nothing happens.
    moves.clear();
    await tester.tapAt(boardTopLeft + Offset(7.5 * cell, 2.5 * cell));
    expect(moves, isEmpty);
  });

  group('dice roll flow never sticks at Rolling', () {
    Room room({
      required int turn,
      required String event,
      required int dice,
      required bool awaiting,
      required int rollSeq,
      List<List<int>> tokens = const [
        [-1, -1, -1, 10],
        [-1, 20, -1, -1],
      ],
      List<int> movable = const [],
    }) =>
        Room.fromJson({
          'code': 'LUDO44',
          'gameId': 'ludo',
          'gameName': 'Ludo',
          'hostId': '1',
          'status': 'PLAYING',
          'minPlayers': 2,
          'maxPlayers': 2,
          'seats': [
            {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
            {
              'id': 'bot-1',
              'displayName': 'BoardBot',
              'bot': true,
              'online': true
            },
          ],
          'state': {
            'players': ['1', 'bot-1'],
            'turn': turn,
            'finished': false,
            'winner': null,
            'lastEvent': event,
            'tokens': tokens,
            'startOffsets': [0, 26],
            'dice': dice,
            'rollSeq': rollSeq,
            'awaitingMove': awaiting,
            'movableTokens': movable,
          },
        });

    Future<void> pumpRoom(
        WidgetTester tester, Room r, List<Map<String, dynamic>> moves) async {
      await tester.pumpWidget(MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ludoRenderer(context, r, '1', moves.add),
          ),
        ),
      ));
    }

    testWidgets(
        'own roll 6 with identical event string settles, token tappable, '
        'extra-turn roll 6 again also settles', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final moves = <Map<String, dynamic>>[];

      // Previous roll event is already "Rolled 6 — choose a token"
      // (e.g. bot's last roll); my fresh roll produces the SAME string.
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Rolled 6 — choose a token',
              dice: 6,
              awaiting: false,
              rollSeq: 3),
          moves);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Roll dice'), findsOneWidget);

      await tester.tap(find.text('Roll dice'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(moves, [
        {'action': 'roll'}
      ]);
      expect(find.text('Rolling…'), findsWidgets);

      // Server response lands mid-tumble: same event string, rollSeq+1.
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Rolled 6 — choose a token',
              dice: 6,
              awaiting: true,
              rollSeq: 4,
              movable: [0, 1, 2, 3]),
          moves);
      // Tumble runs ~1.5s total, then Rolling MUST clear on its own —
      // no further broadcast arrives while awaiting my token pick.
      await tester.pump(const Duration(milliseconds: 1700));
      expect(find.text('Rolling…'), findsNothing);
      expect(find.text('Pick a glowing token'), findsOneWidget);
      expect(find.text('Pick token'), findsOneWidget);
      expect(find.byKey(const ValueKey('dice-face-6')), findsOneWidget);

      // Token actually tappable.
      await tester.tap(find.byKey(const ValueKey('ludo-token-0-0')));
      expect(moves.last, {'action': 'move', 'token': 0});

      // Token out of base, extra roll (rolled 6): my turn again.
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Token out of base — extra roll!',
              dice: 6,
              awaiting: false,
              rollSeq: 4,
              tokens: const [
                [0, -1, -1, 10],
                [-1, 20, -1, -1],
              ]),
          moves);
      await tester.pump(const Duration(milliseconds: 800)); // slide
      expect(find.text('Roll dice'), findsOneWidget);

      await tester.tap(find.text('Roll dice'));
      await tester.pump(const Duration(milliseconds: 100));
      // Slow server: still tumbling past 1.5s, settles when result lands
      // (same value 6 again, same event string again).
      await tester.pump(const Duration(milliseconds: 1800));
      expect(find.text('Rolling…'), findsWidgets);
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Rolled 6 — choose a token',
              dice: 6,
              awaiting: true,
              rollSeq: 5,
              tokens: const [
                [0, -1, -1, 10],
                [-1, 20, -1, -1],
              ],
              movable: [0, 1, 2, 3]),
          moves);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Rolling…'), findsNothing);
      expect(find.text('Pick a glowing token'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ludo-token-0-3')));
      expect(moves.last, {'action': 'move', 'token': 3});
    });

    testWidgets('bot roll then my roll: both settle in sequence',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final moves = <Map<String, dynamic>>[];

      await pumpRoom(
          tester,
          room(
              turn: 1,
              event: 'Token moved to 10',
              dice: 4,
              awaiting: false,
              rollSeq: 7),
          moves);
      await tester.pump(const Duration(milliseconds: 50));

      // Bot roll broadcast: tumble starts with result known.
      await pumpRoom(
          tester,
          room(
              turn: 1,
              event: 'Rolled 3 — choose a token',
              dice: 3,
              awaiting: true,
              rollSeq: 8,
              movable: [1]),
          moves);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Rolling…'), findsWidgets);

      // Bot move broadcast mid-tumble: slide queues behind the die.
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Token moved to 23',
              dice: 3,
              awaiting: false,
              rollSeq: 8,
              tokens: const [
                [-1, -1, -1, 10],
                [-1, 23, -1, -1],
              ]),
          moves);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.text('Rolling…'), findsNothing);
      expect(find.text('Roll dice'), findsOneWidget);

      // My roll settles and token pick unlocks.
      await tester.tap(find.text('Roll dice'));
      await tester.pump(const Duration(milliseconds: 100));
      await pumpRoom(
          tester,
          room(
              turn: 0,
              event: 'Rolled 2 — choose a token',
              dice: 2,
              awaiting: true,
              rollSeq: 9,
              tokens: const [
                [-1, -1, -1, 10],
                [-1, 23, -1, -1],
              ],
              movable: [3]),
          moves);
      await tester.pump(const Duration(milliseconds: 1700));
      expect(find.text('Rolling…'), findsNothing);
      expect(find.text('Pick a glowing token'), findsOneWidget);
    });
  });
}
