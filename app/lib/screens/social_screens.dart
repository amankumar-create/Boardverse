import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'dm_chat_screen.dart';
import 'profile_sheet.dart';

// ---------------------------------------------------------------- Friends
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});
  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final search = TextEditingController();
  List<User> results = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => context.read<AppState>().refreshFriends());
  }

  Widget _personRow(AppState state, User user,
      {Widget? trailing, VoidCallback? onTap}) {
    final online = state.online.contains(user.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Row(children: [
          Stack(children: [
            UserAvatar(user: user, radius: 24),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online ? lime : Colors.grey,
                  border: Border.all(color: context.pal.base, width: 2),
                ),
              ),
            ),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Text(user.displayName,
                style:
                    const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          if (trailing != null) trailing,
        ]),
      ),
    );
  }

  Widget _roundAction(
      IconData icon, Color color, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      child: PressableScale(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Icon(icon, color: Colors.black, size: 24),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final data = state.friendsData;
    List<Map<String, dynamic>> entries(String key) =>
        ((data[key] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    final friends = entries('friends');
    final incoming = entries('incoming');

    return RefreshIndicator(
      onRefresh: state.refreshFriends,
      child: PlayfulBackground(
        accent: sky,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            const SectionHeader(
                icon: Icons.people, color: sky, label: 'Friends'),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: search,
                  decoration: const InputDecoration(
                      hintText: '🔍  Find people', counterText: ''),
                  onSubmitted: (_) => _search(state),
                ),
              ),
              const SizedBox(width: 10),
              _roundAction(Icons.search, sky, 'Search', () => _search(state)),
            ]),
            ...results.map((u) => _personRow(state, u,
                trailing: _roundAction(Icons.person_add, lime, 'Add friend',
                    () async {
                  try {
                    await state.requestFriend(u.username);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text('👋 Sent to ${u.displayName}')));
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                }))),
            if (incoming.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionHeader(
                  icon: Icons.mark_email_unread, color: pink, label: 'New'),
              const SizedBox(height: 6),
              ...incoming.map((e) {
                final user =
                    User.fromJson(Map<String, dynamic>.from(e['user'] as Map));
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: pink.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: _personRow(state, user,
                      trailing: _roundAction(Icons.check, pink, 'Accept',
                          () => state.acceptFriend(e['friendshipId'] as int))),
                );
              }),
            ],
            const SizedBox(height: 22),
            if (friends.isEmpty)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Text('👋',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 46)),
              )
            else
              // Avatar grid: tap a face to chat. No rows, no text blocks.
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.78,
                ),
                itemCount: friends.length,
                itemBuilder: (_, i) {
                  final user = User.fromJson(
                      Map<String, dynamic>.from(friends[i]['user'] as Map));
                  final unread = state.dmUnread[user.id] ?? 0;
                  final online = state.online.contains(user.id);
                  return Semantics(
                    button: true,
                    label: 'Chat with ${user.displayName}',
                    child: PressableScale(
                      onTap: () => openDmChat(context, user),
                      child: Column(children: [
                        Stack(clipBehavior: Clip.none, children: [
                          // Avatar tap opens profile; grid tap opens chat.
                          UserAvatar(user: user, radius: 30),
                          Positioned(
                            right: -1,
                            bottom: -1,
                            child: Container(
                              width: 15,
                              height: 15,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: online ? lime : Colors.grey,
                                border: Border.all(
                                    color: context.pal.base, width: 2.5),
                              ),
                            ),
                          ),
                          if (unread > 0)
                            Positioned(
                              right: -6,
                              top: -6,
                              child: Badge(
                                backgroundColor: pink,
                                textColor: Colors.white,
                                label: Text(unread > 9 ? '9+' : '$unread'),
                              ),
                            ),
                        ]),
                        const SizedBox(height: 7),
                        Text(user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13)),
                      ]),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _search(AppState state) async {
    final found = await state.searchUsers(search.text.trim());
    if (mounted) setState(() => results = found);
  }
}

