import 'package:boardverse_app/audio/audio_manager.dart';
import 'package:boardverse_app/games/battleship_renderer.dart';
import 'package:boardverse_app/games/game_tiles.dart';
import 'package:boardverse_app/games/optimistic.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/lobby_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records dispatched recipes; maps back to events by identity.
class FakeEngine implements AudioEngine {
  final List<AudioEvent> played = [];
  @override
  void unlock() {}
  @override
  void play(SoundRecipe recipe) {
    played.add(
        soundRecipes.entries.firstWhere((e) => identical(e.value, recipe)).key);
  }
}

List<Map<String, dynamic>> myFleet({List<int> carrierHits = const []}) => [
      {
        'name': 'Carrier',
        'length': 5,
        'cells': [0, 1, 2, 3, 4],
        'hits': carrierHits,
        'sunk': carrierHits.length == 5,
      },
      {
        'name': 'Battleship',
        'length': 4,
        'cells': [20, 21, 22, 23],
        'hits': <int>[],
        'sunk': false,
      },
      {
        'name': 'Cruiser',
        'length': 3,
        'cells': [40, 41, 42],
        'hits': <int>[],
        'sunk': false,
      },
      {
        'name': 'Submarine',
        'length': 3,
        'cells': [60, 61, 62],
        'hits': <int>[],
        'sunk': false,
      },
      {
        'name': 'Destroyer',
        'length': 2,
        'cells': [80, 81],
        'hits': <int>[],
        'sunk': false,
      },
    ];

List<Map<String, dynamic>> shipStatus({bool destroyerSunk = false}) => [
      {'name': 'Carrier', 'length': 5, 'sunk': false},
      {'name': 'Battleship', 'length': 4, 'sunk': false},
      {'name': 'Cruiser', 'length': 3, 'sunk': false},
      {'name': 'Submarine', 'length': 3, 'sunk': false},
      {'name': 'Destroyer', 'length': 2, 'sunk': destroyerSunk},
    ];

Map<String, dynamic> battleshipState({
  String phase = 'PLACEMENT',
  int turn = 0,
  bool myReady = false,
  bool opponentReady = false,
  List<Map<String, dynamic>> myShots = const [],
  List<Map<String, dynamic>> incomingShots = const [],
  List<Map<String, dynamic>> enemySunkShips = const [],
  bool enemyDestroyerSunk = false,
  List<int> shipsAfloat = const [5, 5],
  Map<String, dynamic>? lastShot,
  int moveSeq = 0,
  bool finished = false,
  String? winner,
  List<int> carrierHits = const [],
}) =>
    {
      'players': ['1', '2'],
      'turn': turn,
      'finished': finished,
      'winner': winner,
      'lastEvent': '',
      'phase': phase,
      'gridSize': 10,
      'fleetLengths': [5, 4, 3, 3, 2],
      'ready': [myReady, opponentReady],
      'shipsAfloat': shipsAfloat,
      'lastShot': lastShot,
      'moveSeq': moveSeq,
      'mySeat': 0,
      'myFleet': myFleet(carrierHits: carrierHits),
      'myShots': myShots,
      'incomingShots': incomingShots,
      'enemySunkShips': enemySunkShips,
      'myShipStatus': shipStatus(),
      'enemyShipStatus': shipStatus(destroyerSunk: enemyDestroyerSunk),
      'myReady': myReady,
      'opponentReady': opponentReady,
    };

Room battleshipRoom(Map<String, dynamic> state) => Room.fromJson({
      'code': 'SEA123',
      'gameId': 'battleship',
      'gameName': 'Battleship',
      'hostId': '1',
      'status': state['finished'] == true ? 'FINISHED' : 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 2,
      'seats': [
        {
          'id': '1',
          'displayName': 'Aman',
          'bot': false,
          'online': true,
          'avatarColor': '#B4FF39'
        },
        {
          'id': '2',
          'displayName': 'BoardBot',
          'bot': true,
          'online': true,
          'avatarColor': '#FFD23F'
        },
      ],
      'state': state,
    });

