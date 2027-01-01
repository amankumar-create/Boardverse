import 'dart:math' as math;

import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/games/chess_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/auth_screen.dart';
import 'package:boardverse_app/screens/lobby_screen.dart';
import 'package:boardverse_app/screens/room_screen.dart';
import 'package:boardverse_app/screens/rooms_screen.dart';
import 'package:boardverse_app/screens/social_screens.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

AppState _state({bool light = false}) {
  final state = AppState(lightTheme: light);
  state.me = User.fromJson(
      {'id': '1', 'username': 'aman', 'displayName': 'aman69', 'points': 320});
  state.wsConnected = true;
  state.games = [
    for (final (id, name, min, max) in [
      ('chess', 'Chess', 2, 2),
      ('ludo', 'Ludo', 2, 4),
      ('snakes-and-ladders', 'Snakes & Ladders', 2, 4),
      ('connect-four', 'Connect Four', 2, 2),
      ('tic-tac-toe', 'Tic-Tac-Toe', 2, 2),
      ('punchline', 'Punchline', 3, 8),
    ])
      GameInfo.fromJson({
        'id': id,
        'name': name,
        'icon': '🎲',
        'minPlayers': min,
        'maxPlayers': max,
      }),
  ];
  return state;
}

/// Mirrors BoardVerseApp: theme rebuilds from AppState.lightTheme.
Widget _app(AppState state, Widget home) => ChangeNotifierProvider.value(
      value: state,
      child: Consumer<AppState>(
        builder: (context, s, _) => MaterialApp(
          theme: boardverseTheme(light: s.lightTheme),
          home: Scaffold(body: home),
        ),
      ),
    );

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('light palette: candy accents deepened to readable text colours', () {
    const pal = Palette.lightPalette;
    for (final c in candy) {
      expect(_contrast(pal.fg(c), pal.base), greaterThan(3.5),
          reason: '$c as text on light base');
    }
    // Dark palette leaves accents untouched (current look unchanged).
    for (final c in candy) {
      expect(Palette.dark.fg(c), c);
    }
    expect(boardverseTheme().scaffoldBackgroundColor, Colors.black);
    expect(boardverseTheme(light: true).scaffoldBackgroundColor,
        const Color(0xFFFFF8F0));
  });

  test('theme choice persists locally, defaults to dark', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await AppState.loadLightTheme(), isFalse);
    final state = AppState();
    state.setLightTheme(true);
    expect(state.lightTheme, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(await AppState.loadLightTheme(), isTrue);
    state.setLightTheme(false);
    await Future<void>.delayed(Duration.zero);
    expect(await AppState.loadLightTheme(), isFalse);
  });

  testWidgets('profile sun/moon toggle flips the whole app theme',
      (tester) async {
    _phone(tester);
    SharedPreferences.setMockInitialValues({});
    final state = _state();
    await tester.pumpWidget(_app(state, const ProfileScreen()));
    await tester.pump();

    expect(find.byKey(const ValueKey('theme-toggle')), findsOneWidget);
    Scaffold scaffold() => tester.widget(find.byType(Scaffold));
    expect(
        Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor,
        Colors.black);

    await tester.tap(find.bySemanticsLabel('Light theme'));
    await tester.pumpAndSettle();
    expect(state.lightTheme, isTrue);
    expect(
        Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor,
        const Color(0xFFFFF8F0));
    expect(scaffold(), isNotNull);
    expect(tester.takeException(), isNull);

    await tester.tap(find.bySemanticsLabel('Dark theme'));
    await tester.pumpAndSettle();
    expect(state.lightTheme, isFalse);
    expect(
        Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor,
        Colors.black);
  });

  testWidgets('light theme: lobby tiles + sheet render without overflow',
      (tester) async {
    _phone(tester);
    await tester
        .pumpWidget(_app(_state(light: true), LobbyScreen(onEnterRoom: () {})));
    await tester.pump();
    expect(find.text('Punchline'), findsOneWidget);
    await tester.tap(find.text('Punchline'));
    await tester.pumpAndSettle();
    expect(find.text('Players'), findsOneWidget);
    expect(find.text('Rounds'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('light theme: auth, rooms and waiting lobby render',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_state(light: true), const AuthScreen()));
    await tester.pump();
    expect(find.text('BOARDVERSE'.substring(0, 1)), findsWidgets);
    expect(tester.takeException(), isNull);

    final rooms = _state(light: true)
      ..openRooms = [
        Room.fromJson({
          'code': 'JOIN99',
          'gameId': 'ludo',
          'gameName': 'Ludo',
          'hostId': '2',
          'status': 'WAITING',
          'minPlayers': 2,
          'maxPlayers': 4,
          'seats': [
            {'id': '2', 'displayName': 'Priya', 'bot': false, 'online': true}
          ],
        }),
        Room.fromJson({
          'code': 'LIVE42',
          'gameId': 'chess',
          'gameName': 'Chess',
          'hostId': '2',
          'status': 'PLAYING',
          'minPlayers': 2,
          'maxPlayers': 2,
          'seats': [
            {'id': '2', 'displayName': 'Priya', 'bot': false, 'online': true},
            {'id': '3', 'displayName': 'Rohan', 'bot': false, 'online': true},
          ],
        }),
      ];
    await tester.pumpWidget(_app(rooms, RoomsScreen(onEnterRoom: () {})));
    await tester.pump();
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final waiting = _state(light: true)
      ..currentRoom = Room.fromJson({
        'code': 'YBP33D',
        'gameId': 'chess',
        'gameName': 'Chess',
        'hostId': '1',
        'status': 'WAITING',
        'minPlayers': 2,
        'maxPlayers': 2,
        'seats': [
          {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true}
        ],
        'state': null,
      });
    await tester.pumpWidget(_app(waiting, RoomScreen(onLeave: () {})));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('YBP33D'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('light theme: chess board renders', (tester) async {
    _phone(tester);
    final room = Room.fromJson({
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
        'fen': 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        'legalMoves': <String, dynamic>{},
        'lastMove': null,
        'moves': <String>[],
        'status': 'playing',
        'check': false,
        'capturedByWhite': <String>[],
        'capturedByBlack': <String>[],
        'players': ['1', 'bot-1'],
        'turn': 0,
        'finished': false,
        'winner': null,
        'lastEvent': '',
      },
    });
    await tester.pumpWidget(MaterialApp(
      theme: boardverseTheme(light: true),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
              builder: (context) => chessRenderer(context, room, '1', (_) {})),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('chess-pawn-white')), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