// ---------------------------------------------------------------- Leaderboard
class RanksScreen extends StatefulWidget {
  const RanksScreen({super.key});
  @override
  State<RanksScreen> createState() => _RanksScreenState();
}

class _RanksScreenState extends State<RanksScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => context.read<AppState>().refreshLeaderboard());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final board = state.leaderboard;
    return RefreshIndicator(
      onRefresh: state.refreshLeaderboard,
      child: PlayfulBackground(
        accent: gold,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            const SectionHeader(
                icon: Icons.emoji_events, color: gold, label: 'Ranks'),
            const SizedBox(height: 20),
            if (board.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text('🏆',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 46)),
              )
            else ...[
              // Podium: 2nd - 1st - 3rd, medals and colour blocks.
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (board.length > 1)
                    Expanded(child: _podium(context, board[1], 2)),
                  Expanded(child: _podium(context, board[0], 1)),
                  if (board.length > 2)
                    Expanded(child: _podium(context, board[2], 3)),
                ],
              ),
              const SizedBox(height: 22),
              for (var i = 3; i < board.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: InkWell(
                    onTap: () =>
                        openProfile(context, board[i].id, seed: board[i]),
                    borderRadius: BorderRadius.circular(20),
                    child: Row(children: [
                      SizedBox(
                        width: 38,
                        child: Text('${i + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color:
                                    context.pal.fg(candy[i % candy.length]))),
                      ),
                      UserAvatar(user: board[i], radius: 21),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(board[i].displayName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 16)),
                      ),
                      StatPill(
                          icon: Icons.star,
                          value: '${board[i].points}',
                          color: gold,
                          semanticsLabel: 'points'),
                    ]),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _podium(BuildContext context, User user, int place) {
    final (medal, color, blockH, radius) = switch (place) {
      1 => ('🥇', gold, 92.0, 36.0),
      2 => ('🥈', const Color(0xFFC0C8D8), 64.0, 29.0),
      _ => ('🥉', const Color(0xFFFF9F43), 48.0, 29.0),
    };
    return Semantics(
      button: true,
      label:
          'Rank $place, ${user.displayName}, ${user.points} points, ${user.wins} wins',
      child: PressableScale(
        onTap: () => openProfile(context, user.id, seed: user),
        child: Column(children: [
          Text(medal, style: TextStyle(fontSize: place == 1 ? 34 : 27)),
          const SizedBox(height: 4),
          UserAvatar(user: user, radius: radius),
          const SizedBox(height: 7),
          Text(user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
          const SizedBox(height: 5),
          StatPill(
              icon: Icons.star,
              value: '${user.points}',
              color: color,
              semanticsLabel: 'points'),
          const SizedBox(height: 10),
          Container(
            height: blockH,
            margin: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.55),
                  color.withValues(alpha: 0.10),
                ],
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 8),
            child: Text('$place',
                style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: context.pal.fg(color))),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Profile
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final name = TextEditingController();
  final bio = TextEditingController();
  String color = '#B4FF39';
  bool initialised = false;
  String? saved;

  static const palette = [
    '#B4FF39',
    '#FF6B9D',
    '#4DC9FF',
    '#FFD23F',
    '#FF4747',
    '#B388FF',
    '#7CFF6B',
    '#FF9F43',
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;
    if (!initialised) {
      name.text = me.displayName;
      bio.text = me.bio;
      color = me.avatarColor;
      initialised = true;
    }
    return PlayfulBackground(
      accent: violet,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const SectionHeader(icon: Icons.face, color: violet, label: 'Me'),
          const SizedBox(height: 20),
          Center(
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [violet, pink, gold, teal]),
              ),
              child: avatar(
                  name.text.isEmpty ? me.displayName : name.text, color,
                  radius: 46),
            ),
          ),
          const SizedBox(height: 12),
          Text(me.displayName,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
          Text('@${me.username}',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: context.pal.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            StatPill(
                icon: Icons.star,
                value: '${me.points}',
                color: gold,
                semanticsLabel: 'points'),
            const SizedBox(width: 10),
            StatPill(
                icon: Icons.emoji_events,
                value: '${me.wins}',
                color: coral,
                semanticsLabel: 'wins'),
            const SizedBox(width: 10),
            StatPill(
                icon: Icons.casino,
                value: '${me.gamesPlayed}',
                color: sky,
                semanticsLabel: 'games'),
          ]),
          const SizedBox(height: 26),
          Row(children: [
            Expanded(
              child: _ThemeToggle(
                light: state.lightTheme,
                onChanged: state.setLightTheme,
              ),
            ),
            const SizedBox(width: 12),
            _SoundToggle(
              enabled: state.soundEnabled,
              onChanged: state.setSoundEnabled,
            ),
          ]),
          const SizedBox(height: 26),
          TextField(
            controller: name,
            maxLength: 60,
            decoration: InputDecoration(
                hintText: 'Name',
                counterText: '',
                prefixIcon: Icon(Icons.badge, color: context.pal.fg(violet))),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: bio,
            maxLength: 160,
            maxLines: 2,
            decoration: InputDecoration(
                hintText: 'Bio… ✨',
                counterText: '',
                prefixIcon:
                    Icon(Icons.format_quote, color: context.pal.fg(pink))),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: palette
                .map((hex) => Semantics(
                      button: true,
                      label: 'Avatar colour $hex',
                      child: PressableScale(
                        onTap: () => setState(() => color = hex),
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hexColor(hex),
                            border: Border.all(
                                color: color == hex
                                    ? context.pal.ink
                                    : Colors.transparent,
                                width: 3.5),
                          ),
                          child: color == hex
                              ? const Icon(Icons.check,
                                  color: Colors.black, size: 24)
                              : null,
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 26),
          FilledButton.icon(
            onPressed: () async {
              await state.updateProfile(
                  name.text.trim(), bio.text.trim(), color);
              setState(() => saved = '✓');
            },
            icon: const Icon(Icons.check),
            label: const Text('Save'),
            style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16)),
          ),
          if (saved != null) ...[
            const SizedBox(height: 10),
            Text(saved!,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.pal.fg(lime),
                    fontSize: 20,
                    fontWeight: FontWeight.w900)),
          ],
          const SizedBox(height: 34),
          OutlinedButton.icon(
            onPressed: () => _confirmLogout(context, state),
            icon: const Icon(Icons.logout_rounded, size: 19),
            label: const Text('Logout'),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.pal.fg(coral),
              side: BorderSide(color: coral.withValues(alpha: 0.55)),
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999)),
              textStyle:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout? 👋'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (ok == true) state.logout();
  }
}

