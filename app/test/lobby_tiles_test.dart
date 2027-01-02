import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/games/game_tiles.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/lobby_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

GameInfo _game(String id, String name, int min, int max) => GameInfo.fromJson({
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
  testWidgets(
      'lobby shows vector tiles with names only (joining moved to Rooms)',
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

    // Join-by-code + open rooms moved to the Rooms tab.
    expect(find.bySemanticsLabel('Join room'), findsNothing);
    expect(find.text('CODE'), findsNothing);
    expect(find.byType(TextField), findsNothing);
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

    expect(find.text('Players'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Play vs AI'), findsOneWidget);
    expect(find.text('Friends'), findsOneWidget);

    // Picking 4 updates the AI button to show bot count.
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    expect(find.text('AI ×3'), findsOneWidget);
  });

  testWidgets('2P game sheet still offers AI vs create room', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var entered = false;
    final state = _state();
    await tester.pumpWidget(_app(state, onEnterRoom: () => entered = true));
    await tester.pump();

    await tester.tap(find.text('Chess'));
    await tester.pumpAndSettle();
    expect(find.text('Players'), findsOneWidget);
    expect(find.text('Play vs AI'), findsOneWidget);

    await tester.tap(find.text('Friends'));
    await tester.pumpAndSettle();
    expect(entered, isTrue);
    expect(find.text('Players'), findsNothing); // sheet dismissed
    state.leaveRoom(); // cancel the entering-room timeout
  });

  testWidgets('Punchline sheet: number-only chips, aligned headings',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _state();
    state.games = [_game('punchline', 'Punchline', 3, 8)];
    await tester.pumpWidget(_app(state));
    await tester.pump();

    await tester.tap(find.text('Punchline'));
    await tester.pumpAndSettle();

    // Plain headings, flush left at the same x.
    final playersRect = tester.getRect(find.text('Players'));
    final roundsRect = tester.getRect(find.text('Rounds'));
    expect(playersRect.left, roundsRect.left);
    expect(find.byIcon(Icons.people), findsNothing);
    expect(find.byIcon(Icons.replay), findsNothing);

    // Numbers alone — no head/star/repeat emoji sublabels.
    for (final emoji in ['👤', '👤👤👤', '👤👤👤👤+', '⭐', '🔁']) {
      expect(find.text(emoji), findsNothing, reason: emoji);
    }
    expect(find.bySemanticsLabel('3 players'), findsOneWidget);
    expect(find.bySemanticsLabel('5 rounds'), findsOneWidget);

    // Player chips 3..8: one row, same centre line.
    final chipRects = [
      for (final n in [3, 4, 5, 6, 7, 8])
        tester.getRect(find.bySemanticsLabel('$n players')),
    ];
    final first = chipRects.first;
    for (final rect in chipRects.skip(1)) {
      expect(rect.center.dy, first.center.dy);
    }
    // Chip containers: semantics nodes for player counts share height.
    final chipSizes = [
      for (final n in [3, 4, 5, 6, 7, 8])
        tester.getSize(find.bySemanticsLabel('$n players')),
    ];
    for (final size in chipSizes.skip(1)) {
      expect(size.width, closeTo(chipSizes.first.width, 0.1));
      expect(size.height, chipSizes.first.height);
    }
    expect(tester.takeException(), isNull);
  });

  test('preferred tile order, unknown games last in server order', () {
    final games = [
      _game('punchline', 'Punchline', 3, 8),
      _game('connect-four', 'Connect Four', 2, 2),
      _game('future-b', 'Future B', 2, 2),
      _game('ludo', 'Ludo', 2, 4),
      _game('uno', 'Uno', 2, 4),
      _game('chess', 'Chess', 2, 2),
      _game('snakes-and-ladders', 'Snakes & Ladders', 2, 4),
      _game('tic-tac-toe', 'Tic-Tac-Toe', 2, 2),
      _game('future-a', 'Future A', 2, 2),
      _game('reversi', 'Reversi', 2, 2),
      _game('dots-and-boxes', 'Dots and Boxes', 2, 4),
      _game('battleship', 'Battleship', 2, 2),
    ];
    expect(orderGames(games).map((g) => g.id).toList(), [
      'uno',
      'tic-tac-toe',
      'chess',
      'ludo',
      'snakes-and-ladders',
      'connect-four',
      'punchline',
      'reversi',
      'dots-and-boxes',
      'battleship',
      'future-b',
      'future-a',
    ]);
  });

  testWidgets('lobby renders tiles in preferred order', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _state();
    state.games = [
      _game('punchline', 'Punchline', 3, 8),
      _game('ludo', 'Ludo', 2, 4),
      _game('uno', 'Uno', 2, 4),
      _game('connect-four', 'Connect Four', 2, 2),
      _game('tic-tac-toe', 'Tic-Tac-Toe', 2, 2),
      _game('snakes-and-ladders', 'Snakes & Ladders', 2, 4),
      _game('chess', 'Chess', 2, 2),
      _game('reversi', 'Reversi', 2, 2),
      _game('dots-and-boxes', 'Dots and Boxes', 2, 4),
      _game('battleship', 'Battleship', 2, 2),
    ];
    await tester.pumpWidget(_app(state));
    await tester.pump();
    final tiles = tester.widgetList<GameTile>(find.byType(GameTile)).toList();
    expect(tiles.map((t) => t.game.id).toList(), preferredGameOrder);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide layout uses more columns without overflow', (tester) async {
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
