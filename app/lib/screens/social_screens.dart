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
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => context.read<AppState>().refreshFriends());
  }

  Widget _personRow(AppState state, User user,
      {Widget? trailing, VoidCallback? onTap}) {
    final online = state.online.contains(user.id);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: Stack(children: [
        UserAvatar(user: user),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online ? lime : Colors.grey,
              border: Border.all(color: Colors.black, width: 2),
            ),
          ),
        ),
      ]),
      title: Text(user.displayName,
          style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(
          '@${user.username} • ${user.points} pts${online ? ' • online' : ''}',
          style: const TextStyle(color: muted)),
      trailing: trailing,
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
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Friends',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Add a friend',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        decoration: const InputDecoration(
                            hintText: 'Search username or name'),
                        onSubmitted: (_) => _search(state),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                        onPressed: () => _search(state),
                        child: const Text('Search')),
                  ]),
                  ...results.map((u) => _personRow(state, u,
                      trailing: FilledButton(
                        onPressed: () async {
                          try {
                            await state.requestFriend(u.username);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Friend request sent to ${u.displayName}')));
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('$e')));
                            }
                          }
                        },
                        child: const Text('Add'),
                      ))),
                ],
              ),
            ),
          ),
          if (incoming.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Requests for you',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900)),
                    ...incoming.map((e) {
                      final user = User.fromJson(
                          Map<String, dynamic>.from(e['user'] as Map));
                      return _personRow(state, user,
                          trailing: FilledButton(
                            onPressed: () =>
                                state.acceptFriend(e['friendshipId'] as int),
                            child: const Text('Accept'),
                          ));
                    }),
                  ],
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Your friends',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  if (friends.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('No friends yet — add some above.',
                          style: TextStyle(color: muted)),
                    ),
                  ...friends.map((e) {
                    final user = User.fromJson(
                        Map<String, dynamic>.from(e['user'] as Map));
                    final unread = state.dmUnread[user.id] ?? 0;
                    return _personRow(
                      state,
                      user,
                      onTap: () => openDmChat(context, user),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (unread > 0) ...[
                          Badge(
                            backgroundColor: lime,
                            textColor: Colors.black,
                            label: Text(unread > 9 ? '9+' : '$unread'),
                          ),
                          const SizedBox(width: 10),
                        ],
                        const Icon(Icons.chat_bubble_outline,
                            color: muted, size: 20),
                      ]),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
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
    return RefreshIndicator(
      onRefresh: state.refreshLeaderboard,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('🏆 Leaderboard',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  for (var i = 0; i < state.leaderboard.length; i++)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => openProfile(
                          context, state.leaderboard[i].id,
                          seed: state.leaderboard[i]),
                      leading: Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(
                          width: 34,
                          child: Text(
                              i == 0
                                  ? '🥇'
                                  : i == 1
                                      ? '🥈'
                                      : i == 2
                                          ? '🥉'
                                          : '#${i + 1}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, color: lime)),
                        ),
                        UserAvatar(user: state.leaderboard[i]),
                      ]),
                      title: Text(state.leaderboard[i].displayName,
                          style:
                              const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                          '${state.leaderboard[i].wins} wins • ${state.leaderboard[i].gamesPlayed} games',
                          style: const TextStyle(color: muted)),
                      trailing: Text('${state.leaderboard[i].points} pts',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, color: lime)),
                    ),
                  if (state.leaderboard.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No players yet.',
                          style: TextStyle(color: muted)),
                    ),
                ],
              ),
            ),
          ),
        ],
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
    '#B4FF39', '#FF6B9D', '#4DC9FF', '#FFD23F',
    '#FF4747', '#B388FF', '#7CFF6B', '#FF9F43',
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Your profile',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  avatar(name.text.isEmpty ? me.displayName : name.text, color,
                      radius: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _stat('${me.points}', 'points'),
                        _stat('${me.wins}', 'wins'),
                        _stat('${me.gamesPlayed}', 'games'),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                TextField(
                  controller: name,
                  maxLength: 60,
                  decoration:
                      const InputDecoration(labelText: 'Display name', counterText: ''),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bio,
                  maxLength: 160,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Bio',
                      hintText: 'Add a bio…',
                      counterText: ''),
                ),
                const SizedBox(height: 14),
                const Text('Avatar colour',
                    style: TextStyle(color: muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: palette
                      .map((hex) => InkWell(
                            onTap: () => setState(() => color = hex),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hexColor(hex),
                                border: Border.all(
                                    color: color == hex
                                        ? Colors.white
                                        : Colors.transparent,
                                    width: 3),
                              ),
                            ),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () async {
                    await state.updateProfile(name.text.trim(), bio.text.trim(), color);
                    setState(() => saved = 'Profile saved ✓');
                  },
                  child: const Text('Save profile'),
                ),
                if (saved != null) ...[
                  const SizedBox(height: 8),
                  Text(saved!, style: const TextStyle(color: lime)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _stat(String value, String label) => Column(children: [
        Text(value,
            style: const TextStyle(
                fontSize: 22, fontWeight: FontWeight.w900, color: lime)),
        Text(label, style: const TextStyle(color: muted, fontSize: 12)),
      ]);
}
