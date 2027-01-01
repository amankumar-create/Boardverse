import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/room_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

AppState _finishedState({
  List<Map<String, dynamic>> seats = const [
    {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
    {'id': '2', 'displayName': 'Priya', 'bot': false, 'online': true},
  ],
  String? requestedBy,
  String? declinedBy,
  List<String> left = const [],
}) {
  final state = AppState();
  state.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  state.wsConnected = true;
  state.currentRoom = Room.fromJson({
    'code': 'RMATCH',
    'gameId': 'tic-tac-toe',
    'gameName': 'Tic-Tac-Toe',
    'hostId': '1',
    'status': 'FINISHED',
    'minPlayers': 2,
    'maxPlayers': seats.length,
    'seats': seats,
    'state': {
      'players': [for (final s in seats) s['id']],
      'turn': 0,
      'board': [1, 1, 1, 2, 2, 0, 0, 0, 0],
      'winCells': [0, 1, 2],
      'finished': true,
      'winner': '1',
      'lastEvent': 'Three in a row!',
    },
    'rematchRequestedBy': requestedBy,
    'rematchDeclinedBy': declinedBy,
    'rematchLeft': left,
  });
  return state;
}

Widget _app(AppState state) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(body: RoomScreen(onLeave: () {})),
      ),
    );

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('finished 2P: end overlay with Rematch + Leave', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState()));
    await tester.pump(const Duration(milliseconds: 700)); // end overlay
    expect(find.text('You won 🏆'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsOneWidget);
    expect(find.byKey(const ValueKey('game-end-leave')), findsOneWidget);
  });

  testWidgets('opponent asked: Accept/Decline prompt, no Rematch button',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState(requestedBy: '2')));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('🔁 Priya wants a rematch!'), findsOneWidget);
    expect(find.text('✅ Accept'), findsOneWidget);
    expect(find.text('✕ Decline'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsNothing);
  });

  testWidgets('I asked: waiting state with cancel', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState(requestedBy: '1')));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('⏳ Waiting for Priya…'), findsOneWidget);
    expect(find.text('✕ Cancel'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsNothing);
  });

  testWidgets('declined and left states disable rematch', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState(declinedBy: '2')));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('🙅 Priya declined the rematch'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsNothing);

    await tester
        .pumpWidget(_app(_finishedState(requestedBy: '1', left: ['2'])));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('👋 Priya left'), findsOneWidget);
    expect(find.text('🔁 Rematch'), findsNothing);
  });

  testWidgets('vs bot: Rematch button offered', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState(seats: const [
      {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
      {
        'id': 'bot-X-0',
        'displayName': 'BoardBot 🤖',
        'bot': true,
        'online': true
      },
    ])));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('🔁 Rematch'), findsOneWidget);
  });

  testWidgets('multiplayer finished: no rematch', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_finishedState(seats: const [
      {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true},
      {'id': '2', 'displayName': 'Priya', 'bot': false, 'online': true},
      {'id': '3', 'displayName': 'Rohan', 'bot': false, 'online': true},
    ])));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('🔁 Rematch'), findsNothing);
    expect(find.byKey(const ValueKey('game-end-play-ai')), findsOneWidget);
    expect(find.byKey(const ValueKey('game-end-leave')), findsOneWidget);
  });
}
