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
              title: const Text('🎲 BOARDVERSE',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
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
                const SizedBox(width: 6),
                Text(me.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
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
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [
                const NavigationDestination(
                    icon: Icon(Icons.home), label: 'Lobby'),
                const NavigationDestination(
                    icon: Icon(Icons.newspaper), label: 'Feed'),
                NavigationDestination(
                    icon: Badge(
                      isLabelVisible: state.dmUnreadTotal > 0,
                      backgroundColor: lime,
                      textColor: Colors.black,
                      label: Text(state.dmUnreadTotal > 9
                          ? '9+'
                          : '${state.dmUnreadTotal}'),
                      child: const Icon(Icons.people),
                    ),
                    label: 'Friends'),
                const NavigationDestination(
                    icon: Icon(Icons.emoji_events), label: 'Ranks'),
                const NavigationDestination(
                    icon: Icon(Icons.person), label: 'Profile'),
              ],
            ),
    );
  }
}
