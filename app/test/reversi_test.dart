import 'package:boardverse_app/audio/audio_manager.dart';
import 'package:boardverse_app/games/game_tiles.dart';
import 'package:boardverse_app/games/optimistic.dart';
import 'package:boardverse_app/games/reversi_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/theme.dart';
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

List<int> initialBoard() {
  final board = List.filled(64, 0);
  board[27] = 2;
  board[28] = 1;
  board[35] = 1;
  board[36] = 2;
  return board;
}

Map<String, dynamic> reversiState({
  List<int>? board,
  int turn = 0,
  List<int> legalMoves = const [19, 26, 37, 44],
  List<int> scores = const [2, 2],
  int moveSeq = 0,
  int? lastMove,
  List<int> flipped = const [],
  bool finished = false,
  String? winner,
  bool passed = false,
}) =>
    {
      'players': ['1', '2'],
      'turn': turn,
      'finished': finished,
      'winner': winner,
      'lastEvent': '',
      'board': board ?? initialBoard(),
      'scores': scores,
      'legalMoves': legalMoves,
      'lastMove': lastMove,
      'lastMoveSeat': lastMove == null ? null : 1 - turn,
      'flipped': flipped,
      'passed': passed,
      'moveSeq': moveSeq,
    };

Room reversiRoom(Map<String, dynamic> state, {String status = 'PLAYING'}) =>
    Room.fromJson({
      'code': 'REV123',
      'gameId': 'reversi',
      'gameName': 'Reversi',
      'hostId': '1',
      'status': status,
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
        {String myId = '1',
        void Function(Map<String, dynamic>)? onMove,
        bool light = false}) =>
    MaterialApp(
      theme: boardverseTheme(light: light),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Builder(
            builder: (context) =>
                reversiRenderer(context, room, myId, onMove ?? (_) {}),
          ),
        ),
      ),
    );

