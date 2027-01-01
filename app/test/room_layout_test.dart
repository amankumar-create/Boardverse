import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/room_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

AppState _stateInChessRoom() {
  final state = AppState();
  state.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  state.wsConnected = true;
  state.currentRoom = Room.fromJson({
    'code': 'ADXQV2',
    'gameId': 'chess',
    'gameName': 'Chess',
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
      'lastEvent': 'Game started',
      'fen': 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'legalMoves': <String, dynamic>{},
      'status': 'playing',
      'check': false,
      'lastMove': null,
      'capturedByWhite': <String>[],
      'capturedByBlack': <String>[],
      'moves': <String>[],
    },
  });
  state.chat.add(ChatMessage('BoardBot', 'gl hf', fromId: 'bot-1'));
  return state;
}

Widget _app(AppState state) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(body: RoomScreen(onLeave: () {})),
      ),
    );

void main() {
  testWidgets('room is board-first: slim header, collapsed chat bar',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _stateInChessRoom();
    await tester.pumpWidget(_app(state));
    await tester.pump();

    // Compact header + chips, no big title block.
    expect(find.text('Chess'), findsOneWidget);
    expect(find.text('ADXQV2'), findsOneWidget);
    expect(find.text('Leave'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    // Leave button flush with the room-code pill: same height, same centre.
    final leaveButton = find.ancestor(
        of: find.text('Leave'), matching: find.byType(OutlinedButton));
    expect(tester.getSize(leaveButton).height, 36);
    expect(tester.getCenter(leaveButton).dy,
        closeTo(tester.getCenter(find.text('ADXQV2')).dy, 0.5));
    // Right-aligned with the same 16px inset as the left edge.
    expect(tester.getTopLeft(find.text('Chess')).dx, closeTo(16, 0.5));
    expect(tester.getTopRight(leaveButton).dx, closeTo(390 - 16, 0.5));
    expect(find.text('aman69'), findsWidgets);
    expect(find.text('BoardBot'), findsWidgets);
    expect(tester.getTopLeft(find.text('Chess')).dy, lessThan(40));

    // Chat collapsed: input visible with last-message hint, history hidden.
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('gl hf'), findsNothing);
    expect(find.text('Chat'), findsNothing);
    // Input bar pinned near the bottom.
    expect(
        tester.getBottomLeft(find.byType(TextField)).dy, greaterThan(844 - 90));

    // Board is nearly full width.
    final board = find.byType(GridView);
    expect(tester.getSize(board).width, greaterThan(350));

    // Expand chat via the chat icon; history appears, board shrinks.
    await tester.tap(find.byIcon(Icons.chat_bubble_outline));
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('gl hf'), findsOneWidget);
    expect(tester.getSize(board).width, lessThan(390));

    // Collapse again via chevron.
    await tester.tap(find.byIcon(Icons.expand_more).first);
    await tester.pumpAndSettle();
    expect(find.text('gl hf'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  for (final width in [390.0, 430.0]) {
    testWidgets('header insets symmetric at ${width.toInt()}px',
        (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(_stateInChessRoom()));
      await tester.pump();
      final leaveButton = find.ancestor(
          of: find.text('Leave'), matching: find.byType(OutlinedButton));
      final leftInset = tester.getTopLeft(find.text('Chess')).dx;
      final rightInset = width - tester.getTopRight(leaveButton).dx;
      expect(leftInset, closeTo(16, 0.5));
      expect(rightInset, closeTo(leftInset, 0.5));
    });
  }

  testWidgets('unread badge shows for messages arriving while collapsed',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _stateInChessRoom();
    await tester.pumpWidget(_app(state));
    await tester.pump();

    state.chat.add(ChatMessage('BoardBot', 'nice move', fromId: 'bot-1'));
    state.notifyListeners();
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  _allGamesLayoutTests();
}

void _allGamesLayoutTests() {
  final states = <String, Map<String, dynamic>>{
    'connect-four': {
      'board': List.filled(42, 0),
      'winCells': <int>[],
    },
    'tic-tac-toe': {
      'board': List.filled(9, 0),
      'winCells': <int>[],
    },
    'snakes-and-ladders': {
      'positions': [5, 23],
      'dice': 4,
      'snakes': {'16': 6, '47': 26},
      'ladders': {'2': 38, '28': 84},
    },
    'ludo': {
      'tokens': [
        [3, -1, 20, 56],
        [10, 0, -1, 51],
      ],
      'dice': 6,
      'awaitingMove': true,
      'movableTokens': [0, 2],
    },
  };
  for (final entry in states.entries) {
    for (final size in [const Size(390, 844), const Size(1280, 800)]) {
      testWidgets('${entry.key} lays out at ${size.width}x${size.height}',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final state = AppState();
        state.me = User.fromJson(
            {'id': '1', 'username': 'aman', 'displayName': 'aman69'});
        state.wsConnected = true;
        state.currentRoom = Room.fromJson({
          'code': 'XYZ789',
          'gameId': entry.key,
          'gameName': entry.key,
          'hostId': '1',
          'status': 'PLAYING',
          'minPlayers': 2,
          'maxPlayers': 4,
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
            'turn': 0,
            'finished': false,
            'winner': null,
            'lastEvent': 'Your turn',
            ...entry.value,
          },
        });
        await tester.pumpWidget(_app(state));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(TextField), findsOneWidget);
      });
    }
  }
}
