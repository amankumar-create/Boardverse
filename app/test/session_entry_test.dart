import 'dart:convert';

import 'package:boardverse_app/api.dart';
import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/main.dart';
import 'package:boardverse_app/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {
  'id': '1',
  'username': 'aman',
  'displayName': 'aman69',
  'bio': '',
  'avatarColor': '#B4FF39',
  'points': 320,
  'wins': 3,
  'gamesPlayed': 5,
};

Api _api({required int meStatus}) => Api(
      client: MockClient((req) async {
        if (req.url.path == '/api/me') {
          return meStatus == 200
              ? http.Response(jsonEncode(_user), 200)
              : http.Response(jsonEncode({'error': 'Login required'}), 401);
        }
        if (req.url.path == '/api/auth/login') {
          return http.Response(
              jsonEncode({'token': 'tok-123', 'user': _user}), 200);
        }
        if (req.url.path == '/api/friends') {
          return http.Response('{}', 200);
        }
        return http.Response('[]', 200); // games / rooms / leaderboard
      }),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saved session restores without login', () async {
    SharedPreferences.setMockInitialValues({
      'boardverse_token': 'tok-123',
      'boardverse_user': jsonEncode(_user),
    });
    final state = AppState(
        api: _api(meStatus: 200),
        savedToken: 'tok-123',
        enableRealtime: false);
    expect(state.restoringSession, isTrue);
    await state.restoreSession();
    expect(state.restoringSession, isFalse);
    expect(state.me?.username, 'aman');
    expect(state.api.token, 'tok-123');
  });

  test('expired saved token is cleared, back to auth', () async {
    SharedPreferences.setMockInitialValues({
      'boardverse_token': 'stale',
      'boardverse_user': jsonEncode(_user),
    });
    final state = AppState(
        api: _api(meStatus: 401), savedToken: 'stale', enableRealtime: false);
    await state.restoreSession();
    expect(state.me, isNull);
    expect(state.api.token, isNull);
    expect(state.restoringSession, isFalse);
    expect(await AppState.loadSavedToken(), isNull);
  });

  test('login persists session, logout clears it', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(api: _api(meStatus: 200), enableRealtime: false);
    await state.login('aman', 'secret1');
    await Future<void>.delayed(Duration.zero);
    expect(await AppState.loadSavedToken(), 'tok-123');
    state.logout();
    await Future<void>.delayed(Duration.zero);
    expect(await AppState.loadSavedToken(), isNull);
    expect(state.me, isNull);
  });

  test('invalid room code error exits entering state', () {
    final state = AppState(enableRealtime: false);
    state.me = User.fromJson(_user);
    state.joinRoom('NOPE42');
    expect(state.enteringRoom, isTrue);
    state.debugHandleWsMessage(
        {'type': 'ERROR', 'message': 'Room not found: NOPE42'});
    expect(state.enteringRoom, isFalse);
    expect(state.roomEntryFailureSeq, 1);
    expect(state.lastEntryFailureWasJoin, isTrue);
    expect(state.lastError, 'Room not found 🚪');
  });

  test('full / started room errors also exit entering state', () {
    final state = AppState(enableRealtime: false);
    state.me = User.fromJson(_user);
    state.joinRoom('FULL42');
    state.debugHandleWsMessage({'type': 'ERROR', 'message': 'Room is full'});
    expect(state.enteringRoom, isFalse);
    expect(state.lastError, 'Room is full 🚪');
    state.createRoom('chess', vsBot: false);
    state.debugHandleWsMessage(
        {'type': 'ERROR', 'message': 'Game already started'});
    expect(state.enteringRoom, isFalse);
    expect(state.lastEntryFailureWasJoin, isFalse);
    expect(state.roomEntryFailureSeq, 2);
  });

  testWidgets('entering times out instead of spinning forever',
      (tester) async {
    final state = AppState(enableRealtime: false);
    state.me = User.fromJson(_user);
    state.joinRoom('SLOW42');
    expect(state.enteringRoom, isTrue);
    await tester.pump(const Duration(seconds: 9));
    expect(state.enteringRoom, isFalse);
    expect(state.roomEntryFailureSeq, 1);
    expect(state.lastError, "Couldn't enter room 🚪");
  });

  testWidgets('bad code returns to Rooms tab with error', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = AppState(api: _api(meStatus: 200), enableRealtime: false);
    state.me = User.fromJson(_user);
    state.wsConnected = true;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const BoardVerseApp(),
    ));
    await tester.tap(find.byIcon(Icons.meeting_room));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'NOPE42');
    await tester.tap(find.bySemanticsLabel('Join with code'));
    await tester.pump();
    expect(find.text('Entering room…'), findsOneWidget);
    state.debugHandleWsMessage(
        {'type': 'ERROR', 'message': 'Room not found: NOPE42'});
    await tester.pump();
    await tester.pump();
    expect(find.text('Entering room…'), findsNothing);
    expect(find.text('No rooms yet'), findsOneWidget);
    expect(find.text('Room not found 🚪'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // snackbar out
  });
}
