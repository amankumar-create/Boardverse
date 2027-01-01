import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/rooms_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Room _room(String code, String gameId, String gameName, String status,
        List<Map<String, dynamic>> seats, int maxPlayers) =>
    Room.fromJson({
      'code': code,
      'gameId': gameId,
      'gameName': gameName,
      'hostId': seats.first['id'],
      'status': status,
      'minPlayers': 2,
      'maxPlayers': maxPlayers,
      'seats': seats,
    });

Map<String, dynamic> _seat(String id, String name) =>
    {'id': id, 'displayName': name, 'bot': false, 'online': true};

AppState _state() {
  final state = AppState();
  state.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  state.games = [
    GameInfo.fromJson({
      'id': 'ludo',
      'name': 'Ludo',
      'icon': '🎲',
      'minPlayers': 2,
      'maxPlayers': 4,
    }),
    GameInfo.fromJson({
      'id': 'chess',
      'name': 'Chess',
      'icon': '♞',
      'minPlayers': 2,
      'maxPlayers': 2,
    }),
  ];
  // Live game first in the raw list: screen must sort joinable first.
  state.openRooms = [
    _room('LIVE42', 'chess', 'Chess', 'PLAYING',
        [_seat('2', 'Priya'), _seat('3', 'Rohan')], 2),
    _room('JOIN99', 'ludo', 'Ludo', 'WAITING', [_seat('2', 'Priya')], 4),
  ];
  return state;
}

Widget _app(AppState state, {VoidCallback? onEnterRoom}) =>
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(),
        home: Scaffold(body: RoomsScreen(onEnterRoom: onEnterRoom ?? () {})),
      ),
    );

void main() {
  testWidgets('rooms list: joinable first, LIVE badge, tap joins',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var entered = false;
    final state = _state();
    await tester.pumpWidget(_app(state, onEnterRoom: () => entered = true));
    await tester.pump();

    expect(find.text('Rooms'), findsOneWidget);
    expect(find.text('Ludo'), findsOneWidget);
    expect(find.text('Chess'), findsOneWidget);
    expect(find.text('JOIN99'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    // Joinable room above the live one.
    expect(tester.getRect(find.text('Ludo')).top,
        lessThan(tester.getRect(find.text('Chess')).top));

    // Tapping the live card does nothing.
    await tester.tap(find.text('Chess'));
    await tester.pump();
    expect(entered, isFalse);

    // Tapping Join enters the room.
    await tester.tap(find.text('Join'));
    await tester.pump();
    expect(entered, isTrue);
    expect(tester.takeException(), isNull);
    state.leaveRoom(); // cancel the entering-room timeout
  });

  testWidgets('join-by-code bar pinned at bottom while list scrolls',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _state();
    // Enough rooms to make the list scroll.
    state.openRooms = [
      for (var i = 0; i < 12; i++)
        _room('ROOM${i.toString().padLeft(2, '0')}', 'ludo', 'Ludo', 'WAITING',
            [_seat('2', 'Priya')], 4),
    ];
    var entered = false;
    await tester.pumpWidget(_app(state, onEnterRoom: () => entered = true));
    await tester.pump();

    final codeField = find.byType(TextField);
    expect(codeField, findsOneWidget);
    expect(find.text('CODE'), findsOneWidget);
    final before = tester.getRect(codeField);
    expect(before.bottom, greaterThan(700)); // pinned near screen bottom

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    // Bar didn't move with the scroll.
    expect(tester.getRect(codeField), before);

    await tester.enterText(codeField, 'join99');
    await tester.tap(find.bySemanticsLabel('Join with code'));
    await tester.pump();
    expect(entered, isTrue);
    expect(tester.takeException(), isNull);
    state.leaveRoom(); // cancel the entering-room timeout
  });

  testWidgets('empty rooms shows minimal empty state, code bar still there',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = _state()..openRooms = [];
    await tester.pumpWidget(_app(state));
    await tester.pump();

    expect(find.text('No rooms yet'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
