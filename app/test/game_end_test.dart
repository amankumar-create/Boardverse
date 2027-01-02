import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/audio/audio_manager.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/room_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

AppState finished({
  String gameId = 'tic-tac-toe',
  List<Map<String, dynamic>> seats = const [
    {
      'id': '1',
      'displayName': 'aman69',
      'bot': false,
      'online': true,
      'wins': 7
    },
    {
      'id': '2',
      'displayName': 'Priya',
      'bot': false,
      'online': true,
      'wins': 3
    },
  ],
  Map<String, dynamic>? state,
  String? rematchRequestedBy,
}) {
  final app = AppState();
  app.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  app.wsConnected = true;
  app.currentRoom = Room.fromJson({
    'code': 'END123',
    'gameId': gameId,
    'gameName': gameId,
    'hostId': '1',
    'status': 'FINISHED',
    'minPlayers': 2,
    'maxPlayers': seats.length,
    'seats': seats,
    'rematchRequestedBy': rematchRequestedBy,
    'state': state ??
        {
          'players': [for (final s in seats) s['id']],
          'turn': 0,
          'board': [1, 1, 1, 2, 2, 0, 0, 0, 0],
          'finished': true,
          'winner': '1',
          'lastEvent': 'Three in a row!',
        },
  });
  return app;
}

Widget app(AppState state, {bool light = false}) =>
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(light: light),
        home: Scaffold(body: RoomScreen(onLeave: () {})),
      ),
    );

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 700));

