import 'package:boardverse_app/games/optimistic.dart';
import 'package:boardverse_app/games/uno_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> card(String id, String color, String type, int value) =>
    {'id': id, 'color': color, 'type': type, 'value': value};

Room roomWith(Map<String, dynamic> state, {int players = 3}) {
  final seats = [
    {
      'id': '1',
      'displayName': 'Aman',
      'bot': false,
      'online': true,
      'avatarColor': '#B4FF39'
    },
    {
      'id': '2',
      'displayName': 'Priya',
      'bot': false,
      'online': true,
      'avatarColor': '#FFD23F'
    },
    {
      'id': 'bot-uno-0',
      'displayName': 'BoardBot 🤖',
      'bot': true,
      'online': true,
      'avatarColor': '#9AA58A'
    },
    {
      'id': '3',
      'displayName': 'Rohan',
      'bot': false,
      'online': true,
      'avatarColor': '#4DC9FF'
    },
  ];
  return Room.fromJson({
    'code': 'UNO123',
    'gameId': 'uno',
    'gameName': 'Uno',
    'hostId': '1',
    'status': 'PLAYING',
    'minPlayers': 2,
    'maxPlayers': 4,
    'seats': seats.take(players).toList(),
    'state': state,
  });
}

Map<String, dynamic> baseState({int turn = 0, int players = 3}) {
  final ids = ['1', '2', 'bot-uno-0', '3'].take(players).toList();
  return {
    'players': ids,
    'turn': turn,
    'finished': false,
    'winner': null,
    'lastEvent': 'Played red 5',
    'activeColor': 'red',
    'direction': 1,
    'moveSeq': 3,
    'lastPlayed': null,
    'lastDraw': null,
    'finalScore': null,
    'handCounts': {for (final id in ids) id: id == '2' ? 1 : 7},
    'unoPlayerIds': ['2'],
    'discardTop': card('t', 'red', 'number', 5),
    'discardCount': 4,
    'drawCount': 80,
    'myHand': [
      card('a', 'red', 'number', 3),
      card('b', 'blue', 'number', 9),
      card('c', 'wild', 'wild', -1),
      card('d', 'green', 'number', 5),
    ],
    'awaitingDrawDecision': false,
    'myDrawnCardId': null,
    'playableCardIds': ['a', 'c', 'd'],
  };
}

