import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/room_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

AppState _waitingState({
  required String hostId,
  required int minPlayers,
  required int maxPlayers,
  required List<Map<String, dynamic>> seats,
  String gameId = 'chess',
  String gameName = 'Chess',
}) {
  final state = AppState();
  state.me =
      User.fromJson({'id': '1', 'username': 'aman', 'displayName': 'aman69'});
  state.wsConnected = true;
  state.currentRoom = Room.fromJson({
    'code': 'YBP33D',
    'gameId': gameId,
    'gameName': gameName,
    'hostId': hostId,
    'status': 'WAITING',
    'minPlayers': minPlayers,
    'maxPlayers': maxPlayers,
    'seats': seats,
    'state': null,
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

const _me = {'id': '1', 'displayName': 'aman69', 'bot': false, 'online': true};
const _friend = {
  'id': '2',
  'displayName': 'Priya',
  'bot': false,
  'online': true
};

void main() {
  testWidgets('host waiting alone: art, empty seat, big code, no Start belt',
      (tester) async {
    _phone(tester);
    final state =
        _waitingState(hostId: '1', minPlayers: 2, maxPlayers: 2, seats: [_me]);
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    // Game art centre stage (tile painter) + small name, code big + copyable.
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('YBP33D'), findsWidgets); // header chip + big pill
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('Copy room code YBP33D'), findsOneWidget);

    // Seats: me filled with crown, one dashed empty seat, no chip row repeat.
    expect(find.text('👑'), findsOneWidget);
    expect(find.bySemanticsLabel('Empty seat'), findsOneWidget);
    expect(find.text('aman69'), findsOneWidget);

    // Host short of players: clean muted Start pill (play + Start only,
    // no person icons/dots), no old belt.
    expect(find.bySemanticsLabel('Waiting for 1 more player'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsNothing);
    expect(find.byIcon(Icons.person_outline), findsNothing);
    expect(find.textContaining('⏳'), findsNothing);

    // Chat bar still pinned at the bottom.
    expect(find.byType(TextField), findsOneWidget);
    expect(
        tester.getBottomLeft(find.byType(TextField)).dy, greaterThan(844 - 90));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the code copies it and shows a check', (tester) async {
    _phone(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final state =
        _waitingState(hostId: '1', minPlayers: 2, maxPlayers: 2, seats: [_me]);
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.bySemanticsLabel('Copy room code YBP33D'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, 'YBP33D');
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    // Let the check-feedback timer finish so no timer is left pending.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('host with enough players gets a big Start button',
      (tester) async {
    _phone(tester);
    final state = _waitingState(
        hostId: '1', minPlayers: 2, maxPlayers: 2, seats: [_me, _friend]);
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Start'), findsOneWidget);
    expect(find.bySemanticsLabel('Start game'), findsOneWidget);
    expect(find.bySemanticsLabel('Empty seat'), findsNothing);
    expect(find.text('Priya'), findsOneWidget);
    // Tapping Start must not throw (socket is absent in tests).
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest sees bouncing dots, not a disabled Start', (tester) async {
    _phone(tester);
    final state = _waitingState(
        hostId: '2', minPlayers: 2, maxPlayers: 2, seats: [_friend, _me]);
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.bySemanticsLabel('Waiting for host to start'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
    expect(find.text('👑'), findsOneWidget); // crown on the host seat
    expect(tester.takeException(), isNull);
  });

  testWidgets('waiting lobby content is horizontally centred at 390px',
      (tester) async {
    _phone(tester);
    final state = _waitingState(
        hostId: '1', minPlayers: 2, maxPlayers: 2, seats: [_me, _friend]);
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    for (final key in [
      'waiting-art',
      'waiting-seats',
      'waiting-code',
      'waiting-start',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      expect(rect.center.dx, closeTo(195, 1.0),
          reason: '$key should be centred at x=195, was ${rect.center.dx}');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('8-player seats wrap centred; desktop column capped + centred',
      (tester) async {
    _phone(tester);
    final seats = [
      _me,
      _friend,
      {'id': '3', 'displayName': 'Rohan', 'bot': false, 'online': false},
    ];
    final state = _waitingState(
      hostId: '1',
      minPlayers: 3,
      maxPlayers: 8,
      seats: seats,
      gameId: 'punchline',
      gameName: 'Punchline',
    );
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    // Two wrapped rows of seats, block centred on the phone.
    final seatsRect =
        tester.getRect(find.byKey(const ValueKey('waiting-seats')));
    expect(seatsRect.center.dx, closeTo(195, 1.0));
    // First and last empty seats sit in different rows (wrap happened).
    final empty = find.bySemanticsLabel('Empty seat');
    expect(tester.getRect(empty.first).top,
        lessThan(tester.getRect(empty.last).top));

    // Desktop: content column capped at 640 and centred at x=640.
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump(const Duration(milliseconds: 100));
    for (final key in ['waiting-art', 'waiting-code', 'waiting-start']) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      expect(rect.center.dx, closeTo(640, 1.0),
          reason: '$key should be centred at x=640 on desktop');
    }
    final desktopSeats =
        tester.getRect(find.byKey(const ValueKey('waiting-seats')));
    expect(desktopSeats.width, lessThanOrEqualTo(600));
    expect(desktopSeats.center.dx, closeTo(640, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('8-player Punchline waiting room wraps seats without overflow',
      (tester) async {
    _phone(tester);
    final seats = [
      _me,
      _friend,
      {'id': '3', 'displayName': 'Rohan', 'bot': false, 'online': false},
    ];
    final state = _waitingState(
      hostId: '1',
      minPlayers: 3,
      maxPlayers: 8,
      seats: seats,
      gameId: 'punchline',
      gameName: 'Punchline',
    );
    await tester.pumpWidget(_app(state));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.bySemanticsLabel('Empty seat'), findsNWidgets(5));
    // 3 seated = min met, host can start early.
    expect(find.text('Start'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
