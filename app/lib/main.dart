import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'screens/auth_screen.dart';
import 'screens/feed_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/profile_sheet.dart';
import 'screens/room_screen.dart';
import 'screens/social_screens.dart';
import 'theme.dart';

void main() {
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState(),
      child: const BoardVerseApp(),
    ),
  );
}

class BoardVerseApp extends StatelessWidget {
  const BoardVerseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BoardVerse',
      debugShowCheckedModeBanner: false,
      theme: boardverseTheme(),
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.watch<AppState>().loggedIn;
    return loggedIn ? const _Shell() : const AuthScreen();
  }
}

/// App shell: bottom navigation (Lobby / Feed / Friends / Ranks / Profile).
/// The game room takes over the body while you're in one.
class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int tab = 0;
  bool inRoom = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;

    // Surface websocket errors (illegal move, room full, ...) as snackbars.
    final error = state.lastError;
    if (error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        state.consumeError();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      });
    }

    return Scaffold(
      // In a game room the board gets the whole screen: no app bar, the
      // room's own slim header (name/code/Leave) is enough.
      appBar: inRoom
          ? null
          : AppBar(
              backgroundColor: Colors.black,
              title: Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('🎲 ', style: TextStyle(fontSize: 19)),
                for (final (i, ch) in 'BOARDVERSE'.split('').indexed)
                  Text(ch,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          color: candy[i % candy.length])),
              ]),
              actions: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state.wsConnected ? lime : const Color(0xFFFF5D5D),
                  ),
                ),
                const SizedBox(width: 10),
                UserAvatar(user: me, radius: 15),
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'Logout',
                  onPressed: state.logout,
                ),
              ],
            ),
      body: inRoom
          ? RoomScreen(onLeave: () => setState(() => inRoom = false))
          : IndexedStack(
              index: tab,
              children: [
                LobbyScreen(onEnterRoom: () => setState(() => inRoom = true)),
                const FeedScreen(),
                const FriendsScreen(),
                const RanksScreen(),
                const ProfileScreen(),
              ],
            ),
      bottomNavigationBar: inRoom
          ? null
          : _PlayfulNav(
              tab: tab,
              unread: state.dmUnreadTotal,
              onTap: (i) => setState(() => tab = i),
            ),
    );
  }
}

/// Bottom nav: each tab owns a candy colour; selected tab is a coloured
/// blob with icon + tiny label, the rest are bare icons. No reading needed.
class _PlayfulNav extends StatelessWidget {
  final int tab;
  final int unread;
  final ValueChanged<int> onTap;
  const _PlayfulNav(
      {required this.tab, required this.unread, required this.onTap});

  static const _tabs = [
    (Icons.sports_esports, 'Play', lime),
    (Icons.local_fire_department, 'Feed', coral),
    (Icons.people, 'Friends', sky),
    (Icons.emoji_events, 'Ranks', gold),
    (Icons.face, 'Me', violet),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        color: const Color(0xFF0A0B10),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (var i = 0; i < _tabs.length; i++)
              _item(i, _tabs[i].$1, _tabs[i].$2, _tabs[i].$3),
          ],
        ),
      ),
    );
  }

  Widget _item(int i, IconData icon, String label, Color color) {
    final selected = tab == i;
    Widget iconWidget =
        Icon(icon, size: 25, color: selected ? Colors.black : muted);
    if (i == 2 && unread > 0) {
      iconWidget = Badge(
        backgroundColor: pink,
        textColor: Colors.white,
        label: Text(unread > 9 ? '9+' : '$unread'),
        child: iconWidget,
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: PressableScale(
        onTap: () => onTap(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          padding:
              EdgeInsets.symmetric(horizontal: selected ? 16 : 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? color : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            iconWidget,
            if (selected) ...[
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                      fontSize: 13)),
            ],
          ]),
        ),
      ),
    );
  }
}
