import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../games/game_tiles.dart';
import '../models.dart';
import '../theme.dart';

class LobbyScreen extends StatefulWidget {
  final VoidCallback onEnterRoom;
  const LobbyScreen({super.key, required this.onEnterRoom});
  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final joinCode = TextEditingController();

  @override
  void dispose() {
    joinCode.dispose();
    super.dispose();
  }

  void _openGameSheet(GameInfo game) {
    final state = context.read<AppState>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (_) => _GameSheet(
        game: game,
        onPlayAi: (roomSize, rounds) {
          Navigator.of(context).pop();
          state.createRoom(game.id,
              vsBot: true, roomSize: roomSize, rounds: rounds);
          widget.onEnterRoom();
        },
        onCreateRoom: (roomSize, rounds) {
          Navigator.of(context).pop();
          state.createRoom(game.id,
              vsBot: false, roomSize: roomSize, rounds: rounds);
          widget.onEnterRoom();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return RefreshIndicator(
      onRefresh: state.refreshLobby,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 2 columns on phones, more as width grows; cap tile size so
          // desktop doesn't get billboard tiles.
          final columns = constraints.maxWidth < 560
              ? 2
              : constraints.maxWidth < 900
                  ? 3
                  : 4;
          return PlayfulBackground(
            accent: lime,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                const SectionHeader(
                    icon: Icons.sports_esports, color: lime, label: 'Play'),
                const SizedBox(height: 14),
                if (state.games.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child:
                        Center(child: CircularProgressIndicator(color: lime)),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1,
                    ),
                    itemCount: state.games.length,
                    itemBuilder: (_, i) => GameTile(
                      game: state.games[i],
                      onTap: () => _openGameSheet(state.games[i]),
                    ),
                  ),
                const SizedBox(height: 22),
                // Join by code: one pill input + one round go button.
                Row(children: [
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
                      decoration: const InputDecoration(
                        hintText: 'CODE',
                        counterText: '',
                        prefixIcon: Icon(Icons.key, color: orange),
                      ),
                      onSubmitted: (_) => _join(state),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Semantics(
                    button: true,
                    label: 'Join room',
                    child: PressableScale(
                      onTap: () => _join(state),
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
                if (state.openRooms.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  const SectionHeader(
                      icon: Icons.bolt, color: orange, label: 'Live'),
                  const SizedBox(height: 12),
                  // Open rooms as tappable avatar chips, not text rows.
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final room in state.openRooms)
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Semantics(
                            button: true,
                            label:
                                'Join ${room.gameName} room ${room.code}, ${room.seats.length} of ${room.maxPlayers} players',
                            child: PressableScale(
                              onTap: () {
                                state.joinRoom(room.code);
                                widget.onEnterRoom();
                              },
                              child: Container(
                                width: 118,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: gameAccent(room.gameId)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Column(children: [
                                  Text(
                                      state.games
                                          .where((g) => g.id == room.gameId)
                                          .map((g) => g.icon)
                                          .firstWhere((_) => true,
                                              orElse: () => '🎲'),
                                      style: const TextStyle(fontSize: 30)),
                                  const SizedBox(height: 6),
                                  // Seat dots: filled = taken.
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    children: [
                                      for (var i = 0; i < room.maxPlayers; i++)
                                        Container(
                                          width: 9,
                                          height: 9,
                                          margin: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: i < room.seats.length
                                                ? gameAccent(room.gameId)
                                                : panel2,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(room.code,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 2,
                                          color: gameAccent(room.gameId))),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  void _join(AppState state) {
    if (joinCode.text.trim().isEmpty) return;
    state.joinRoom(joinCode.text);
    widget.onEnterRoom();
  }
}

/// Tap-a-tile sheet: choose room size, then Play with AI (bots fill the
/// remaining seats) or Create room (share the code with friends).
class _GameSheet extends StatefulWidget {
  final GameInfo game;
  final void Function(int roomSize, int rounds) onPlayAi;
  final void Function(int roomSize, int rounds) onCreateRoom;
  const _GameSheet({
    required this.game,
    required this.onPlayAi,
    required this.onCreateRoom,
  });

  @override
  State<_GameSheet> createState() => _GameSheetState();
}

class _GameSheetState extends State<_GameSheet> {
  late int roomSize = widget.game.minPlayers;
  int rounds = 5;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final sizes = [for (var n = game.minPlayers; n <= game.maxPlayers; n++) n];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: gameAccent(game.id).withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(game.icon, style: const TextStyle(fontSize: 32)),
              ),
              const SizedBox(width: 14),
              Text(game.name,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 20),
            const Row(children: [
              Icon(Icons.people, color: sky, size: 19),
              SizedBox(width: 6),
              Text('Players',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
            ]),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final n in sizes) ...[
                  Expanded(
                    child: _SizeOption(
                      label: '$n',
                      sublabel: '👤' * (n > 4 ? 4 : n) + (n > 4 ? '+' : ''),
                      selected: roomSize == n,
                      onTap: () => setState(() => roomSize = n),
                    ),
                  ),
                  if (n != sizes.last) const SizedBox(width: 10),
                ],
              ],
            ),
            if (game.id == 'punchline') ...[
              const SizedBox(height: 18),
              const Row(children: [
                Icon(Icons.replay, color: pink, size: 19),
                SizedBox(width: 6),
                Text('Rounds',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
              ]),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final n in [3, 5, 7]) ...[
                    Expanded(
                      child: _SizeOption(
                        label: '$n',
                        sublabel: n == 5 ? '⭐' : '🔁',
                        selected: rounds == n,
                        onTap: () => setState(() => rounds = n),
                      ),
                    ),
                    if (n != 7) const SizedBox(width: 10),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 22),
            Row(children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: roomSize > 2
                      ? 'Play with AI, you plus ${roomSize - 1} bots'
                      : 'Play with AI',
                  child: PressableScale(
                    onTap: () => widget.onPlayAi(roomSize, rounds),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: lime,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(children: [
                        const Text('🤖', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 4),
                        Text(
                            roomSize > 2 ? 'AI ×${roomSize - 1}' : 'Play vs AI',
                            style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w900,
                                fontSize: 15)),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Create room and share code',
                  child: PressableScale(
                    onTap: () => widget.onCreateRoom(roomSize, rounds),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: gameAccent(game.id),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Column(children: [
                        Text('👥', style: TextStyle(fontSize: 34)),
                        SizedBox(height: 4),
                        Text('Friends',
                            style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w900,
                                fontSize: 15)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _SizeOption extends StatelessWidget {
  final String label;
  final String sublabel;
  final bool selected;
  final VoidCallback onTap;
  const _SizeOption({
    required this.label,
    required this.sublabel,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? sky : panel2,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(children: [
            Text(label,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: selected ? Colors.black : Colors.white)),
            Text(sublabel,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.black54 : muted)),
          ]),
        ),
      ),
    );
  }
}
