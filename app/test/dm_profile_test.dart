import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/dm_chat_screen.dart';
import 'package:boardverse_app/screens/profile_sheet.dart';
import 'package:boardverse_app/screens/social_screens.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

User _user(String id, String username, String name,
        {String bio = '', String color = '#FF6B9D'}) =>
    User.fromJson({
      'id': id,
      'username': username,
      'displayName': name,
      'bio': bio,
      'avatarColor': color,
      'points': 450,
      'wins': 3,
      'gamesPlayed': 5,
    });

/// AppState with network seams stubbed: friends list, DM history,
/// profile fetch and profile save all served from memory.
class FakeState extends AppState {
  String? savedBio;
  String friendStatus = 'FRIENDS';

  FakeState() {
    me = _user('1', 'aman', 'Aman', bio: 'Building BoardVerse');
    online = {'2'};
    friendsData = {
      'friends': [
        {'friendshipId': 10, 'user': _userJson(_priya())}
      ],
      'incoming': [],
      'outgoing': [],
      'online': ['2'],
    };
    dmUnread = {'2': 2};
  }

  User _priya() =>
      _user('2', 'priya', 'Priya', bio: 'Ludo champion. Challenge me.');

  Map<String, dynamic> _userJson(User u) => {
        'id': u.id,
        'username': u.username,
        'displayName': u.displayName,
        'bio': u.bio,
        'avatarColor': u.avatarColor,
        'points': u.points,
        'wins': u.wins,
        'gamesPlayed': u.gamesPlayed,
      };

  @override
  Future<void> refreshFriends() async {}

  @override
  Future<List<DirectMessage>> loadDm(String userId) async {
    dmConversations[userId] = [
      DirectMessage(id: 1, fromId: '2', toId: '1', text: 'rematch tonight?'),
      DirectMessage(id: 2, fromId: '1', toId: '2', text: 'you are on'),
    ];
    dmUnread.remove(userId);
    notifyListeners();
    return dmConversations[userId]!;
  }

  @override
  Future<Map<String, dynamic>> fetchProfile(String userId) async => {
        'user': _userJson(userId == '1' ? me! : _priya()),
        'friendStatus': userId == '1' ? 'SELF' : friendStatus,
        'online': userId == '2',
      };

  @override
  Future<void> updateProfile(
      String displayName, String bio, String avatarColor) async {
    savedBio = bio;
    me = _user('1', 'aman', displayName, bio: bio, color: avatarColor);
    notifyListeners();
  }
}

// Provider above MaterialApp, exactly like main.dart, so pushed routes
// and bottom sheets can read AppState.
Widget _app(AppState state, Widget home) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(theme: boardverseTheme(), home: Scaffold(body: home)),
    );

void main() {
  testWidgets(
      'tapping a friend opens personal chat with history + badge clears',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const FriendsScreen()));
    await tester.pump();

    expect(find.text('Priya'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // unread badge

    await tester.tap(find.text('Priya'));
    await tester.pumpAndSettle();

    expect(find.byType(DmChatScreen), findsOneWidget);
    expect(find.text('rematch tonight?'), findsOneWidget);
    expect(find.text('you are on'), findsOneWidget);
    expect(state.dmUnreadTotal, 0);

    // Send: optimistic bubble appears (socket down in test, stays pending).
    await tester.enterText(
        find.widgetWithText(TextField, 'Message Priya…'), 'gg last game');
    await tester.pump(); // send button enables
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(find.text('gg last game'), findsOneWidget);
    expect(state.dmConversations['2']!.last.pending, isTrue,
        reason: state.dmConversations['2']!
            .map((m) => '${m.text}/${m.pending}/${m.id}')
            .join(','));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping avatar opens profile with bio + Message action',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const FriendsScreen()));
    await tester.pump();

    await tester.tap(find.byType(UserAvatar).first);
    await tester.pumpAndSettle();

    expect(find.byType(ProfileSheet), findsOneWidget);
    expect(find.text('Ludo champion. Challenge me.'), findsOneWidget);
    expect(find.text('@priya'), findsOneWidget);
    expect(find.text('450'), findsOneWidget);
    expect(find.text('Message'), findsOneWidget);

    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    expect(find.byType(DmChatScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own profile: bio edit saves', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final state = FakeState();
    await tester.pumpWidget(_app(
      state,
      Center(child: UserAvatar(user: state.me!, radius: 30)),
    ));
    await tester.pump();

    await tester.tap(find.byType(UserAvatar));
    await tester.pumpAndSettle();
    expect(find.text('Building BoardVerse'), findsOneWidget);

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Building BoardVerse'),
        'Chess + Ludo, DM me');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(state.savedBio, 'Chess + Ludo, DM me');
    expect(find.text('Chess + Ludo, DM me'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
