import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'dm_chat_screen.dart';

/// Open anyone's profile as a bottom sheet. [seed] (if we already have the
/// user object) renders instantly while fresh data + relationship load.
void openProfile(BuildContext context, String userId, {User? seed}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.pal.panel,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
    ),
    builder: (_) => ProfileSheet(userId: userId, seed: seed),
  );
}

/// Tappable avatar that opens the user's profile. Use everywhere an
/// avatar appears (friends, feed, comments, leaderboard, room, chat).
class UserAvatar extends StatelessWidget {
  final User user;
  final double radius;
  const UserAvatar({super.key, required this.user, this.radius = 19});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => openProfile(context, user.id, seed: user),
      customBorder: const CircleBorder(),
      child: avatar(user.displayName, user.avatarColor,
          radius: radius, config: user.avatar),
    );
  }
}

class ProfileSheet extends StatefulWidget {
  final String userId;
  final User? seed;
  const ProfileSheet({super.key, required this.userId, this.seed});

  @override
  State<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<ProfileSheet> {
  User? _user;
  String _friendStatus = 'NONE';
  int? _friendshipId;
  bool _online = false;
  bool _busy = false;
  String? _error;
  bool _editing = false;
  final _nameInput = TextEditingController();
  final _bioInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _user = widget.seed;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameInput.dispose();
    _bioInput.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<AppState>().fetchProfile(widget.userId);
      if (!mounted) return;
      setState(() {
        _user = User.fromJson(Map<String, dynamic>.from(data['user'] as Map));
        _friendStatus = data['friendStatus'] as String? ?? 'NONE';
        _friendshipId = (data['friendshipId'] as num?)?.toInt();
        _online = data['online'] == true;
      });
    } catch (e) {
      if (mounted && _user == null) setState(() => _error = '$e');
    }
  }

  Future<void> _act(Future<void> Function(AppState) action) async {
    setState(() => _busy = true);
    try {
      await action(context.read<AppState>());
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = _user;
    final isSelf = user != null && user.id == state.me?.id;
    final online = isSelf ? state.wsConnected : _online;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 14, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: user == null
            ? SizedBox(
                height: 180,
                child: Center(
                  child: _error != null
                      ? Text(_error!,
                          style: TextStyle(color: context.pal.muted))
                      : CircularProgressIndicator(color: context.pal.fg(lime)),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.pal.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(children: [
                    Stack(children: [
                      avatar(user.displayName, user.avatarColor,
                          radius: 38, config: user.avatar),
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: online ? lime : Colors.grey,
                            border: Border.all(
                                color: context.pal.panel, width: 2.5),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user.displayName,
                              style: const TextStyle(
                                  fontSize: 21, fontWeight: FontWeight.w900)),
                          Text('@${user.username}',
                              style: TextStyle(
                                  color: context.pal.muted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  if (_editing) ...[
                    TextField(
                      controller: _nameInput,
                      maxLength: 60,
                      decoration: const InputDecoration(
                          labelText: 'Display name', counterText: ''),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _bioInput,
                      maxLength: 160,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Bio',
                          hintText: 'Add a bio…',
                          counterText: ''),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setState(() => _editing = false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy
                              ? null
                              : () => _act((s) async {
                                    await s.updateProfile(
                                        _nameInput.text.trim(),
                                        _bioInput.text.trim(),
                                        s.me!.avatarColor);
                                    if (mounted) {
                                      setState(() => _editing = false);
                                    }
                                  }),
                          child: const Text('Save'),
                        ),
                      ),
                    ]),
                  ] else ...[
                    if (user.bio.trim().isNotEmpty)
                      Text(user.bio,
                          style: const TextStyle(fontSize: 15, height: 1.35))
                    else if (isSelf)
                      Text('✨ Add a bio…',
                          style: TextStyle(
                              color: context.pal.muted, fontSize: 14)),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        StatPill(
                            icon: Icons.star,
                            value: '${user.points}',
                            color: gold,
                            semanticsLabel: 'points'),
                        const SizedBox(width: 10),
                        StatPill(
                            icon: Icons.emoji_events,
                            value: '${user.wins}',
                            color: coral,
                            semanticsLabel: 'wins'),
                        const SizedBox(width: 10),
                        StatPill(
                            icon: Icons.casino,
                            value: '${user.gamesPlayed}',
                            color: sky,
                            semanticsLabel: 'games'),
                        if (isSelf) ...[
                          const SizedBox(width: 10),
                          CoinPill(coins: state.me!.coins),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    ..._actions(context, user, isSelf),
                  ],
                ],
              ),
      ),
    );
  }

  List<Widget> _actions(BuildContext context, User user, bool isSelf) {
    if (isSelf) {
      return [
        OutlinedButton.icon(
          onPressed: () => setState(() {
            _nameInput.text = user.displayName;
            _bioInput.text = user.bio;
            _editing = true;
          }),
          icon: const Icon(Icons.edit, size: 17),
          label: const Text('Edit'),
        ),
      ];
    }
    switch (_friendStatus) {
      case 'FRIENDS':
        return [
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              openDmChat(context, user);
            },
            icon: const Icon(Icons.chat_bubble_outline, size: 18),
            label: const Text('Message'),
          ),
        ];
      case 'INCOMING':
        return [
          FilledButton.icon(
            onPressed: _busy || _friendshipId == null
                ? null
                : () => _act((s) => s.acceptFriend(_friendshipId!)),
            icon: const Icon(Icons.person_add_alt, size: 18),
            label: const Text('Accept'),
          ),
        ];
      case 'OUTGOING':
        return [
          const OutlinedButton(
            onPressed: null,
            child: Text('Sent ✓'),
          ),
        ];
      default:
        return [
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _act((s) => s.requestFriend(user.username)),
            icon: const Icon(Icons.person_add_alt, size: 18),
            label: const Text('Add'),
          ),
        ];
    }
  }
}
