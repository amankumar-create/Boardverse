import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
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
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return RefreshIndicator(
      onRefresh: state.refreshLobby,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Pick your game',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          if (state.games.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: lime)),
            ),
          ...state.games.map((game) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(game.icon, style: const TextStyle(fontSize: 34)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(game.name,
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900)),
                              Text(
                                  '${game.minPlayers}–${game.maxPlayers} players',
                                  style: const TextStyle(
                                      color: lime,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12)),
                            ],
                          ),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Text(game.description,
                          style: const TextStyle(color: muted)),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              state.createRoom(game.id, vsBot: true);
                              widget.onEnterRoom();
                            },
                            child: const Text('🤖 Quick play vs Bot'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              state.createRoom(game.id, vsBot: false);
                              widget.onEnterRoom();
                            },
                            child: const Text('👥 Create room'),
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Join a room',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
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
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  if (state.openRooms.isEmpty)
                    const Text('No open rooms right now — create one above.',
                        style: TextStyle(color: muted)),
                  ...state.openRooms.map((room) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Text('🎲',
                            style: TextStyle(fontSize: 22)),
                        title: Text(
                            '${room.gameName} • ${room.code}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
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
      ),
    );
  }
}