Widget app(Room room,
        {Key? key,
        String myId = '1',
        void Function(Map<String, dynamic>)? onMove,
        bool light = false}) =>
    MaterialApp(
      key: key,
      theme: boardverseTheme(light: light),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Builder(
            builder: (context) =>
                battleshipRenderer(context, room, myId, onMove ?? (_) {}),
          ),
        ),
      ),
    );

Offset placeCellCenter(WidgetTester tester, int cell) =>
    tester.getCenter(find.byKey(Key('battleship-place-cell-$cell')));

/// Press on [fromCell]'s centre and drag to [toCell]'s centre in
/// steps, leaving the pointer down so mid-drag state can be checked.
Future<TestGesture> dragShipTo(WidgetTester tester, int fromCell, int toCell,
    {PointerDeviceKind kind = PointerDeviceKind.touch}) async {
  final from = placeCellCenter(tester, fromCell);
  final to = placeCellCenter(tester, toCell);
  final gesture = await tester.startGesture(from, kind: kind);
  for (var i = 1; i <= 4; i++) {
    await gesture.moveTo(Offset.lerp(from, to, i / 4)!);
    await tester.pump();
  }
  return gesture;
}

/// Tap a placement cell with an explicit pointer timestamp, so
/// double-tap windows can be crossed deterministically (test pointer
/// timestamps do not advance with pump durations).
Future<void> tapPlaceCell(WidgetTester tester, int cell,
    {Duration stamp = Duration.zero}) async {
  final gesture = await tester.startGesture(placeCellCenter(tester, cell));
  await gesture.up(timeStamp: stamp);
  await tester.pump();
}

Color tintColor(WidgetTester tester, int cell) {
  final container =
      tester.widget<Container>(find.byKey(Key('battleship-drag-tint-$cell')));
  return (container.decoration as BoxDecoration).color!;
}

const validTint = Color(0xFF2FD35F);
const invalidTint = Color(0xFFFF5D5D); // danger

Set<int> placedShipCells(WidgetTester tester) => {
      for (var cell = 0; cell < 100; cell++)
        if (find
            .byKey(Key('battleship-place-ship-$cell'))
            .evaluate()
            .isNotEmpty)
          cell
    };

