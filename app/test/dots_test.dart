import 'package:boardverse_app/audio/audio_manager.dart';
import 'package:boardverse_app/games/dots_renderer.dart';
import 'package:boardverse_app/games/game_tiles.dart';
import 'package:boardverse_app/games/optimistic.dart';
import 'package:boardverse_app/models.dart';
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

// Edge ids mirror the backend: h row * 4 + col, v 20 + row * 5 + col.
int h(int row, int col) => row * 4 + col;
int v(int row, int col) => 20 + row * 5 + col;

Map<String, dynamic> dotsState({
  int players = 2,
  List<int>? edges,
  List<int>? boxes,
  List<int>? scores,
  int turn = 0,
  int moveSeq = 0,
  int? lastEdge,
  List<int> lastCompleted = const [],
  bool extraTurn = false,
  bool finished = false,
  String? winner,
  List<String> winners = const [],
}) =>
    {
      'players': [for (var i = 1; i <= players; i++) '$i'],
      'turn': turn,
      'finished': finished,
      'winner': winner,
      'winners': winners,
      'lastEvent': '',
      'size': 4,
      'edges': edges ?? List.filled(40, -1),
      'boxes': boxes ?? List.filled(16, -1),
      'scores': scores ?? List.filled(players, 0),
      'lastEdge': lastEdge,
      'lastEdgeSeat': lastEdge == null ? null : turn,
      'lastCompleted': lastCompleted,
      'extraTurn': extraTurn,
      'moveSeq': moveSeq,
    };

Room dotsRoom(Map<String, dynamic> state, {int players = 2}) => Room.fromJson({
      'code': 'DOT123',
      'gameId': 'dots-and-boxes',
      'gameName': 'Dots and Boxes',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 4,
      'seats': [
        for (var i = 0; i < players; i++)
          {
            'id': '${i + 1}',
            'displayName': ['Aman', 'BoardBot', 'Priya', 'Rohan'][i],
            'bot': i > 0,
            'online': true,
            'avatarColor': '#B4FF39',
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
                dotsAndBoxesRenderer(context, room, myId, onMove ?? (_) {}),
          ),
        ),
      ),
    );

/// Point inside the board at dot-grid coordinates (x, y in 0..4),
/// using the renderer's inset geometry.
Offset boardPoint(WidgetTester tester, double x, double y) {
  final rect = tester.getRect(find.byKey(const Key('dots-board')));
  final inset = rect.width * 0.065;
  final cell = (rect.width - 2 * inset) / 4;
  return rect.topLeft + Offset(inset + x * cell, inset + y * cell);
}

/// The board painter (private type; public fields via dynamic) so
/// tests can assert selection/hover state exactly as painted.
dynamic dotsPainter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.descendant(
        of: find.byKey(const Key('dots-board')),
        matching: find.byType(CustomPaint)))
    .painter;

void usePhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('optimistic dots and boxes', () {
    test('claiming an edge passes the turn and pre-bumps seq', () {
      final state = dotsState();
      final next =
          applyOptimisticMove('dots-and-boxes', state, {'edge': h(0, 0)}, 0)!;
      expect((next['edges'] as List)[h(0, 0)], 0);
      expect(next['lastEdge'], h(0, 0));
      expect(next['lastCompleted'], isEmpty);
      expect(next['extraTurn'], isFalse);
      expect(next['turn'], 1);
      expect(next['moveSeq'], 1, reason: 'confirm must not replay the draw');
      // Confirmed state untouched for rollback.
      expect((state['edges'] as List)[h(0, 0)], -1);
      expect(state['moveSeq'], 0);
    });

    test('completing a box scores and keeps the turn', () {
      final edges = List.filled(40, -1);
      edges[h(0, 0)] = 0;
      edges[h(1, 0)] = 1;
      edges[v(0, 0)] = 0;
      final next = applyOptimisticMove(
          'dots-and-boxes', dotsState(edges: edges), {'edge': v(0, 1)}, 0)!;
      expect((next['boxes'] as List)[0], 0);
      expect(next['scores'], [1, 0]);
      expect(next['lastCompleted'], [0]);
      expect(next['extraTurn'], isTrue);
      expect(next['turn'], 0, reason: 'box claim: I go again');
    });

    test('one edge completes two boxes', () {
      final edges = List.filled(40, -1);
      for (final e in [h(0, 0), h(1, 0), v(0, 0), h(0, 1), h(1, 1), v(0, 2)]) {
        edges[e] = 1;
      }
      final next = applyOptimisticMove(
          'dots-and-boxes', dotsState(edges: edges), {'edge': v(0, 1)}, 0)!;
      expect(next['lastCompleted'], [0, 1]);
      expect(next['scores'], [2, 0]);
      expect(next['turn'], 0);
    });

    test('illegal edges return null', () {
      final edges = List.filled(40, -1)..[h(0, 0)] = 1;
      expect(
          applyOptimisticMove(
              'dots-and-boxes', dotsState(edges: edges), {'edge': h(0, 0)}, 0),
          isNull,
          reason: 'already claimed');
      expect(
          applyOptimisticMove('dots-and-boxes', dotsState(), {'edge': 40}, 0),
          isNull,
          reason: 'out of range');
    });

    test('predicts game end: joint winners and full-tie draw', () {
      // 4P: scores 6-5-4-0, seat 1 takes the last box -> 6-6-4-0 joint.
      final edges = List.filled(40, 0)..[v(3, 4)] = -1;
      final boxes = [
        ...List.filled(6, 0),
        ...List.filled(5, 1),
        ...List.filled(4, 2),
        -1,
      ];
      final joint = applyOptimisticMove(
          'dots-and-boxes',
          dotsState(
              players: 4,
              edges: edges,
              boxes: boxes,
              scores: [6, 5, 4, 0],
              turn: 1),
          {'edge': v(3, 4)},
          1)!;
      expect(joint['finished'], isTrue);
      expect(joint['scores'], [6, 6, 4, 0]);
      expect(joint['winners'], ['1', '2']);
      expect(joint['winner'], isNull);
      expect(joint['extraTurn'], isFalse);

      // 2P: 8-7, seat 1 takes the last box -> 8-8 draw.
      final drawBoxes = [...List.filled(8, 0), ...List.filled(7, 1), -1];
      final draw = applyOptimisticMove(
          'dots-and-boxes',
          dotsState(edges: edges, boxes: drawBoxes, scores: [8, 7], turn: 1),
          {'edge': v(3, 4)},
          1)!;
      expect(draw['finished'], isTrue);
      expect(draw['winners'], isEmpty);
      expect(draw['winner'], isNull);
    });
  });

  group('dots renderer', () {
    test('two-dot helpers: edge between, neighbours, dot and midpoint hit', () {
      const size = Size.square(354);
      final inset = size.width * 0.065;
      final cell = (size.width - 2 * inset) / 4;
      Offset at(double x, double y) =>
          Offset(inset + x * cell, inset + y * cell);
      final edges = List.filled(40, -1);
      // Dot ids are row * 5 + col: (0,0)=0, (1,0)=1, (0,1)=5, (2,2)=12.
      expect(dotsEdgeBetween(0, 1, edges), h(0, 0));
      expect(dotsEdgeBetween(1, 0, edges), h(0, 0), reason: 'either order');
      expect(dotsEdgeBetween(0, 5, edges), v(0, 0));
      expect(dotsEdgeBetween(0, 12, edges), isNull, reason: 'not adjacent');
      expect(dotsEdgeBetween(0, 6, edges), isNull, reason: 'diagonal');
      expect(dotsEdgeBetween(0, 0, edges), isNull, reason: 'same dot');
      expect(dotsValidNeighbours(0, edges), {1, 5});
      expect(dotsValidNeighbours(12, edges), {7, 11, 13, 17});
      edges[h(0, 0)] = 0;
      expect(dotsEdgeBetween(0, 1, edges), isNull, reason: 'already claimed');
      expect(dotsValidNeighbours(0, edges), {5},
          reason: 'claimed edge is not a glowing target');

      // Dot taps: nearest dot within ~0.44 cell wins; a midpoint or
      // box centre is NOT a dot tap.
      expect(dotsDotAt(at(0, 0), size), 0);
      expect(dotsDotAt(at(0.3, 0.25), size), 0, reason: 'fat-finger near dot');
      expect(dotsDotAt(at(0.5, 0), size), isNull, reason: 'midpoint, not dot');
      expect(dotsDotAt(at(0.5, 0.5), size), isNull, reason: 'box centre');
      expect(dotsDotAt(const Offset(-120, -120), size), isNull);

      // Midpoint shortcut: tight — on the line, middle fifth only.
      final open = List.filled(40, -1);
      expect(dotsMidpointEdge(at(0.5, 0), size, open), h(0, 0));
      expect(dotsMidpointEdge(at(1, 0.5), size, open), v(0, 1));
      expect(dotsMidpointEdge(at(0.5, 0.1), size, open), h(0, 0),
          reason: 'just off the line still counts');
      expect(dotsMidpointEdge(at(0.5, 0.22), size, open), isNull,
          reason: 'inside the box near the top side: the old bug');
      expect(dotsMidpointEdge(at(0.2, 0), size, open), isNull,
          reason: 'on the line but near a dot: that is a dot tap');
      expect(dotsMidpointEdge(at(0.5, 0.5), size, open), isNull);
      open[h(0, 0)] = 1;
      expect(dotsMidpointEdge(at(0.5, 0), size, open), isNull,
          reason: 'claimed edge midpoint does nothing');
    });

    testWidgets('tap dot A then neighbouring dot B draws exactly AB',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();
      expect(find.text('Your move — tap a dot'), findsOneWidget);

      // First tap only selects: nothing sent, neighbours glow.
      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      expect(sent, isEmpty, reason: 'a dot tap never draws by itself');
      expect(find.text('Tap a glowing dot ✨'), findsOneWidget);
      expect(dotsPainter(tester).selectedDot, 0);
      expect(dotsPainter(tester).neighbourDots, {1, 5});

      // Second tap on the neighbour draws exactly that edge.
      await tester.tapAt(boardPoint(tester, 1, 0));
      await tester.pump();
      expect(sent, [
        {'edge': h(0, 0)}
      ]);
      expect(dotsPainter(tester).selectedDot, isNull,
          reason: 'selection clears after drawing');

      // Vertical pair, chosen in reverse order, draws its exact edge.
      await tester.tapAt(boardPoint(tester, 1, 2));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 1, 1));
      await tester.pump();
      expect(sent.last, {'edge': v(1, 1)});
      expect(tester.takeException(), isNull);
    });

    testWidgets('tap A then non-adjacent dot draws nothing and reselects',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();

      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 2, 2));
      await tester.pump();
      expect(sent, isEmpty, reason: 'non-adjacent dots draw nothing');
      expect(dotsPainter(tester).selectedDot, 12,
          reason: 'the new dot is reselected instead');
      expect(dotsPainter(tester).neighbourDots, {7, 11, 13, 17});

      // The reselection is live: its neighbour draws that exact edge.
      await tester.tapAt(boardPoint(tester, 2, 3));
      await tester.pump();
      expect(sent, [
        {'edge': v(2, 2)}
      ]);
    });

    testWidgets('adjacent dot across a claimed edge draws nothing',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      final edges = List.filled(40, -1)..[h(0, 0)] = 1;
      await tester
          .pumpWidget(app(dotsRoom(dotsState(edges: edges)), onMove: sent.add));
      await tester.pump();

      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      expect(dotsPainter(tester).neighbourDots, {5},
          reason: 'only the unclaimed side glows');
      await tester.tapAt(boardPoint(tester, 1, 0));
      await tester.pump();
      expect(sent, isEmpty);
      expect(dotsPainter(tester).selectedDot, 1, reason: 'reselected');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tap A then A again cancels; tap elsewhere cancels',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();

      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      expect(sent, isEmpty);
      expect(dotsPainter(tester).selectedDot, isNull);
      expect(find.text('Your move — tap a dot'), findsOneWidget);
      // Proof it cancelled: tapping the old neighbour now only
      // selects it instead of drawing.
      await tester.tapAt(boardPoint(tester, 1, 0));
      await tester.pump();
      expect(sent, isEmpty);
      expect(dotsPainter(tester).selectedDot, 1);

      // Tap inside a box (the old random-line zone): cancel, no draw.
      await tester.tapAt(boardPoint(tester, 0.5, 0.5));
      await tester.pump();
      expect(sent, isEmpty);
      expect(dotsPainter(tester).selectedDot, isNull);

      // With no selection, box-interior taps still draw nothing.
      await tester.tapAt(boardPoint(tester, 0.5, 0.22));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 0.18, 0.5));
      await tester.pump();
      expect(sent, isEmpty, reason: 'no nearest-edge guessing, ever');
      expect(dotsPainter(tester).selectedDot, isNull);
    });

    testWidgets('midpoint shortcut draws that edge, tightly', (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();

      await tester.tapAt(boardPoint(tester, 0.5, 0));
      await tester.pump();
      expect(sent, [
        {'edge': h(0, 0)}
      ]);
      await tester.tapAt(boardPoint(tester, 1, 0.5));
      await tester.pump();
      expect(sent.last, {'edge': v(0, 1)});

      // Off the line / near a dot: no shortcut. Near-dot selects.
      await tester.tapAt(boardPoint(tester, 0.5, 0.22));
      await tester.pump();
      expect(sent.length, 2);
      await tester.tapAt(boardPoint(tester, 0.2, 0));
      await tester.pump();
      expect(sent.length, 2, reason: 'dot tap never triggers shortcut');
      expect(dotsPainter(tester).selectedDot, 0);

      // Midpoint of an edge touching the selection draws it…
      await tester.tapAt(boardPoint(tester, 0, 0.5));
      await tester.pump();
      expect(sent.last, {'edge': v(0, 0)});
      expect(dotsPainter(tester).selectedDot, isNull);

      // …but a far midpoint while selecting just cancels.
      await tester.tapAt(boardPoint(tester, 0, 2));
      await tester.pump();
      expect(dotsPainter(tester).selectedDot, 10);
      await tester.tapAt(boardPoint(tester, 2.5, 0));
      await tester.pump();
      expect(sent.length, 3, reason: 'no surprise line while choosing');
      expect(dotsPainter(tester).selectedDot, isNull);
    });

    testWidgets('selection highlights neighbours (semantics + painter)',
        (tester) async {
      usePhoneSize(tester);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(app(dotsRoom(dotsState())));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 2, 1));
      await tester.pump(); // first pulse tick establishes its epoch
      await tester.pump(const Duration(milliseconds: 350)); // mid-pulse
      expect(dotsPainter(tester).selectedDot, 7);
      expect(dotsPainter(tester).neighbourDots, {2, 6, 8, 12});
      expect(dotsPainter(tester).pulse, greaterThan(0));
      expect(find.bySemanticsLabel(RegExp('Dot selected')), findsOneWidget);
      expect(find.text('Tap a glowing dot ✨'), findsOneWidget);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('not my turn: dot, neighbour and midpoint taps do nothing',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      await tester
          .pumpWidget(app(dotsRoom(dotsState(turn: 1)), onMove: sent.add));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 1, 0));
      await tester.pump();
      await tester.tapAt(boardPoint(tester, 0.5, 0));
      await tester.pump();
      expect(sent, isEmpty);
      expect(dotsPainter(tester).selectedDot, isNull);
      expect(find.text('Tap a glowing dot ✨'), findsNothing);
    });

    testWidgets('selection clears on turn change, move and rollback',
        (tester) async {
      usePhoneSize(tester);
      final sent = <Map<String, dynamic>>[];
      Future<void> selectCorner() async {
        await tester.tapAt(boardPoint(tester, 0, 0));
        await tester.pump();
        expect(dotsPainter(tester).selectedDot, 0);
      }

      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();
      await selectCorner();
      // Turn passes without a moveSeq bump.
      await tester
          .pumpWidget(app(dotsRoom(dotsState(turn: 1)), onMove: sent.add));
      await tester.pump();
      expect(dotsPainter(tester).selectedDot, isNull);
      // Turn comes back: no zombie selection.
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();
      expect(dotsPainter(tester).selectedDot, isNull);

      // A move lands and the turn stays mine (extra turn): cleared.
      await selectCorner();
      final afterEdges = List.filled(40, -1)..[h(3, 3)] = 1;
      await tester.pumpWidget(app(
          dotsRoom(dotsState(edges: afterEdges, moveSeq: 1, lastEdge: h(3, 3))),
          onMove: sent.add));
      await tester.pump();
      expect(dotsPainter(tester).selectedDot, isNull);
      await tester.pump(const Duration(milliseconds: 400));

      // Optimistic rollback (moveSeq goes backwards): cleared.
      await selectCorner();
      await tester.pumpWidget(app(dotsRoom(dotsState()), onMove: sent.add));
      await tester.pump();
      expect(dotsPainter(tester).selectedDot, isNull);
      expect(sent, isEmpty);
    });

    testWidgets('hover preview reflects selection state', (tester) async {
      usePhoneSize(tester);
      await tester.pumpWidget(app(dotsRoom(dotsState())));
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: boardPoint(tester, 0.5, 0.5));
      await tester.pump();
      expect(dotsPainter(tester).hoverEdge, isNull,
          reason: 'box interior previews nothing');
      await mouse.moveTo(boardPoint(tester, 0.5, 0));
      await tester.pump();
      expect(dotsPainter(tester).hoverEdge, h(0, 0),
          reason: 'midpoint hover previews the shortcut edge');
      await mouse.moveTo(boardPoint(tester, 0, 0));
      await tester.pump();
      expect(dotsPainter(tester).hoverEdge, isNull);
      expect(dotsPainter(tester).hoverDot, 0,
          reason: 'selectable dot rings on hover');

      // With a selection, hovering a glowing neighbour previews
      // exactly that edge; hovering elsewhere previews nothing.
      await tester.tapAt(boardPoint(tester, 0, 0));
      await tester.pump();
      await mouse.moveTo(boardPoint(tester, 0, 1));
      await tester.pump();
      expect(dotsPainter(tester).hoverEdge, v(0, 0));
      await mouse.moveTo(boardPoint(tester, 2.5, 0));
      await tester.pump();
      expect(dotsPainter(tester).hoverEdge, isNull,
          reason: 'far midpoint does not preview while selecting');
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('optimistic box claim fills, scores and goes again',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? sent;
      final edges = List.filled(40, -1);
      edges[h(0, 0)] = 0;
      edges[h(1, 0)] = 1;
      edges[v(0, 0)] = 0;
      final state = dotsState(edges: edges);
      await tester.pumpWidget(app(dotsRoom(state), onMove: (m) => sent = m));
      await tester.pump();

      // Connect the two dots of box 0's missing right side.
      await tester.tapAt(boardPoint(tester, 1, 0));
      await tester.pump();
      expect(sent, isNull, reason: 'first dot only selects');
      await tester.tapAt(boardPoint(tester, 1, 1));
      await tester.pump();
      expect(sent, {'edge': v(0, 1)});

      // AppState renders the optimistic state in the same frame.
      final optimistic =
          applyOptimisticMove('dots-and-boxes', state, {'edge': v(0, 1)}, 0)!;
      await tester.pumpWidget(app(dotsRoom(optimistic)));
      await tester.pump(const Duration(milliseconds: 200)); // mid-pop
      expect(find.text('1'), findsOneWidget, reason: 'my score chip');
      expect(find.text('Box! Go again 🔁'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('opponent draw animates once with synced audio',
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

      // I am seat 1; seat 0 completes box 0 and goes again.
      final edges = List.filled(40, -1);
      edges[h(0, 0)] = 0;
      edges[h(1, 0)] = 1;
      edges[v(0, 0)] = 0;
      await tester
          .pumpWidget(app(dotsRoom(dotsState(edges: edges)), myId: '2'));
      await tester.pump();
      expect(engine.played, isEmpty, reason: 'no sound on first load');

      final afterEdges = [...edges]..[v(0, 1)] = 0;
      final boxes = List.filled(16, -1)..[0] = 0;
      final after = dotsState(
        edges: afterEdges,
        boxes: boxes,
        scores: [1, 0],
        turn: 0,
        moveSeq: 1,
        lastEdge: v(0, 1),
        lastCompleted: [0],
        extraTurn: true,
      );
      await tester.pumpWidget(app(dotsRoom(after), myId: '2'));
      await tester.pump();
      expect(engine.played, [AudioEvent.lineDraw],
          reason: 'scratch at draw start');
      expect(find.text('Aman goes again 🔁'), findsOneWidget);

      now = now.add(const Duration(milliseconds: 170));
      await tester.pump(const Duration(milliseconds: 170));
      expect(engine.played, [AudioEvent.lineDraw, AudioEvent.boxClaim],
          reason: 'chime synced to the fill pop');

      now = now.add(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(engine.played,
          [AudioEvent.lineDraw, AudioEvent.boxClaim, AudioEvent.extraTurn],
          reason: 'extra-turn ding queued after the animation');
      expect(audio.hasActiveAnimations, isFalse);

      // Server confirm / repeat broadcast of the same moveSeq: silent.
      await tester.pumpWidget(app(dotsRoom(after), myId: '2'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(engine.played.length, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets('score chips and board do not shift (4P)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(dotsRoom(dotsState(players: 4), players: 4)));
      await tester.pump();
      final chips = [
        for (var seat = 0; seat < 4; seat++)
          tester.getRect(find.byKey(Key('dots-score-$seat')))
      ];
      final board = tester.getRect(find.byKey(const Key('dots-board')));
      for (final chip in chips) {
        expect(chip.height, 46);
        expect(chip.width, chips.first.width);
      }

      await tester.pumpWidget(app(dotsRoom(
          dotsState(players: 4, scores: [3, 12, 1, 0], turn: 2),
          players: 4)));
      await tester.pump();
      for (var seat = 0; seat < 4; seat++) {
        expect(
            tester.getRect(find.byKey(Key('dots-score-$seat'))), chips[seat]);
      }
      expect(tester.getRect(find.byKey(const Key('dots-board'))), board);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('fits 390x844 without overflow in both themes (2P and 4P)',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final light in [false, true]) {
        for (final players in [2, 4]) {
          await tester.pumpWidget(app(
              dotsRoom(dotsState(players: players), players: players),
              light: light));
          await tester.pump();
          expect(tester.takeException(), isNull,
              reason: 'light=$light players=$players');
          final board = tester.getRect(find.byKey(const Key('dots-board')));
          expect(board.bottom, lessThan(844));
          expect(board.right, lessThanOrEqualTo(390));
          // Generous dot targets: ~0.44-cell radius is far above
          // the 44px guideline as a diameter.
          expect(board.width / 4, greaterThan(70));
          expect(board.width / 4 * 0.44 * 2, greaterThan(44));
        }
      }
    });

    test('tile painter, accent and audio recipes are dots-specific', () {
      expect(gameTilePainter('dots-and-boxes').runtimeType.toString(),
          contains('Dots'));
      expect(
          gameTilePainter('dots-and-boxes', light: true).runtimeType.toString(),
          contains('Dots'));
      expect(gameAccent('dots-and-boxes'), orange);
      for (final event in [
        AudioEvent.lineDraw,
        AudioEvent.boxClaim,
        AudioEvent.extraTurn
      ]) {
        expect(soundRecipes[event]!.durationMs, greaterThan(0));
      }
    });
  });
}
