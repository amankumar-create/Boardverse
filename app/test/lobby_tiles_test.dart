import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/games/game_tiles.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/lobby_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

GameInfo _game(String id, String name, int min, int max) =>
    GameInfo.fromJson({
      'id': id,
      'name': name,
      'description': 'desc $name',
      'icon': '🎲',
      'minPlayers': min,
      'maxPlayers': max,
    });

AppState _state() {
  final state = AppState();
  state.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  state.games = [
    _game('chess', 'Chess', 2, 2),
    _game('ludo', 'Ludo', 2, 4),
    _game('snakes-and-ladders', 'Snakes & Ladders', 2, 4),
    _game('connect-four', 'Connect Four', 2, 2),
    _game('tic-tac-toe', 'Tic-Tac-Toe', 2, 2),
  ];
  return state;
}

Widget _app(AppState state, {VoidCallback? onEnterRoom}) =>
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(body: LobbyScreen(onEnterRoom: onEnterRoom ?? () {})),
      ),
    );

void main() {
  testWidgets('lobby shows vector tiles with names, join + open rooms below',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_state()));
    await tester.pump();

    expect(find.byType(GameTile), findsNWidgets(5));
    for (final name in [
      'Chess',
      'Ludo',
      'Snakes & Ladders',
      'Connect Four',
      'Tic-Tac-Toe'
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // Name sits bottom-right of its tile.
    final tileRect = tester.getRect(find.byType(GameTile).first);
    final nameRect = tester.getRect(find.text('Chess'));
    expect(nameRect.right, greaterThan(tileRect.center.dx));
    expect(nameRect.bottom, greaterThan(tileRect.center.dy));
    expect(tileRect.width, greaterThan(150)); // 2-col grid on phone

    expect(find.text('Join a room'), findsOneWidget);
    expect(find.text('Open rooms (live)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Ludo tile asks room size / play with AI',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_state()));
    await tester.pump();

    await tester.tap(find.text('Ludo'));
    await tester.pumpAndSettle();

    expect(find.text('Room size'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Play with AI'), findsOneWidget);
    expect(find.text('Create room & share code'), findsOneWidget);

    // Picking 4 updates the AI button to show bot count.
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    expect(find.text('Play with AI (you + 3 bots)'), findsOneWidget);
  });

  testWidgets('2P game sheet still offers AI vs create room', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var entered = false;
    await tester.pumpWidget(_app(_state(), onEnterRoom: () => entered = true));
    await tester.pump();

    await tester.tap(find.text('Chess'));
    await tester.pumpAndSettle();
    expect(find.text('Room size'), findsOneWidget);
    expect(find.text('Play with AI'), findsOneWidget);

    await tester.tap(find.text('Create room & share code'));
    await tester.pumpAndSettle();
    expect(entered, isTrue);
    expect(find.text('Room size'), findsNothing); // sheet dismissed
  });

  testWidgets('wide layout uses more columns without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_state()));
    await tester.pump();
    expect(find.byType(GameTile), findsNWidgets(5));
    final first = tester.getRect(find.byType(GameTile).first);
    final second = tester.getRect(find.byType(GameTile).at(1));
    expect(second.left, greaterThan(first.right)); // side by side
    expect(tester.takeException(), isNull);
  });
}