void main() {
  group('optimistic battleship', () {
    final placements = [
      {'row': 0, 'col': 0, 'horizontal': true, 'length': 5},
      {'row': 2, 'col': 0, 'horizontal': true, 'length': 4},
      {'row': 4, 'col': 0, 'horizontal': true, 'length': 3},
      {'row': 6, 'col': 0, 'horizontal': true, 'length': 3},
      {'row': 8, 'col': 0, 'horizontal': true, 'length': 2},
    ];

    test('place locks in; predicts battle start when opponent ready', () {
      final waiting = applyOptimisticMove('battleship', battleshipState(),
          {'action': 'place', 'placements': placements}, 0)!;
      expect(waiting['myReady'], isTrue);
      expect(waiting['phase'], 'PLACEMENT');
      expect((waiting['myFleet'] as List).length, 5);

      final battle = applyOptimisticMove(
          'battleship',
          battleshipState(opponentReady: true),
          {'action': 'place', 'placements': placements},
          0)!;
      expect(battle['phase'], 'BATTLE');
      expect(battle['turn'], 0, reason: 'seat 0 fires first');

      expect(
          applyOptimisticMove('battleship', battleshipState(myReady: true),
              {'action': 'place', 'placements': placements}, 0),
          isNull,
          reason: 'already locked in');
    });

    test('fire renders pending marker, never guesses the result', () {
      final state =
          battleshipState(phase: 'BATTLE', myReady: true, opponentReady: true);
      final next = applyOptimisticMove(
          'battleship', state, {'action': 'fire', 'cell': 42}, 0)!;
      expect(next['myShots'], [
        {'cell': 42, 'result': 'pending'}
      ]);
      expect(next['moveSeq'], 1, reason: 'reveal lands on the same seq');
      expect((next['lastShot'] as Map)['result'], 'pending');
      expect(next['turn'], 1, reason: 'hit or miss, the turn passes');
      // Confirmed state untouched for rollback on ERROR.
      expect(state['myShots'], isEmpty);
      expect(state['moveSeq'], 0);

      expect(
          applyOptimisticMove(
              'battleship', next, {'action': 'fire', 'cell': 42}, 0),
          isNull,
          reason: 'repeat shot');
      expect(
          applyOptimisticMove('battleship', battleshipState(),
              {'action': 'fire', 'cell': 42}, 0),
          isNull,
          reason: 'still placing');
    });
  });

  group('battleship placement', () {
    testWidgets('shuffle / rotate / move / ready flow sends a valid fleet',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      await tester.pumpWidget(
          app(battleshipRoom(battleshipState()), onMove: (m) => sent = m));
      await tester.pump();
      final initial = placedShipCells(tester);
      expect(initial.length, 17);

      // Shuffle re-rolls locally and instantly.
      var shuffled = initial;
      for (var i = 0;
          i < 5 &&
              shuffled.length == initial.length &&
              shuffled.containsAll(initial);
          i++) {
        await tester.tap(find.byKey(const Key('battleship-shuffle')));
        await tester.pump();
        shuffled = placedShipCells(tester);
      }
      expect(shuffled.length, 17);
      expect(shuffled.containsAll(initial), isFalse,
          reason: 'shuffle moved the fleet');

      // Back to the known draft for deterministic rotate/move checks
      // (fresh widget state, so the shuffled local fleet is gone).
      await tester.pumpWidget(app(battleshipRoom(battleshipState()),
          key: UniqueKey(), onMove: (m) => sent = m));
      await tester.pump();
      // The local fleet is mine now (dirty), so the server draft does not
      // overwrite it; select the carrier pip and rotate it.
      await tester.tap(find.byKey(const Key('battleship-ship-pip-0')));
      await tester.pump();
      final beforeRotate = placedShipCells(tester);
      await tester.tap(find.byKey(const Key('battleship-rotate')));
      await tester.pump();
      final afterRotate = placedShipCells(tester);
      expect(afterRotate.length, 17);
      expect(afterRotate.containsAll(beforeRotate), isFalse,
          reason: 'rotate turned the selected ship');

      // Ready sends the full placement list, fleet lengths 5/4/3/3/2,
      // in bounds and non-overlapping.
      await tester.tap(find.byKey(const Key('battleship-ready')));
      await tester.pump();
      expect(sent?['action'], 'place');
      final placements = (sent?['placements'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      expect(placements.length, 5);
      expect(
          placements.map((p) => p['length']).toList()..sort(), [2, 3, 3, 4, 5]);
      final cells = <int>{};
      for (final p in placements) {
        for (var k = 0; k < (p['length'] as int); k++) {
          final row = (p['row'] as int) + (p['horizontal'] == true ? 0 : k);
          final col = (p['col'] as int) + (p['horizontal'] == true ? k : 0);
          expect(row, inInclusiveRange(0, 9));
          expect(col, inInclusiveRange(0, 9));
          expect(cells.add(row * 10 + col), isTrue, reason: 'no overlap');
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap ship selects, tap water moves it there', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(battleshipRoom(battleshipState())));
      await tester.pump();
      // Destroyer sits at 80-81; tap it, then tap cell 95.
      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('battleship-place-cell-95')));
      await tester.pump();
      final cells = placedShipCells(tester);
      expect(cells, containsAll([95, 96]));
      expect(cells, isNot(contains(80)));
      expect(cells.length, 17);
    });

    testWidgets('ready state locks controls and shows waiting', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(battleshipRoom(
          battleshipState(myReady: true, opponentReady: false))));
      await tester.pump();
      expect(find.text('✓ Ready — waiting…'), findsOneWidget);
      final shuffle = tester
          .widget<OutlinedButton>(find.byKey(const Key('battleship-shuffle')));
      expect(shuffle.onPressed, isNull);
      final ready = tester
          .widget<FilledButton>(find.byKey(const Key('battleship-ready')));
      expect(ready.onPressed, isNull);
    });
  });

  group('battleship drag placement', () {
    late FakeEngine engine;
    late DateTime now;
    late AudioManager audio;

    setUp(() {
      engine = FakeEngine();
      now = DateTime(2027, 1, 2);
      audio = AudioManager.instance;
      audio.debugSetEngine(engine);
      audio.debugSetClock(() => now);
      audio.debugResetState();
    });
    tearDown(() {
      audio.debugResetState();
      audio.debugSetClock(DateTime.now);
    });

    Future<void> pumpPlacement(WidgetTester tester,
        {void Function(Map<String, dynamic>)? onMove}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester
          .pumpWidget(app(battleshipRoom(battleshipState()), onMove: onMove));
      await tester.pump();
    }

    testWidgets(
        'drag places exactly on target cell, stern grab keeps '
        'offset, Ready sends dragged fleet', (tester) async {
      Map<String, dynamic>? sent;
      await pumpPlacement(tester, onMove: (m) => sent = m);

      // Destroyer bow 80 -> 95, checking the ghost + green tint live.
      var gesture = await dragShipTo(tester, 80, 95);
      expect(find.byKey(const Key('battleship-drag-ghost')), findsOneWidget);
      expect(find.bySemanticsLabel('Destroyer dragging'), findsOneWidget);
      expect(tintColor(tester, 95), validTint.withValues(alpha: 0.48));
      expect(tintColor(tester, 96), validTint.withValues(alpha: 0.48));
      expect(find.text('Release to drop'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      var cells = placedShipCells(tester);
      expect(cells, containsAll([95, 96]));
      expect(cells, isNot(contains(80)));
      expect(cells.length, 17);
      expect(find.byKey(const Key('battleship-drag-ghost')), findsNothing);
      expect(engine.played, [AudioEvent.buttonTap, AudioEvent.discPlace],
          reason: 'soft pickup, thock on drop');

      // Grab the submarine by its stern (62) and pull the pointer to
      // 57: the bow must land at 55, identity/length preserved.
      now = now.add(const Duration(milliseconds: 300));
      gesture = await dragShipTo(tester, 62, 57);
      expect(find.bySemanticsLabel('Submarine dragging'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      cells = placedShipCells(tester);
      expect(cells, containsAll([55, 56, 57]));
      expect(cells, isNot(contains(60)));
      expect(cells.length, 17);

      // Ready submits the dragged positions, server contract unchanged.
      now = now.add(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('battleship-ready')));
      await tester.pump();
      expect(sent?['action'], 'place');
      final placements = (sent?['placements'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      expect(
          placements[3], {'row': 5, 'col': 5, 'horizontal': true, 'length': 3});
      expect(
          placements[4], {'row': 9, 'col': 5, 'horizontal': true, 'length': 2});
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'invalid drops (overlap, out of bounds) tint red and '
        'return to origin', (tester) async {
      await pumpPlacement(tester);
      final initial = placedShipCells(tester);

      // Destroyer onto the submarine at 60-61: overlap.
      var gesture = await dragShipTo(tester, 80, 60);
      expect(tintColor(tester, 60), invalidTint.withValues(alpha: 0.48));
      expect(tintColor(tester, 61), invalidTint.withValues(alpha: 0.48));
      expect(find.text("✕ Won't fit there"), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(placedShipCells(tester), initial,
          reason: 'overlap drop snapped back to origin');

      // Carrier bow to column 8: stern hangs off the edge.
      gesture = await dragShipTo(tester, 0, 8);
      expect(find.byKey(const Key('battleship-drag-ghost')), findsOneWidget);
      expect(tintColor(tester, 8), invalidTint.withValues(alpha: 0.48));
      expect(tintColor(tester, 9), invalidTint.withValues(alpha: 0.48));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(placedShipCells(tester), initial,
          reason: 'out-of-bounds drop snapped back to origin');
      expect(find.byKey(const Key('battleship-drag-ghost')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'double-tap rotates in place; impossible rotation '
        'flashes red and changes nothing', (tester) async {
      await pumpPlacement(tester);
      final initial = placedShipCells(tester);

      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.pump();
      var cells = placedShipCells(tester);
      expect(cells, containsAll([80, 90]), reason: 'destroyer turned');
      expect(cells, isNot(contains(81)));
      expect(find.byKey(const Key('battleship-lifted-ship')), findsNothing,
          reason: 'plain double-tap settles, not held');
      expect(find.text('Drag a ship · double-tap to rotate'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.pump();
      expect(placedShipCells(tester), initial, reason: 'rotated back');

      // Battleship (20-23) fits nowhere turned: flash, no change.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('battleship-place-cell-20')));
      await tester.tap(find.byKey(const Key('battleship-place-cell-20')));
      await tester.pump();
      expect(find.byKey(const Key('battleship-flash-20')), findsOneWidget);
      expect(find.byKey(const Key('battleship-flash-40')), findsOneWidget);
      expect(placedShipCells(tester), initial);
      expect(find.byKey(const Key('battleship-lifted-ship')), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('battleship-flash-20')), findsNothing,
          reason: 'flash clears itself');
    });

    testWidgets(
        'tap picks up, tap water places, tap again puts down; '
        'invalid water keeps it held', (tester) async {
      await pumpPlacement(tester);

      await tester.tap(find.byKey(const Key('battleship-place-cell-80')));
      await tester.pump();
      expect(find.byKey(const Key('battleship-lifted-ship')), findsOneWidget);
      expect(find.bySemanticsLabel('Destroyer lifted'), findsOneWidget);
      expect(
          find.text('Tap water to place · double-tap rotates'), findsOneWidget);

      await tester.tap(find.byKey(const Key('battleship-place-cell-95')));
      await tester.pump();
      expect(placedShipCells(tester), containsAll([95, 96]));
      expect(find.byKey(const Key('battleship-lifted-ship')), findsNothing);

      // Pick up and put straight back down (taps a second apart, so
      // no double-tap rotate).
      await tapPlaceCell(tester, 95, stamp: const Duration(seconds: 1));
      await tapPlaceCell(tester, 95, stamp: const Duration(seconds: 2));
      expect(find.byKey(const Key('battleship-lifted-ship')), findsNothing);
      expect(placedShipCells(tester), containsAll([95, 96]));

      // Held submarine's bow tapped to 93 would overlap the
      // destroyer at 95: flash, still held at 60-62.
      await tapPlaceCell(tester, 60, stamp: const Duration(seconds: 3));
      await tester.tap(find.byKey(const Key('battleship-place-cell-93')));
      await tester.pump();
      expect(find.byKey(const Key('battleship-flash-93')), findsOneWidget);
      expect(find.byKey(const Key('battleship-flash-95')), findsOneWidget);
      expect(find.byKey(const Key('battleship-lifted-ship')), findsOneWidget);
      expect(placedShipCells(tester), containsAll([60, 61, 62, 95, 96]));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('battleship-place-cell-63')));
      await tester.pump();
      expect(placedShipCells(tester), containsAll([63, 64, 65, 95, 96]));
      expect(find.byKey(const Key('battleship-lifted-ship')), findsNothing);
    });

    testWidgets('pip picks up, rotate button turns the held ship',
        (tester) async {
      await pumpPlacement(tester);
      await tester.tap(find.byKey(const Key('battleship-ship-pip-4')));
      await tester.pump();
      expect(find.bySemanticsLabel('Destroyer lifted'), findsOneWidget);

      await tester.tap(find.byKey(const Key('battleship-rotate')));
      await tester.pump();
      var cells = placedShipCells(tester);
      expect(cells, containsAll([80, 90]));
      expect(cells, isNot(contains(81)));
      expect(find.byKey(const Key('battleship-lifted-ship')), findsOneWidget,
          reason: 'still held after button rotate');

      await tester.tap(find.byKey(const Key('battleship-place-cell-85')));
      await tester.pump();
      cells = placedShipCells(tester);
      expect(cells, containsAll([85, 95]), reason: 'placed vertically');
      expect(cells.length, 17);
    });

    testWidgets('mouse drag works like touch', (tester) async {
      await pumpPlacement(tester);
      final gesture =
          await dragShipTo(tester, 80, 85, kind: PointerDeviceKind.mouse);
      expect(find.byKey(const Key('battleship-drag-ghost')), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      final cells = placedShipCells(tester);
      expect(cells, containsAll([85, 86]));
      expect(cells, isNot(contains(80)));
    });

    testWidgets('dragging a ship does not scroll the page', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Builder(
                  builder: (context) => battleshipRenderer(
                      context, battleshipRoom(battleshipState()), '1', (_) {}),
                ),
              ),
              const SizedBox(height: 1200),
            ]),
          ),
        ),
      ));
      await tester.pump();
      final gesture = await dragShipTo(tester, 80, 50);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(placedShipCells(tester), containsAll([50, 51]),
          reason: 'vertical drag moved the ship');
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scroll.position.pixels, 0, reason: 'page never scrolled');
    });
  });

  group('battleship battle', () {
    late FakeEngine engine;
    late DateTime now;
    late AudioManager audio;

    setUp(() {
      engine = FakeEngine();
      now = DateTime(2027, 1, 2);
      audio = AudioManager.instance;
      audio.debugSetEngine(engine);
      audio.debugSetClock(() => now);
      audio.debugResetState();
    });
    tearDown(() {
      audio.debugResetState();
      audio.debugSetClock(DateTime.now);
    });

    Map<String, dynamic> battle({
      int turn = 0,
      List<Map<String, dynamic>> myShots = const [],
      List<Map<String, dynamic>> incomingShots = const [],
      List<Map<String, dynamic>> enemySunkShips = const [],
      bool enemyDestroyerSunk = false,
      List<int> shipsAfloat = const [5, 5],
      Map<String, dynamic>? lastShot,
      int moveSeq = 0,
      List<int> carrierHits = const [],
    }) =>
        battleshipState(
          phase: 'BATTLE',
          turn: turn,
          myReady: true,
          opponentReady: true,
          myShots: myShots,
          incomingShots: incomingShots,
          enemySunkShips: enemySunkShips,
          enemyDestroyerSunk: enemyDestroyerSunk,
          shipsAfloat: shipsAfloat,
          lastShot: lastShot,
          moveSeq: moveSeq,
          carrierHits: carrierHits,
        );

    testWidgets('fire optimistic whoosh, hit boom on reveal, once only',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      final state = battle();
      await tester
          .pumpWidget(app(battleshipRoom(state), onMove: (m) => sent = m));
      await tester.pump();
      expect(engine.played, isEmpty, reason: 'no sound on first load');
      expect(find.text('🎯 Your shot'), findsOneWidget);

      await tester.tap(find.byKey(const Key('battleship-enemy-cell-42')));
      await tester.pump();
      expect(sent, {'action': 'fire', 'cell': 42});

      // AppState renders the optimistic pending shot in the same frame.
      final optimistic = applyOptimisticMove(
          'battleship', state, {'action': 'fire', 'cell': 42}, 0)!;
      await tester.pumpWidget(app(battleshipRoom(optimistic)));
      await tester.pump();
      expect(
          find.byKey(const Key('battleship-enemy-pending-42')), findsOneWidget);
      expect(find.byKey(const Key('battleship-enemy-anim')), findsOneWidget);
      expect(engine.played, [AudioEvent.shotFire],
          reason: 'whoosh at tap, result not guessed');

      // Server reveal on the same seq: boom synced to the explosion.
      now = now.add(const Duration(milliseconds: 400));
      final confirmed = battle(
        turn: 1,
        myShots: [
          {'cell': 42, 'result': 'hit'}
        ],
        lastShot: {
          'seat': 0,
          'cell': 42,
          'result': 'hit',
          'sunkCells': <int>[],
          'sunkName': null,
          'seq': 1,
        },
        moveSeq: 1,
      );
      await tester.pumpWidget(app(battleshipRoom(confirmed)));
      await tester.pump();
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shotHit]);
      expect(find.byKey(const Key('battleship-enemy-hit-42')), findsOneWidget);
      expect(
          find.byKey(const Key('battleship-enemy-pending-42')), findsNothing);

      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(audio.hasActiveAnimations, isFalse);
      // Repeat broadcast of the same seq: silent, no replay.
      await tester.pumpWidget(app(battleshipRoom(confirmed)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shotHit]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('miss splashes, sunk horns and strikes the pip',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // Miss reveal.
      var state = battle();
      await tester.pumpWidget(app(battleshipRoom(state)));
      await tester.pump();
      var optimistic = applyOptimisticMove(
          'battleship', state, {'action': 'fire', 'cell': 55}, 0)!;
      await tester.pumpWidget(app(battleshipRoom(optimistic)));
      await tester.pump();
      now = now.add(const Duration(milliseconds: 400));
      await tester.pumpWidget(app(battleshipRoom(battle(
        turn: 1,
        myShots: [
          {'cell': 55, 'result': 'miss'}
        ],
        lastShot: {
          'seat': 0,
          'cell': 55,
          'result': 'miss',
          'sunkCells': <int>[],
          'sunkName': null,
          'seq': 1,
        },
        moveSeq: 1,
      ))));
      await tester.pump();
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shotSplash]);
      expect(find.byKey(const Key('battleship-enemy-miss-55')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();

      // Sunk reveal: horn, outline cells, pip struck through.
      now = now.add(const Duration(seconds: 2));
      state = battle(
        myShots: [
          {'cell': 80, 'result': 'hit'}
        ],
        moveSeq: 2,
        lastShot: {
          'seat': 1,
          'cell': 55,
          'result': 'miss',
          'sunkCells': <int>[],
          'sunkName': null,
          'seq': 2,
        },
      );
      await tester.pumpWidget(app(battleshipRoom(state)));
      await tester.pump();
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();
      engine.played.clear();
      optimistic = applyOptimisticMove(
          'battleship', state, {'action': 'fire', 'cell': 81}, 0)!;
      await tester.pumpWidget(app(battleshipRoom(optimistic)));
      await tester.pump();
      expect(engine.played, [AudioEvent.shotFire]);
      now = now.add(const Duration(milliseconds: 400));
      await tester.pumpWidget(app(battleshipRoom(battle(
        turn: 1,
        myShots: [
          {'cell': 80, 'result': 'hit'},
          {'cell': 81, 'result': 'sunk'},
        ],
        enemySunkShips: [
          {
            'name': 'Destroyer',
            'length': 2,
            'cells': [80, 81]
          }
        ],
        enemyDestroyerSunk: true,
        shipsAfloat: const [5, 4],
        lastShot: {
          'seat': 0,
          'cell': 81,
          'result': 'sunk',
          'sunkCells': [80, 81],
          'sunkName': 'Destroyer',
          'seq': 3,
        },
        moveSeq: 3,
      ))));
      await tester.pump();
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shipSunk]);
      expect(find.byKey(const Key('battleship-enemy-ship-80')), findsOneWidget);
      expect(find.byKey(const Key('battleship-enemy-ship-81')), findsOneWidget);
      expect(find.bySemanticsLabel('Destroyer sunk'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('opponent shot animates on broadcast once, own grid shows it',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(battleshipRoom(battle(
        incomingShots: [
          {'cell': 55, 'result': 'miss'}
        ],
      ))));
      await tester.pump();
      expect(engine.played, isEmpty, reason: 'no replay on first load');
      expect(find.byKey(const Key('battleship-own-miss-55')), findsOneWidget,
          reason: 'incoming miss dot on my grid');

      // Bot fires at my carrier (cell 0): whoosh, then boom at impact.
      final after = battle(
        turn: 0,
        incomingShots: [
          {'cell': 55, 'result': 'miss'},
          {'cell': 0, 'result': 'hit'},
        ],
        carrierHits: const [0],
        lastShot: {
          'seat': 1,
          'cell': 0,
          'result': 'hit',
          'sunkCells': <int>[],
          'sunkName': null,
          'seq': 1,
        },
        moveSeq: 1,
      );
      await tester.pumpWidget(app(battleshipRoom(after)));
      await tester.pump();
      expect(engine.played, [AudioEvent.shotFire]);
      expect(find.byKey(const Key('battleship-own-anim')), findsOneWidget);
      now = now.add(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shotHit],
          reason: 'boom at shell impact, not at broadcast');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(audio.hasActiveAnimations, isFalse);

      await tester.pumpWidget(app(battleshipRoom(after)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(engine.played, [AudioEvent.shotFire, AudioEvent.shotHit],
          reason: 'seq dedupe: confirm/repeat never replays');
      expect(tester.takeException(), isNull);
    });

    testWidgets('chips and pips do not shift when turn/afloat change',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(battleshipRoom(battle())));
      await tester.pump();
      final chip0 = tester.getRect(find.byKey(const Key('battleship-chip-0')));
      final chip1 = tester.getRect(find.byKey(const Key('battleship-chip-1')));
      final pip =
          tester.getRect(find.byKey(const Key('battleship-enemy-pip-4')));
      final cell =
          tester.getRect(find.byKey(const Key('battleship-enemy-cell-0')));

      await tester.pumpWidget(app(battleshipRoom(battle(
        turn: 1,
        enemyDestroyerSunk: true,
        shipsAfloat: const [5, 4],
        enemySunkShips: [
          {
            'name': 'Destroyer',
            'length': 2,
            'cells': [80, 81]
          }
        ],
        myShots: [
          {'cell': 80, 'result': 'hit'},
          {'cell': 81, 'result': 'sunk'},
        ],
        moveSeq: 3,
        lastShot: {
          'seat': 0,
          'cell': 81,
          'result': 'sunk',
          'sunkCells': [80, 81],
          'sunkName': 'Destroyer',
          'seq': 3,
        },
      ))));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      expect(tester.getRect(find.byKey(const Key('battleship-chip-0'))), chip0);
      expect(tester.getRect(find.byKey(const Key('battleship-chip-1'))), chip1);
      expect(
          tester.getRect(find.byKey(const Key('battleship-enemy-pip-4'))), pip);
      expect(tester.getRect(find.byKey(const Key('battleship-enemy-cell-0'))),
          cell);
      expect(chip0.height, 46);
    });

    testWidgets('fits 390x844 without overflow in both themes, both phases',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final light in [false, true]) {
        await tester
            .pumpWidget(app(battleshipRoom(battleshipState()), light: light));
        await tester.pump();
        expect(tester.takeException(), isNull,
            reason: 'placement light=$light');
        final placeCell =
            tester.getRect(find.byKey(const Key('battleship-place-cell-99')));
        expect(placeCell.bottom, lessThan(844));
        expect(placeCell.right, lessThanOrEqualTo(390));

        await tester.pumpWidget(app(
            battleshipRoom(battle(
              myShots: [
                {'cell': 42, 'result': 'hit'},
                {'cell': 55, 'result': 'miss'},
              ],
              incomingShots: [
                {'cell': 0, 'result': 'hit'},
              ],
              carrierHits: const [0],
            )),
            light: light));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'battle light=$light');
        final ownCell =
            tester.getRect(find.byKey(const Key('battleship-own-cell-99')));
        expect(ownCell.bottom, lessThan(844));
        expect(ownCell.right, lessThanOrEqualTo(390));
        final enemyCellSize =
            tester.getSize(find.byKey(const Key('battleship-enemy-cell-42')));
        expect(enemyCellSize.width, greaterThan(32),
            reason: '10x10 tap targets on a 390 phone');
        expect(enemyCellSize.height, greaterThan(32));
      }
    });

    test('tile painter, accent and lobby order are battleship-specific', () {
      expect(gameTilePainter('battleship').runtimeType.toString(),
          contains('Battleship'));
      expect(gameTilePainter('battleship', light: true).runtimeType.toString(),
          contains('Battleship'));
      expect(gameAccent('battleship'), ocean);
      expect(preferredGameOrder.last, 'battleship');
      expect(
          preferredGameOrder[preferredGameOrder.length - 2], 'dots-and-boxes');
    });
  });
}
