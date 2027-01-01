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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Pick your game',
                  style:
                      TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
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
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Join a room',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: joinCode,
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 6,
                            decoration: const InputDecoration(
                                labelText: 'Room code', counterText: ''),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: () {
                            if (joinCode.text.trim().isEmpty) return;
                            state.joinRoom(joinCode.text);
                            widget.onEnterRoom();
                          },
                          child: const Text('Join'),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      const Text('Open rooms (live)',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      if (state.openRooms.isEmpty)
                        const Text('No open rooms right now — create one above.',
                            style: TextStyle(color: muted)),
                      ...state.openRooms.map((room) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Text('🎲',
                                style: TextStyle(fontSize: 22)),
                            title: Text('${room.gameName} • ${room.code}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            subtitle: Text(
                                '${room.seats.length}/${room.maxPlayers} players • host ${room.seats.isEmpty ? '' : room.seats.first.displayName}',
                                style: const TextStyle(color: muted)),
                            trailing: FilledButton(
                              onPressed: () {
                                state.joinRoom(room.code);
                                widget.onEnterRoom();
                              },
                              child: const Text('Join'),
                            ),
                          )),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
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
    final sizes = [
      for (var n = game.minPlayers; n <= game.maxPlayers; n++) n
    ];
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
              Expanded(
                child: Text(game.name,
                    style: const TextStyle(
                        fontSize: 21, fontWeight: FontWeight.w900)),
              ),
              Text(
                game.minPlayers == game.maxPlayers
                    ? '${game.minPlayers} players'
                    : '${game.minPlayers}–${game.maxPlayers} players',
                style: const TextStyle(
                    color: lime, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ]),
            const SizedBox(height: 6),
            Text(game.description, style: const TextStyle(color: muted)),
            const SizedBox(height: 18),
            const Text('Room size',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final n in sizes) ...[
                  Expanded(
                    child: _SizeOption(
                      label: '$n',
                      sublabel: n == 2 ? '1v1' : '$n players',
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
              const Text('Rounds',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final n in [3, 5, 7]) ...[
                    Expanded(
                      child: _SizeOption(
                        label: '$n',
                        sublabel: n == 5 ? 'classic' : '$n rounds',
                        selected: rounds == n,
                        onTap: () => setState(() => rounds = n),
                      ),
                    ),
                    if (n != 7) const SizedBox(width: 10),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => widget.onPlayAi(roomSize, rounds),
              icon: const Text('🤖'),
              label: Text(roomSize > 2
                  ? 'Play with AI (you + ${roomSize - 1} bots)'
                  : 'Play with AI'),
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => widget.onCreateRoom(roomSize, rounds),
              icon: const Text('👥'),
              label: const Text('Create room & share code'),
              style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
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
      color: selected ? lime : panel2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? lime : borderColor),
          ),
          child: Column(children: [
            Text(label,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: selected ? Colors.black : Colors.white)),
            Text(sublabel,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.black54 : muted)),
          ]),
        ),
      ),
    );
  }
}