void main() {
  group('optimistic reversi', () {
    test('places, flips, updates scores/turn/legal moves, pre-bumps seq', () {
      final state = reversiState();
      final next = applyOptimisticMove('reversi', state, {'cell': 19}, 0)!;
      expect((next['board'] as List)[19], 1);
      expect((next['board'] as List)[27], 1, reason: 'flipped disc');
      expect(next['scores'], [4, 1]);
      expect(next['flipped'], [27]);
      expect(next['lastMove'], 19);
      expect(next['moveSeq'], 1, reason: 'confirm must not replay the wave');
      expect(next['turn'], 1);
      expect(next['legalMoves'], isNotEmpty);
      // Confirmed state untouched for rollback.
      expect((state['board'] as List)[19], 0);
      expect(state['moveSeq'], 0);
    });

    test('multi-direction flip and illegal move returns null', () {
      final board = List.filled(64, 0);
      board[28] = 2;
      board[29] = 1;
      board[35] = 2;
      board[43] = 1;
      board[36] = 2;
      board[45] = 1;
      final next = applyOptimisticMove(
          'reversi', reversiState(board: board), {'cell': 27}, 0)!;
      expect(next['flipped'], [28, 35, 36]);
      expect(next['scores'], [7, 0]);

      expect(applyOptimisticMove('reversi', reversiState(), {'cell': 0}, 0),
          isNull,
          reason: 'flips nothing');
      expect(applyOptimisticMove('reversi', reversiState(), {'cell': 27}, 0),
          isNull,
          reason: 'occupied');
    });

    test('predicts automatic pass: opponent stuck, I go again', () {
      final board = List.filled(64, 1);
      board[0] = 0;
      board[1] = 2;
      board[61] = 0;
      board[62] = 2;
      final next = applyOptimisticMove(
          'reversi',
          reversiState(board: board, legalMoves: [0, 61], moveSeq: 5),
          {'cell': 0},
          0)!;
      expect(next['passed'], isTrue);
      expect(next['lastEvent'], 'No moves — pass');
      expect(next['turn'], 0);
      expect(next['legalMoves'], [61]);
      expect(next['scores'], [62, 1]);
    });

    test('predicts game end and draw', () {
      final board = List.filled(64, 2);
      for (var i = 2; i <= 31; i++) {
        board[i] = 1;
      }
      board[0] = 0;
      final next = applyOptimisticMove(
          'reversi', reversiState(board: board), {'cell': 0}, 0)!;
      expect(next['finished'], isTrue);
      expect(next['winner'], isNull);
      expect(next['scores'], [32, 32]);
      expect(next['legalMoves'], isEmpty);
    });
  });

  group('reversi renderer', () {
    testWidgets('legal dots only on my turn', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(reversiRoom(reversiState())));
      await tester.pump();
      for (final cell in [19, 26, 37, 44]) {
        expect(find.byKey(Key('reversi-legal-$cell')), findsOneWidget);
      }
      expect(find.byKey(const Key('reversi-disc-27')), findsOneWidget);
      expect(find.text('Your move'), findsOneWidget);

      // Opponent to move: no dots, even though legalMoves are in state.
      await tester.pumpWidget(app(reversiRoom(reversiState(turn: 1))));
      await tester.pump();
      for (final cell in [19, 26, 37, 44]) {
        expect(find.byKey(Key('reversi-legal-$cell')), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap sends move; optimistic state places and flips instantly',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      final state = reversiState();
      await tester.pumpWidget(app(reversiRoom(state), onMove: (m) => sent = m));
      await tester.pump();

      await tester.tap(find.byKey(const Key('reversi-cell-19')));
      await tester.pump();
      expect(sent, {'cell': 19});

      // AppState would now render the optimistic state in the same frame.
      final optimistic =
          applyOptimisticMove('reversi', state, {'cell': 19}, 0)!;
      await tester.pumpWidget(app(reversiRoom(optimistic)));
      await tester.pump(const Duration(milliseconds: 120)); // mid-flip
      expect(find.byKey(const Key('reversi-disc-19')), findsOneWidget);
      expect(find.byKey(const Key('reversi-disc-27')), findsOneWidget);
      expect(find.byKey(const Key('reversi-last-move')), findsOneWidget);
      expect(find.text('4'), findsOneWidget, reason: 'black score chip');
      // Turn handed over locally: dots gone, input locked.
      expect(find.byKey(const Key('reversi-legal-26')), findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('opponent move animates once; confirm does not replay',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final engine = FakeEngine();
      var now = DateTime(2027, 1, 2);
      final audio = AudioManager.instance;
      audio.debugSetEngine(engine);
      audio.debugSetClock(() => now);
      audio.debugResetState();
      addTearDown(() {
        audio.debugResetState();
        audio.debugSetClock(DateTime.now);
      });

      // I am White (seat 1); Black's move arrives by broadcast.
      await tester.pumpWidget(app(reversiRoom(reversiState()), myId: '2'));
      await tester.pump();
      expect(engine.played, isEmpty, reason: 'no sound on first load');

      final board = initialBoard()
        ..[19] = 1
        ..[27] = 1;
      final after = reversiState(
        board: board,
        turn: 1,
        legalMoves: const [18, 20, 34],
        scores: const [4, 1],
        moveSeq: 1,
        lastMove: 19,
        flipped: const [27],
      );
      await tester.pumpWidget(app(reversiRoom(after), myId: '2'));
      await tester.pump();
      expect(engine.played, [AudioEvent.discPlace],
          reason: 'thock at animation start');

      now = now.add(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      expect(engine.played, [AudioEvent.discPlace, AudioEvent.discFlip],
          reason: 'flip tick synced to the stagger');

      now = now.add(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(audio.hasActiveAnimations, isFalse,
          reason: 'wave settled, queued win/turn sounds may release');

      // Server confirm / repeat broadcast of the same moveSeq: silent.
      await tester.pumpWidget(app(reversiRoom(after), myId: '2'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(engine.played, [AudioEvent.discPlace, AudioEvent.discFlip]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('score chips and board do not shift when turn/scores change',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(reversiRoom(reversiState())));
      await tester.pump();
      final chip0 = tester.getRect(find.byKey(const Key('reversi-score-0')));
      final chip1 = tester.getRect(find.byKey(const Key('reversi-score-1')));
      final cell0 = tester.getRect(find.byKey(const Key('reversi-cell-0')));

      final board = initialBoard()
        ..[19] = 1
        ..[27] = 1;
      await tester.pumpWidget(app(reversiRoom(reversiState(
        board: board,
        turn: 1,
        scores: const [4, 1],
        moveSeq: 1,
        lastMove: 19,
        flipped: const [27],
      ))));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();

      expect(tester.getRect(find.byKey(const Key('reversi-score-0'))), chip0);
      expect(tester.getRect(find.byKey(const Key('reversi-score-1'))), chip1);
      expect(tester.getRect(find.byKey(const Key('reversi-cell-0'))), cell0);
      expect(chip0.height, 46);
    });

    testWidgets('fits 390x844 without overflow in both themes', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final light in [false, true]) {
        await tester.pumpWidget(app(reversiRoom(reversiState()), light: light));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'light=$light');
        final boardCell =
            tester.getRect(find.byKey(const Key('reversi-cell-63')));
        expect(boardCell.bottom, lessThan(844));
        expect(boardCell.right, lessThanOrEqualTo(390));
        // Generous tap targets: whole cell, ~44px on a 390 phone.
        final cell = tester.getSize(find.byKey(const Key('reversi-cell-19')));
        expect(cell.width, greaterThan(40));
        expect(cell.height, greaterThan(40));
      }
    });

    test('tile painter and accent are reversi-specific', () {
      expect(gameTilePainter('reversi').runtimeType.toString(),
          contains('Reversi'));
      expect(gameTilePainter('reversi', light: true).runtimeType.toString(),
          contains('Reversi'));
      expect(gameAccent('reversi'), emerald);
    });
  });
}
