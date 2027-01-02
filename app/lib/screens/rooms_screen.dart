import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

/// Rooms tab: every active room, tap to join. Waiting rooms are joinable,
/// live all-human games show a LIVE badge (not joinable mid-game, unless
/// you're already seated — then it reopens your game). The join-by-code
/// bar is pinned at the bottom so it stays put while the list scrolls.
///
/// The list is realtime: the server broadcasts LOBBY on create/join/start/
/// leave/finish and AppState swaps [AppState.openRooms]; pull-to-refresh
/// refetches as a fallback.
class RoomsScreen extends StatefulWidget {
  final VoidCallback onEnterRoom;
  const RoomsScreen({super.key, required this.onEnterRoom});
  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  final joinCode = TextEditingController();

  @override
  void dispose() {
    joinCode.dispose();
    super.dispose();
  }

  void _join(AppState state, String code) {
    if (code.trim().isEmpty) return;
    state.joinRoom(code);
    widget.onEnterRoom();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Joinable first, live games after (server sorts too; belt and braces
    // for rooms that arrived via REST before a broadcast).
    int rank(Room r) => r.isWaiting ? 0 : 1;
    final rooms = [...state.openRooms]..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.code.compareTo(b.code);
      });

    return PlayfulBackground(
      accent: orange,
      child: Column(children: [
        Expanded(
          child: RefreshIndicator(
            color: context.pal.fg(orange),
            onRefresh: state.refreshLobby,
            child: ListView(
              // Always scrollable so pull-to-refresh works when empty.
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                const SectionHeader(
                    icon: Icons.meeting_room, color: orange, label: 'Rooms'),
                const SizedBox(height: 14),
                if (rooms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 90),
                    child: Column(children: [
                      const Text('🚪', style: TextStyle(fontSize: 64)),
                      const SizedBox(height: 10),
                      Text('No rooms yet',
                          style: TextStyle(
                              color: context.pal.muted,
                              fontWeight: FontWeight.w800)),
                    ]),
                  )
                else
                  for (final room in rooms) ...[
                    _RoomCard(
                      room: room,
                      gameIcon: state.games
                          .where((g) => g.id == room.gameId)
                          .map((g) => g.icon)
                          .firstWhere((_) => true, orElse: () => '🎲'),
                      meId: state.me?.id,
                      onJoin: () => _join(state, room.code),
                    ),
                    const SizedBox(height: 12),
                  ],
              ],
            ),
          ),
        ),
        // Join by code, pinned: always on screen above the bottom nav,
        // however far the rooms list is scrolled.
        Container(
          color: context.pal.nav,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: joinCode,
                textCapitalization: TextCapitalization.characters,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 3),
                decoration: InputDecoration(
                  hintText: 'CODE',
                  counterText: '',
                  prefixIcon: Icon(Icons.key, color: context.pal.fg(orange)),
                ),
                onSubmitted: (_) => _join(state, joinCode.text),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: 'Join with code',
              child: PressableScale(
                onTap: () => _join(state, joinCode.text),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                      color: orange, shape: BoxShape.circle),
                  child: const Icon(Icons.arrow_forward,
                      color: Colors.black, size: 27),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _RoomCard extends StatelessWidget {
  final Room room;
  final String gameIcon;
  final String? meId;
  final VoidCallback onJoin;
  const _RoomCard({
    required this.room,
    required this.gameIcon,
    required this.meId,
    required this.onJoin,
  });

  @override
  Widget build(BuildContext context) {
    final accent = gameAccent(room.gameId);
    final host = room.seats.where((s) => s.id == room.hostId).firstOrNull ??
        room.seats.firstOrNull;
    final seated = meId != null && room.seatOf(meId!) >= 0;
    final full = room.seats.length >= room.maxPlayers;
    // Waiting + space = join; already seated = reopen (works mid-game too,
    // server rejoin). Live game you're not in = spectate-only badge.
    final joinable = seated || (room.isWaiting && !full);

    return Semantics(
      button: joinable,
      label: joinable
          ? '${seated ? 'Open' : 'Join'} ${room.gameName} room ${room.code}, '
              '${room.seats.length} of ${room.maxPlayers} players'
          : '${room.gameName} room ${room.code} is live, '
              '${room.seats.length} of ${room.maxPlayers} players',
      child: PressableScale(
        onTap: joinable ? onJoin : null,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: room.isPlaying ? 0.07 : 0.13),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(gameIcon, style: const TextStyle(fontSize: 29)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(room.gameName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                    ),
                    const SizedBox(width: 8),
                    Text(room.code,
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                            fontSize: 12,
                            color: context.pal.fg(accent))),
                  ]),
                  const SizedBox(height: 5),
                  if (host != null)
                    Row(children: [
                      avatar(host.displayName, host.avatarColor,
                          radius: 9, config: host.avatar),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(host.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: context.pal.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  const SizedBox(height: 7),
                  // Seated players as mini avatars, empty seats as dots.
                  Wrap(spacing: 5, runSpacing: 5, children: [
                    for (final seat in room.seats)
                      avatar(seat.displayName, seat.avatarColor,
                          radius: 10, config: seat.avatar),
                    for (var i = room.seats.length; i < room.maxPlayers; i++)
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                            color: context.pal.border, shape: BoxShape.circle),
                      ),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (joinable)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(seated ? 'Open' : 'Join',
                    style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w900,
                        fontSize: 14)),
              )
            else if (room.isPlaying)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: danger.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.circle, size: 9, color: danger),
                  const SizedBox(width: 6),
                  Text('LIVE',
                      style: TextStyle(
                          color: context.pal.fg(danger),
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 1)),
                ]),
              )
            else
              Text('Full',
                  style: TextStyle(
                      color: context.pal.muted, fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }
}
