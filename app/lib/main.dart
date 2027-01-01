import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'audio/audio_manager.dart';
import 'screens/auth_screen.dart';
import 'screens/rooms_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/profile_sheet.dart';
import 'screens/room_screen.dart';
import 'screens/social_screens.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final lightTheme = await AppState.loadLightTheme();
  final savedToken = await AppState.loadSavedToken();
  await AudioManager.instance.loadSettings();
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState(lightTheme: lightTheme, savedToken: savedToken)
        ..restoreSession(),
      child: const BoardVerseApp(),
    ),
  );
}

class BoardVerseApp extends StatelessWidget {
  const BoardVerseApp({super.key});

  @override
  Widget build(BuildContext context) {
    final light = context.watch<AppState>().lightTheme;
    return MaterialApp(
      title: 'BoardVerse',
      debugShowCheckedModeBanner: false,
      theme: boardverseTheme(light: light),
      // First pointer-down anywhere unlocks Web Audio (autoplay
      // policy) so game sounds are ready before the first move.
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => AudioManager.instance.unlock(),
        child: child,
      ),
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.restoringSession) {
      // Validating the saved login: brief splash, no auth flash.
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🎲', style: TextStyle(fontSize: 56)),
            const SizedBox(height: 18),
            CircularProgressIndicator(color: context.pal.fg(lime)),
          ]),
        ),
      );
    }
    return state.loggedIn ? const _Shell() : const AuthScreen();
  }
}

/// App shell: bottom navigation (Play / Rooms / Friends / Ranks / Me).
/// The game room takes over the body while you're in one.
class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int tab = 0;
  bool inRoom = false;
  int _seenEntryFailureSeq = 0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;

    // Entering a room failed (bad code, full, started, timeout): leave
    // the "Entering room…" spinner and land back on Rooms (join) or
    // Play (create). The error itself surfaces as a snackbar below.
    if (state.roomEntryFailureSeq != _seenEntryFailureSeq) {
      _seenEntryFailureSeq = state.roomEntryFailureSeq;
      final wasJoin = state.lastEntryFailureWasJoin;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            inRoom = false;
            tab = wasJoin ? 1 : 0;
          });
        }
      });
    }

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
              title: Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('🎲 ', style: TextStyle(fontSize: 19)),
                for (final (i, ch) in 'BOARDVERSE'.split('').indexed)
                  Text(ch,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          color: context.pal.fg(candy[i % candy.length]))),
              ]),
              actions: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state.wsConnected ? lime : danger,
                  ),
                ),
                const SizedBox(width: 10),
                UserAvatar(user: me, radius: 15),
                const SizedBox(width: 12),
              ],
            ),
      body: inRoom
          ? RoomScreen(onLeave: () => setState(() => inRoom = false))
          : IndexedStack(
              index: tab,
              children: [
                LobbyScreen(onEnterRoom: () => setState(() => inRoom = true)),
                RoomsScreen(onEnterRoom: () => setState(() => inRoom = true)),
                const FriendsScreen(),
                const RanksScreen(),
                const ProfileScreen(),
              ],
            ),
      bottomNavigationBar: inRoom
          ? null
          : PlayfulNav(
              tab: tab,
              unread: state.dmUnreadTotal,
              onTap: (i) {
                AudioManager.instance.play(AudioEvent.buttonTap);
                setState(() => tab = i);
              },
            ),
    );
  }
}

/// Bottom nav: five equal icon-only slots, always all visible, no text
/// labels (Aman: icons alone work fine). Selected tab gets its candy
/// colour + a small soft pill behind the icon; semantics labels keep it
/// accessible. Material icons throughout for iOS web.
class PlayfulNav extends StatelessWidget {
  final int tab;
  final int unread;
  final ValueChanged<int> onTap;
  const PlayfulNav(
      {super.key,
      required this.tab,
      required this.unread,
      required this.onTap});

  static const _tabs = [
    (Icons.sports_esports, 'Play', lime),
    (Icons.meeting_room, 'Rooms', orange),
    (Icons.people, 'Friends', sky),
    (Icons.emoji_events, 'Ranks', gold),
    (Icons.person, 'Me', violet),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.pal.nav,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                    child: _item(
                        context, i, _tabs[i].$1, _tabs[i].$2, _tabs[i].$3)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(
      BuildContext context, int i, IconData icon, String label, Color color) {
    final selected = tab == i;
    Widget iconWidget = Icon(icon,
        size: 24, color: selected ? context.pal.fg(color) : context.pal.muted);
    if (i == 2 && unread > 0) {
      iconWidget = Badge(
        backgroundColor: pink,
        textColor: Colors.white,
        label: ExcludeSemantics(child: Text(unread > 9 ? '9+' : '$unread')),
        child: iconWidget,
      );
    }
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: PressableScale(
        onTap: () => onTap(i),
        child: SizedBox(
          height: 52,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 56,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? color.withValues(alpha: context.pal.light ? 0.30 : 0.20)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: iconWidget,
            ),
          ),
        ),
      ),
    );
  }
}