Future<void> pump(WidgetTester tester, Room room,
    void Function(Map<String, dynamic>) sendMove,
    {bool light = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: boardverseTheme(light: light),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Builder(
            builder: (context) => unoRenderer(context, room, '1', sendMove),
          ),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

/// Plain count number near a player's avatar (UNO! pill text at 1).
String countOf(WidgetTester tester, String playerId) {
  final finder = find.byKey(ValueKey('uno-count-$playerId'));
  final widget = tester.widget(finder);
  if (widget is Text) return widget.data!;
  return tester
      .widget<Text>(find.descendant(of: finder, matching: find.byType(Text)))
      .data!;
}

void main() {
  testWidgets('table: opponents, counts, UNO badge, piles, hand fan',
      (tester) async {
    await pump(tester, roomWith(baseState()), (_) {});
    expect(find.text('Priya'), findsOneWidget);
    expect(find.text('BoardBot 🤖'), findsOneWidget);
    expect(find.text('UNO!'), findsOneWidget); // Priya at 1 card
    expect(countOf(tester, 'bot-uno-0'), '7'); // plain count number
    expect(countOf(tester, '1'), '7');
    expect(find.byKey(const ValueKey('uno-draw-pile')), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-discard-top')), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-active-color')), findsNothing);
    expect(find.byKey(const ValueKey('uno-direction-1')), findsOneWidget);
    expect(find.text('Your turn'), findsOneWidget);
    for (final id in ['a', 'b', 'c', 'd']) {
      expect(find.byKey(ValueKey('uno-card-$id')), findsOneWidget);
    }
    // No desk boundary/blob: piles sit in open space (plain SizedBox).
    expect(
        tester.widget(find.byKey(const ValueKey('uno-desk'))), isA<SizedBox>());
    // Side seat: compact identity inside the edge, backs below it
    // along the edge; my hand -> identity row underneath.
    expect(
        tester.getRect(find.text('Priya')).bottom,
        lessThanOrEqualTo(tester
            .getRect(find.byKey(const ValueKey('uno-opponent-backs-2')))
            .top));
    expect(
        tester.getRect(find.byKey(const ValueKey('uno-card-b'))).bottom,
        lessThan(
            tester.getRect(find.byKey(const ValueKey('uno-my-identity'))).top +
                1));
    expect(find.text('Aman'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playable cards lift, non-playable dim, tap plays',
      (tester) async {
    Map<String, dynamic>? sent;
    await pump(tester, roomWith(baseState()), (m) => sent = m);
    await tester.pump(const Duration(milliseconds: 300)); // lift settles
    // Playable red 3 sits higher than dimmed blue 9.
    final playableY = tester
        .getTopLeft(find.descendant(
            of: find.byKey(const ValueKey('uno-card-a')),
            matching: find.byType(UnoCardFace)))
        .dy;
    final dimmedY = tester
        .getTopLeft(find.descendant(
            of: find.byKey(const ValueKey('uno-card-b')),
            matching: find.byType(UnoCardFace)))
        .dy;
    expect(playableY, lessThan(dimmedY));
    // Tapping non-playable does nothing.
    await tester.tap(find.byKey(const ValueKey('uno-card-b')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, isNull);
    // Tapping playable plays it in one tap.
    await tester.tap(find.byKey(const ValueKey('uno-card-a')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, {'action': 'play', 'cardId': 'a'});
  });

  testWidgets('wild opens colour picker and sends chosen colour',
      (tester) async {
    Map<String, dynamic>? sent;
    await pump(tester, roomWith(baseState()), (m) => sent = m);
    await tester.tap(find.byKey(const ValueKey('uno-card-c')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pick a colour'), findsOneWidget);
    expect(sent, isNull);
    await tester.tap(find.byKey(const ValueKey('uno-color-green')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, {'action': 'play', 'cardId': 'c', 'chosenColor': 'green'});
  });

  testWidgets('draw pile tap draws; awaiting decision shows Pass',
      (tester) async {
    Map<String, dynamic>? sent;
    final s = baseState()
      ..['playableCardIds'] = <String>[]
      ..['myHand'] = [card('b', 'blue', 'number', 9)];
    await pump(tester, roomWith(s), (m) => sent = m);
    expect(find.text('No match — draw!'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('uno-draw-pile')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, {'action': 'draw'});

    final s2 = baseState()
      ..['awaitingDrawDecision'] = true
      ..['myDrawnCardId'] = 'a'
      ..['playableCardIds'] = ['a'];
    sent = null;
    await pump(tester, roomWith(s2), (m) => sent = m);
    expect(find.text('Play it or pass'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('uno-pass')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, {'action': 'pass'});
  });

  testWidgets('opponent turn: status names them, cards not tappable',
      (tester) async {
    Map<String, dynamic>? sent;
    final s = baseState(turn: 1)..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(s), (m) => sent = m);
    expect(find.text('Priya…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('uno-card-a')));
    await tester.tap(find.byKey(const ValueKey('uno-draw-pile')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent, isNull);
  });

  testWidgets('2P and 4P layouts render without overflow, light theme too',
      (tester) async {
    await pump(tester, roomWith(baseState(players: 2), players: 2), (_) {});
    expect(find.text('Priya'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pump(tester, roomWith(baseState(players: 4), players: 4), (_) {},
        light: true);
    expect(find.text('Rohan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('many cards: hand scrolls horizontally', (tester) async {
    final s = baseState()
      ..['myHand'] = [
        for (var i = 0; i < 16; i++)
          card('h$i', ['red', 'yellow', 'green', 'blue'][i % 4], 'number',
              i % 10)
      ]
      ..['playableCardIds'] = ['h0', 'h4', 'h8', 'h12'];
    await pump(tester, roomWith(s), (_) {});
    expect(find.byKey(const ValueKey('uno-card-h15')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'optimistic play: card leaves hand + flight starts on tap, '
      'confirm does not replay', (tester) async {
    late Room room;
    room = roomWith(baseState());
    await pump(tester, room, (m) {
      // Mirror AppState: optimistic state applied synchronously on tap.
      final next = applyOptimisticMove('uno', room.state!, m, 0)!;
      room = room.copyWithState(next);
    });
    await tester.tap(find.byKey(const ValueKey('uno-card-a')));
    // Rebuild with optimistic state (what AppState notifyListeners does).
    await pump(tester, room, (_) {});
    expect(find.byKey(const ValueKey('uno-card-a')), findsNothing,
        reason: 'card gone from hand before any server reply');
    // Flight overlay present; PREVIOUS discard (red 5, id t) stays
    // visible underneath instead of vanishing.
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(UnoCardFace), findsWidgets);
    final shownDuring = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-discard-top')),
        matching: find.byType(UnoCardFace)));
    expect(shownDuring.card.id, 't');
    // Server confirms with same moveSeq: flight finishes, no replay.
    final confirmed = Map<String, dynamic>.from(room.state!)
      ..remove('optimistic');
    await pump(tester, room.copyWithState(confirmed), (_) {});
    await tester.pump(const Duration(milliseconds: 800));
    final settled = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-discard-top')),
        matching: find.byType(UnoCardFace)));
    expect(settled.card.id, 'a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('rollback: rejected optimistic play returns card to hand',
      (tester) async {
    final original = roomWith(baseState());
    final optimistic = applyOptimisticMove(
        'uno', original.state!, {'action': 'play', 'cardId': 'a'}, 0)!;
    await pump(tester, original.copyWithState(optimistic), (_) {});
    await tester.pump(const Duration(milliseconds: 150));
    // ERROR: AppState restores confirmed state (moveSeq goes back).
    await pump(tester, original, (_) {});
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('uno-card-a')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'optimistic draw: back flies instantly, drawn card reveals '
      'after landing', (tester) async {
    final s = baseState()
      ..['playableCardIds'] = <String>[]
      ..['myHand'] = [card('b', 'blue', 'number', 9)];
    var room = roomWith(s);
    await pump(tester, room, (m) {
      room = room.copyWithState(applyOptimisticMove('uno', room.state!, m, 0)!);
    });
    await tester.tap(find.byKey(const ValueKey('uno-draw-pile')));
    await pump(tester, room, (_) {});
    expect(find.text('Drawing…'), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-card-z')), findsNothing);
    // Server reply mid-flight: drawn red 7, playable, play-or-pass.
    final confirmed = Map<String, dynamic>.from(room.state!)
      ..remove('optimistic')
      ..remove('optimisticDraw')
      ..['myHand'] = [
        card('b', 'blue', 'number', 9),
        card('z', 'red', 'number', 7)
      ]
      ..['awaitingDrawDecision'] = true
      ..['myDrawnCardId'] = 'z'
      ..['playableCardIds'] = ['z'];
    await pump(tester, room.copyWithState(confirmed), (_) {});
    await tester.pump(const Duration(milliseconds: 900)); // flight lands
    expect(find.byKey(const ValueKey('uno-card-z')), findsOneWidget);
    expect(find.text('Play it or pass'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500)); // reveal flips
    expect(tester.takeException(), isNull);
  });

  testWidgets('layout stability: desk/hand rects identical across turns',
      (tester) async {
    Rect deskRect() => tester.getRect(find.byKey(const ValueKey('uno-desk')));
    Rect discardRect() =>
        tester.getRect(find.byKey(const ValueKey('uno-discard-top')));
    await pump(tester, roomWith(baseState()), (_) {}); // my turn, ring on me
    await tester.pump(const Duration(milliseconds: 300));
    final deskMine = deskRect();
    final discardMine = discardRect();
    final opp = baseState(turn: 1)..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(opp), (_) {}); // ring on Priya
    await tester.pump(const Duration(milliseconds: 300));
    expect(deskRect(), deskMine);
    expect(discardRect(), discardMine);
    // Awaiting-decision (Pass appears) must not shift desk either.
    final awaiting = baseState()
      ..['awaitingDrawDecision'] = true
      ..['myDrawnCardId'] = 'a'
      ..['playableCardIds'] = ['a'];
    await pump(tester, roomWith(awaiting), (_) {});
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('uno-pass')), findsOneWidget);
    expect(deskRect(), deskMine);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opponent play: previous discard visible during flight',
      (tester) async {
    await pump(tester, roomWith(baseState(turn: 1)), (_) {});
    final next = baseState(turn: 0)
      ..['moveSeq'] = 4
      ..['discardTop'] = card('p', 'red', 'number', 7)
      ..['lastPlayed'] = {
        'seq': 4,
        'playerId': '2',
        'card': card('p', 'red', 'number', 7),
      };
    await pump(tester, roomWith(next), (_) {});
    await tester.pump(const Duration(milliseconds: 200));
    final shown = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-discard-top')),
        matching: find.byType(UnoCardFace)));
    expect(shown.card.id, 't');
    await tester.pump(const Duration(milliseconds: 800));
    final settled = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-discard-top')),
        matching: find.byType(UnoCardFace)));
    expect(settled.card.id, 'p');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'opponent +2 on me: staggered flights, cards hidden, '
      'count increments per landing', (tester) async {
    final start = baseState(turn: 1)
      ..['playableCardIds'] = <String>[]
      ..['handCounts'] = {'1': 4, '2': 5, 'bot-uno-0': 7}
      ..['unoPlayerIds'] = <String>[];
    await pump(tester, roomWith(start), (_) {});
    expect(countOf(tester, '1'), '4'); // my count
    final next = baseState(turn: 1) // Priya +2s me, bot's turn next
      ..['moveSeq'] = 4
      ..['discardTop'] = card('p', 'red', 'draw2', -1)
      ..['lastPlayed'] = {
        'seq': 4,
        'playerId': '2',
        'card': card('p', 'red', 'draw2', -1),
      }
      ..['lastDraw'] = {'seq': 4, 'playerId': '1', 'count': 2}
      ..['handCounts'] = {'1': 6, '2': 4, 'bot-uno-0': 7}
      ..['unoPlayerIds'] = <String>[]
      ..['myHand'] = [
        card('a', 'red', 'number', 3),
        card('b', 'blue', 'number', 9),
        card('c', 'wild', 'wild', -1),
        card('d', 'green', 'number', 5),
        card('e', 'yellow', 'number', 2),
        card('f', 'blue', 'number', 4),
      ]
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next), (_) {});
    // Throw airborne; penalty cards not yet, count hasn't jumped,
    // new cards in hand but invisible.
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('uno-flight-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-flight-1')), findsNothing);
    expect(countOf(tester, '2'), '4');
    expect(countOf(tester, '1'), '4'); // not yet incremented
    // First penalty flight starts staggered after the throw.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('uno-flight-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-flight-2')), findsNothing);
    // First lands (~1150ms): count 5, second still flying.
    await tester.pump(const Duration(milliseconds: 600));
    expect(countOf(tester, '1'), '5');
    expect(find.byKey(const ValueKey('uno-flight-2')), findsOneWidget);
    // Second lands: count 6, sequence done.
    await tester.pump(const Duration(milliseconds: 600));
    expect(countOf(tester, '1'), '6');
    expect(find.byKey(const ValueKey('uno-flight-2')), findsNothing);
    await tester.pump(const Duration(milliseconds: 500)); // reveals flip
    expect(tester.takeException(), isNull);
  });

  testWidgets('opponent +4 on another opponent: count increments x4',
      (tester) async {
    final start = baseState(turn: 1, players: 4)
      ..['playableCardIds'] = <String>[]
      ..['handCounts'] = {'1': 4, '2': 5, 'bot-uno-0': 3, '3': 7}
      ..['unoPlayerIds'] = <String>[];
    await pump(tester, roomWith(start, players: 4), (_) {});
    final next = baseState(turn: 3, players: 4)
      ..['moveSeq'] = 4
      ..['activeColor'] = 'green'
      ..['discardTop'] = card('p', 'wild', 'wild4', -1)
      ..['lastPlayed'] = {
        'seq': 4,
        'playerId': '2',
        'card': card('p', 'wild', 'wild4', -1),
      }
      ..['lastDraw'] = {'seq': 4, 'playerId': 'bot-uno-0', 'count': 4}
      ..['handCounts'] = {'1': 4, '2': 4, 'bot-uno-0': 7, '3': 7}
      ..['unoPlayerIds'] = <String>[]
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next, players: 4), (_) {});
    await tester.pump(const Duration(milliseconds: 200));
    expect(countOf(tester, 'bot-uno-0'), '3'); // not yet 7
    // Landings at ~1150/1450/1750/2050ms.
    await tester.pump(const Duration(milliseconds: 1100));
    expect(countOf(tester, 'bot-uno-0'), '4');
    await tester.pump(const Duration(milliseconds: 1000));
    expect(countOf(tester, 'bot-uno-0'), '7');
    expect(find.byKey(const ValueKey('uno-flight-4')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'own optimistic +2: victim count increments, '
      'confirm does not replay', (tester) async {
    final s = baseState()
      ..['handCounts'] = {'1': 4, '2': 5, 'bot-uno-0': 7}
      ..['unoPlayerIds'] = <String>[]
      ..['myHand'] = [
        card('a', 'red', 'number', 3),
        card('x', 'red', 'draw2', -1),
        card('b', 'blue', 'number', 9),
      ]
      ..['playableCardIds'] = ['a', 'x'];
    var room = roomWith(s);
    await pump(tester, room, (m) {
      room = room.copyWithState(applyOptimisticMove('uno', room.state!, m, 0)!);
    });
    await tester.tap(find.byKey(const ValueKey('uno-card-x')));
    await pump(tester, room, (_) {});
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('uno-flight-0')), findsOneWidget);
    expect(countOf(tester, '2'), '5'); // Priya not yet +2
    await tester.pump(const Duration(milliseconds: 1100));
    expect(countOf(tester, '2'), '6'); // first landed
    // Server confirms same moveSeq mid-sequence: no restart.
    final confirmed = Map<String, dynamic>.from(room.state!)
      ..remove('optimistic');
    await pump(tester, room.copyWithState(confirmed), (_) {});
    await tester.pump(const Duration(milliseconds: 700));
    expect(countOf(tester, '2'), '7');
    expect(find.byKey(const ValueKey('uno-flight-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('3P seats: Player 2 left, Player 3 right, piles centred',
      (tester) async {
    await pump(tester, roomWith(baseState()), (_) {});
    final left = tester.getRect(find.byKey(const ValueKey('uno-seat-left')));
    final right = tester.getRect(find.byKey(const ValueKey('uno-seat-right')));
    final desk = tester.getRect(find.byKey(const ValueKey('uno-desk')));
    final discard =
        tester.getRect(find.byKey(const ValueKey('uno-discard-top')));
    expect(find.byKey(const ValueKey('uno-seat-top')), findsNothing);
    expect(
        tester.getRect(find.text('Priya')).center.dx, lessThan(desk.center.dx));
    expect(tester.getRect(find.text('BoardBot 🤖')).center.dx,
        greaterThan(desk.center.dx));
    expect(left.center.dx, lessThan(discard.center.dx));
    expect(right.center.dx, greaterThan(discard.center.dx));
    expect((left.center.dy - desk.center.dy).abs(), lessThan(45));
    expect((right.center.dy - desk.center.dy).abs(), lessThan(45));
    expect(
        tester.getRect(find.text('Priya')).bottom,
        lessThanOrEqualTo(tester
            .getRect(find.byKey(const ValueKey('uno-opponent-backs-2')))
            .top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('4P seats cyclic: Player 2 left, Player 3 top, Player 4 right',
      (tester) async {
    await pump(tester, roomWith(baseState(players: 4), players: 4), (_) {});
    final top = tester.getRect(find.byKey(const ValueKey('uno-seat-top')));
    final left = tester.getRect(find.byKey(const ValueKey('uno-seat-left')));
    final right = tester.getRect(find.byKey(const ValueKey('uno-seat-right')));
    final desk = tester.getRect(find.byKey(const ValueKey('uno-desk')));
    // Priya = Player 2 (next after me) on the left.
    expect(
        tester.getRect(find.text('Priya')).center.dx, lessThan(desk.center.dx));
    expect(left.center.dx, lessThan(desk.center.dx));
    // BoardBot = Player 3 on top, centred.
    expect(tester.getRect(find.text('BoardBot 🤖')).center.dy,
        lessThan(desk.center.dy));
    expect((top.center.dx - desk.center.dx).abs(), lessThan(30));
    // Rohan = Player 4 on the right.
    expect(tester.getRect(find.text('Rohan')).center.dx,
        greaterThan(desk.center.dx));
    expect(left.center.dx, lessThan(desk.center.dx));
    expect(right.center.dx, greaterThan(desk.center.dx));
    expect((left.center.dy - desk.center.dy).abs(), lessThan(45));
    expect((right.center.dy - desk.center.dy).abs(), lessThan(45));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'layout v2: edge-cropped top seat, big piles upper-centre, '
      'log + hand + identity low', (tester) async {
    await pump(tester, roomWith(baseState(players: 2), players: 2), (_) {});
    final seat = tester.getRect(find.byKey(const ValueKey('uno-seat-top')));
    final desk = tester.getRect(find.byKey(const ValueKey('uno-desk')));
    final discard =
        tester.getRect(find.byKey(const ValueKey('uno-discard-top')));
    final draw = tester.getRect(find.byKey(const ValueKey('uno-draw-pile')));
    final log = tester.getRect(find.byKey(const ValueKey('uno-action-log')));
    final identity =
        tester.getRect(find.byKey(const ValueKey('uno-my-identity')));
    expect(seat.top, lessThan(24), reason: 'opponent hugs the top edge');
    expect(discard.width, greaterThan(draw.width * 1.15),
        reason: 'discard noticeably larger than draw pile');
    expect(desk.center.dy, lessThan(identity.bottom / 2),
        reason: 'piles upper-centre, not concentrated mid-screen');
    expect(log.top, greaterThanOrEqualTo(desk.bottom));
    expect(identity.top - log.bottom, greaterThan(40),
        reason: 'breathing room between log and hand');
    // Table height in this harness: 844 - 210 chrome allowance;
    // identity + pill slot sit at the very bottom.
    expect(identity.bottom, greaterThan(590));
    expect(find.byKey(const ValueKey('uno-your-turn-pill')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unplayable cards readable: opacity 0.82, muted face',
      (tester) async {
    await pump(tester, roomWith(baseState()), (_) {});
    // Blue 9 is unplayable on red 5; red 3 is playable.
    final dimOpacity = tester
        .widgetList<Opacity>(find.descendant(
            of: find.byKey(const ValueKey('uno-card-b')),
            matching: find.byType(Opacity)))
        .first;
    expect(dimOpacity.opacity, 0.82);
    final dimFace = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-card-b')),
        matching: find.byType(UnoCardFace)));
    expect(dimFace.muted, isTrue);
    final playOpacity = tester
        .widgetList<Opacity>(find.descendant(
            of: find.byKey(const ValueKey('uno-card-a')),
            matching: find.byType(Opacity)))
        .first;
    expect(playOpacity.opacity, 1);
    final playFace = tester.widget<UnoCardFace>(find.descendant(
        of: find.byKey(const ValueKey('uno-card-a')),
        matching: find.byType(UnoCardFace)));
    expect(playFace.muted, isFalse);
  });

  testWidgets('flight from left seat starts at that seat', (tester) async {
    await pump(tester, roomWith(baseState(turn: 1)), (_) {});
    final backs =
        tester.getRect(find.byKey(const ValueKey('uno-opponent-backs-2')));
    final next = baseState(turn: 2)
      ..['moveSeq'] = 4
      ..['discardTop'] = card('p', 'red', 'number', 7)
      ..['lastPlayed'] = {
        'seq': 4,
        'playerId': '2',
        'card': card('p', 'red', 'number', 7),
      }
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next), (_) {});
    await tester.pump(const Duration(milliseconds: 60));
    final flight = tester.getRect(find.byKey(const ValueKey('uno-flight-0')));
    final discard =
        tester.getRect(find.byKey(const ValueKey('uno-discard-top')));
    expect(flight.center.dx, lessThan(discard.center.dx - 40));
    expect((flight.center.dx - backs.center.dx).abs(), lessThan(60));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byKey(const ValueKey('uno-flight-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edge seats: backs cropped by screen edge, identity inside',
      (tester) async {
    await pump(tester, roomWith(baseState()), (_) {}); // 3P L/R
    final leftBacks =
        tester.getRect(find.byKey(const ValueKey('uno-opponent-backs-2')));
    final rightBacks = tester
        .getRect(find.byKey(const ValueKey('uno-opponent-backs-bot-uno-0')));
    // Harness pads 8px; seats are offset -18 so backs crop off-screen.
    expect(leftBacks.left, lessThan(0));
    expect(rightBacks.right, greaterThan(390));
    // Names stay fully on-screen.
    expect(tester.getRect(find.text('Priya')).left, greaterThanOrEqualTo(0));
    expect(
        tester.getRect(find.text('BoardBot 🤖')).right, lessThanOrEqualTo(390));
    expect(countOf(tester, '2'), 'UNO!'); // Priya at 1
    expect(tester.takeException(), isNull);
  });

  testWidgets('direction arrows flip on Reverse', (tester) async {
    double arrowScaleX(String key) {
      final transform = tester.widget<Transform>(find
          .ancestor(
              of: find.byKey(ValueKey(key)), matching: find.byType(Transform))
          .first);
      return transform.transform.entry(0, 0);
    }

    await pump(tester, roomWith(baseState()), (_) {});
    expect(find.byKey(const ValueKey('uno-direction-1')), findsOneWidget);
    // Direction +1 = clockwise: bottom arrow points left, toward
    // Player 2 in the left seat (unmirrored painter).
    expect(arrowScaleX('uno-direction-1'), greaterThan(0));
    final reversed = baseState()..['direction'] = -1;
    await pump(tester, roomWith(reversed), (_) {});
    await tester.pump(const Duration(milliseconds: 400)); // flip settles
    expect(find.byKey(const ValueKey('uno-direction--1')), findsOneWidget);
    expect(find.byKey(const ValueKey('uno-direction-1')), findsNothing);
    expect(arrowScaleX('uno-direction--1'), lessThan(0),
        reason: 'mirrored: flow now runs the other way around');
    expect(tester.takeException(), isNull);
  });

  testWidgets('action log: lines from transitions, capped at 3, fading',
      (tester) async {
    String logText(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).textSpan!.toPlainText();
    await pump(tester, roomWith(baseState(turn: 1)), (_) {});
    expect(find.byKey(const ValueKey('uno-action-log')), findsOneWidget);
    // Priya plays Red 7.
    var next = baseState(turn: 2)
      ..['moveSeq'] = 4
      ..['discardTop'] = card('p', 'red', 'number', 7)
      ..['lastPlayed'] = {
        'seq': 4,
        'playerId': '2',
        'card': card('p', 'red', 'number', 7),
      }
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next), (_) {});
    expect(logText('uno-log-4-played'), 'Priya played Red 7');
    // Bot draws a card.
    next = baseState(turn: 0)
      ..['moveSeq'] = 5
      ..['lastPlayed'] = null
      ..['lastDraw'] = {'seq': 5, 'playerId': 'bot-uno-0', 'count': 1};
    await pump(tester, roomWith(next), (_) {});
    expect(logText('uno-log-5-drew'), 'BoardBot 🤖 drew a card');
    // I play Green 5 (optimistic-style transition).
    next = baseState(turn: 1)
      ..['moveSeq'] = 6
      ..['activeColor'] = 'green'
      ..['discardTop'] = card('d', 'green', 'number', 5)
      ..['lastPlayed'] = {
        'seq': 6,
        'playerId': '1',
        'card': card('d', 'green', 'number', 5),
      }
      ..['lastDraw'] = null
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next), (_) {});
    expect(logText('uno-log-6-played'), 'You played Green 5');
    // Priya +2s the bot: played + drew lines; oldest drops off (cap 3).
    next = baseState(turn: 0)
      ..['moveSeq'] = 7
      ..['discardTop'] = card('q', 'red', 'draw2', -1)
      ..['lastPlayed'] = {
        'seq': 7,
        'playerId': '2',
        'card': card('q', 'red', 'draw2', -1),
      }
      ..['lastDraw'] = {'seq': 7, 'playerId': 'bot-uno-0', 'count': 2}
      ..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(next), (_) {});
    await tester.pump(const Duration(milliseconds: 1600)); // flights settle
    expect(logText('uno-log-7-played'), 'Priya played Red +2');
    expect(logText('uno-log-7-drew'), 'BoardBot 🤖 drew 2 cards');
    expect(find.byKey(const ValueKey('uno-log-4-played')), findsNothing,
        reason: 'only last 3 lines shown');
    // Fading: newest full opacity, older lines faded.
    double opacityOf(String key) => tester
        .widget<Opacity>(find.ancestor(
            of: find.byKey(ValueKey(key)), matching: find.byType(Opacity)))
        .opacity;
    expect(opacityOf('uno-log-7-drew'), 1);
    expect(opacityOf('uno-log-7-played'), 0.55);
    expect(opacityOf('uno-log-6-played'), 0.35);
    expect(tester.takeException(), isNull);
  });

  testWidgets('your-turn pill: fixed slot, no shift when turn passes',
      (tester) async {
    double pillOpacity() => tester
        .widget<AnimatedOpacity>(find.ancestor(
            of: find.byKey(const ValueKey('uno-your-turn-pill')),
            matching: find.byType(AnimatedOpacity)))
        .opacity;
    await pump(tester, roomWith(baseState()), (_) {}); // my turn
    expect(find.text('Your turn'), findsOneWidget);
    expect(pillOpacity(), 1);
    final identityMine =
        tester.getRect(find.byKey(const ValueKey('uno-my-identity')));
    final deskMine = tester.getRect(find.byKey(const ValueKey('uno-desk')));
    final opp = baseState(turn: 1)..['playableCardIds'] = <String>[];
    await pump(tester, roomWith(opp), (_) {});
    await tester.pump(const Duration(milliseconds: 300));
    expect(pillOpacity(), 0);
    expect(tester.getRect(find.byKey(const ValueKey('uno-my-identity'))),
        identityMine);
    expect(tester.getRect(find.byKey(const ValueKey('uno-desk'))), deskMine);
    expect(tester.takeException(), isNull);
  });
}