void main() {
  setUp(() => AudioManager.instance.debugResetState());

  testWidgets('overlay after settle: headline, crown, points, wins',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(app(finished()));
    await tester.pump(); // first frame: not instant
    expect(find.byKey(const ValueKey('game-end-overlay')), findsNothing);
    await settle(tester);
    expect(find.byKey(const ValueKey('game-end-overlay')), findsOneWidget);
    expect(find.text('You won 🏆'), findsOneWidget);
    expect(find.text('👑'), findsOneWidget);
    expect(find.text('+100 ⭐ · +50 🪙'), findsOneWidget);
    expect(find.text('+10 ⭐ · +10 🪙'), findsOneWidget);
    expect(find.text('7 wins'), findsOneWidget);
    expect(find.text('3 wins'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsOneWidget);
    expect(find.byKey(const ValueKey('game-end-leave')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overlay waits for registered final animation', (tester) async {
    phone(tester);
    AudioManager.instance.beginAnimation('test-final-flight');
    await tester.pumpWidget(app(finished()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsNothing,
        reason: 'final animation still running');
    AudioManager.instance.endAnimation('test-final-flight');
    await settle(tester);
    expect(find.byKey(const ValueKey('game-end-overlay')), findsOneWidget);
  });

  testWidgets('dismiss ✕: no old card, floating 🏆 reopens overlay',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(app(finished()));
    await settle(tester);
    // No trophy button while the overlay is up.
    expect(find.byKey(const ValueKey('game-end-reopen')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('game-end-close')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsNothing);
    // Old finished card is gone entirely.
    expect(find.text('You won 🏆'), findsNothing);
    expect(find.text('🏠 Lobby'), findsNothing);
    expect(find.text('🔁 Rematch'), findsNothing);
    // One small floating 🏆, bottom-right above the chat bar.
    final trophy = find.byKey(const ValueKey('game-end-reopen'));
    expect(trophy, findsOneWidget);
    final rect = tester.getRect(trophy);
    expect(rect.center.dx, greaterThan(390 / 2));
    expect(rect.bottom, lessThan(844));
    expect(rect.width, lessThanOrEqualTo(56));
    // Tap reopens the overlay with its actions.
    await tester.tap(trophy);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsOneWidget);
    expect(find.text('You won 🏆'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsOneWidget);
    expect(find.byKey(const ValueKey('game-end-leave')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dim tap dismisses; opponent rematch request reopens',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(app(finished()));
    await settle(tester);
    await tester.tapAt(const Offset(20, 120)); // dim, outside the card
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsNothing);
    expect(find.byKey(const ValueKey('game-end-reopen')), findsOneWidget);
    // Opponent asks for a rematch: overlay comes back on its own.
    await tester.pumpWidget(app(finished(rematchRequestedBy: '2')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsOneWidget);
    expect(find.text('🔁 Priya wants a rematch!'), findsOneWidget);
    expect(find.text('✅ Accept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('4P finished: winner headline, Play vs AI, no rematch',
      (tester) async {
    phone(tester);
    final state = finished(seats: const [
      {
        'id': '1',
        'displayName': 'aman69',
        'bot': false,
        'online': true,
        'wins': 7
      },
      {
        'id': '2',
        'displayName': 'Priya',
        'bot': false,
        'online': true,
        'wins': 3
      },
      {
        'id': '3',
        'displayName': 'Rohan',
        'bot': false,
        'online': true,
        'wins': 1
      },
      {
        'id': 'bot-x-0',
        'displayName': 'BoardBot 🤖',
        'bot': true,
        'online': true
      },
    ], state: {
      'players': ['1', '2', '3', 'bot-x-0'],
      'turn': 0,
      'board': [2, 2, 2, 1, 1, 0, 0, 0, 0],
      'finished': true,
      'winner': '2',
      'lastEvent': 'Priya wins',
    });
    await tester.pumpWidget(app(state, light: true));
    await settle(tester);
    expect(find.text('Priya won 🏆'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsNothing);
    expect(find.byKey(const ValueKey('game-end-play-ai')), findsOneWidget);
    expect(find.text('🤖'), findsWidgets); // bot earns no points
    await tester.tap(find.byKey(const ValueKey('game-end-play-ai')));
    // Entering-room safety timer (8s) fires; no server in tests.
    await tester.pump(const Duration(seconds: 9));
    expect(state.currentRoom, isNull,
        reason: 'left finished room, vs-AI room entering');
    expect(tester.takeException(), isNull);
  });

  testWidgets('draw and joint winners headlines', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(finished(state: {
      'players': ['1', '2'],
      'turn': 0,
      'board': [1, 2, 1, 1, 2, 2, 2, 1, 1],
      'finished': true,
      'winner': null,
      'lastEvent': 'Draw',
    })));
    await settle(tester);
    expect(find.text('Draw 🤝'), findsOneWidget);
    expect(find.text('+10 ⭐ · +25 🪙'), findsNWidgets(2)); // draw coins
    expect(find.text('👑'), findsNothing);

    await tester.pumpWidget(app(finished(state: {
      'players': ['1', '2'],
      'turn': 0,
      'board': [1, 2, 1, 1, 2, 2, 2, 1, 1],
      'finished': true,
      'winner': null,
      'winners': ['1', '2'],
      'lastEvent': 'Joint',
    })));
    await settle(tester);
    expect(find.text('You & Priya won 🏆'), findsOneWidget);
    expect(find.text('👑'), findsNWidgets(2));
    expect(find.text('+100 ⭐ · +50 🪙'), findsNWidgets(2)); // joint winners
  });

  testWidgets('punchline: overlay sorted by standings, ✕ reveals FINAL',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(app(finished(
      gameId: 'punchline',
      seats: const [
        {
          'id': '1',
          'displayName': 'aman69',
          'bot': false,
          'online': true,
          'wins': 2
        },
        {
          'id': '2',
          'displayName': 'Priya',
          'bot': false,
          'online': true,
          'wins': 5
        },
        {
          'id': 'bot-x-0',
          'displayName': 'BoardBot 🤖',
          'bot': true,
          'online': true
        },
      ],
      state: {
        'players': ['1', '2', 'bot-x-0'],
        'turn': 0,
        'phase': 'FINAL',
        'round': 5,
        'totalRounds': 5,
        'finished': true,
        'winner': '2',
        'winners': ['2'],
        'lastEvent': 'Final',
        'results': [],
        'standings': [
          {'playerId': '2', 'score': 12, 'roundsWon': 3, 'totalVotes': 8},
          {'playerId': '1', 'score': 7, 'roundsWon': 1, 'totalVotes': 4},
          {'playerId': 'bot-x-0', 'score': 3, 'roundsWon': 1, 'totalVotes': 2},
        ],
      },
    )));
    await settle(tester);
    expect(find.text('Priya won 🏆'), findsOneWidget);
    expect(find.text('⭐ 12'), findsOneWidget);
    // Priya (top score) first in the avatar row.
    Finder inOverlay(String text) => find.descendant(
        of: find.byKey(const ValueKey('game-end-overlay')),
        matching: find.text(text));
    expect(tester.getRect(inOverlay('Priya')).center.dx,
        lessThan(tester.getRect(inOverlay('aman69')).center.dx));
    await tester.tap(find.byKey(const ValueKey('game-end-close')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('game-end-overlay')), findsNothing);
    expect(find.textContaining('Winner: Priya'), findsOneWidget,
        reason: 'detailed FINAL rankings underneath');
    expect(find.byKey(const ValueKey('game-end-reopen')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