/// Sun/moon theme switch: icon-only segmented pill. Light = whitish base,
/// dark = black base; choice persists locally (see AppState).
class _ThemeToggle extends StatelessWidget {
  final bool light;
  final ValueChanged<bool> onChanged;
  const _ThemeToggle({required this.light, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget option({
      required bool value,
      required IconData icon,
      required Color color,
      required String label,
    }) {
      final selected = light == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: PressableScale(
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              height: 52,
              decoration: BoxDecoration(
                color: selected ? color : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Icon(icon,
                  size: 26, color: selected ? Colors.black : context.pal.muted),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('theme-toggle'),
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: context.pal.panel2,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(children: [
        option(
            value: true,
            icon: Icons.light_mode_rounded,
            color: gold,
            label: 'Light theme'),
        option(
            value: false,
            icon: Icons.dark_mode_rounded,
            color: violet,
            label: 'Dark theme'),
      ]),
    );
  }
}

/// Speaker mute toggle, sitting next to the theme pill. Icon-only;
/// choice persists locally (see AudioManager/AppState).
class _SoundToggle extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool> onChanged;
  const _SoundToggle({required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: enabled,
      label: enabled ? 'Sound on' : 'Sound off',
      child: PressableScale(
        onTap: () => onChanged(!enabled),
        child: AnimatedContainer(
          key: const ValueKey('sound-toggle'),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            color: enabled ? teal : context.pal.panel2,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Icon(
            enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
            size: 26,
            color: enabled ? Colors.black : context.pal.muted,
          ),
        ),
      ),
    );
  }
}
