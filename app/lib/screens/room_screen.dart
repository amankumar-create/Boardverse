import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../games/renderers.dart';
import '../theme.dart';

class RoomScreen extends StatefulWidget {
  final VoidCallback onLeave;
  const RoomScreen({super.key, required this.onLeave});
  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  final chatInput = TextEditingController();
  final chatScroll = ScrollController();
  int _seenChatCount = 0;

  @override
  void dispose() {
    chatInput.dispose();
    chatScroll.dispose();
    super.dispose();
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (chatScroll.hasClients) {
        chatScroll.animateTo(chatScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final room = state.currentRoom;
    final me = state.me!;

    if (room == null) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: lime),
          SizedBox(height: 14),
          Text('Entering room…', style: TextStyle(color: muted)),
        ]),
      );
    }

    if (state.chat.length != _seenChatCount) {
      _seenChatCount = state.chat.length;
      _scrollChatToBottom();
    }
    final renderer = gameRenderers[room.gameId] ?? unknownGameRenderer;
    final iAmHost = room.hostId == me.id;
    final winnerSeat = room.winnerId == null
        ? null
        : room.seats.where((s) => s.id == room.winnerId).firstOrNull;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          Expanded(
            child: Text(room.gameName,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          ),
          OutlinedButton(
            onPressed: () {
              state.leaveRoom();
              widget.onLeave();
            },
            child: const Text('← Leave'),
          ),
        ]),
        const SizedBox(height: 4),
        RichText(
          text: TextSpan(
            style: const TextStyle(color: muted),
            children: [
              const TextSpan(text: 'Room code: '),
              TextSpan(
                  text: room.code,
                  style: const TextStyle(
                      color: lime,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                      fontSize: 16)),
              const TextSpan(text: ' — share it so friends can join.'),
            ],
          ),
        ),
        if (!state.wsConnected) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF2A1A00),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFFB020)),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Color(0xFFFFB020))),
              SizedBox(width: 8),
              Text('Reconnecting… chat will send once you are back.',
                  style: TextStyle(color: Color(0xFFFFB020))),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: room.seats.map((seat) {
            final isTurn = room.isPlaying && room.currentPlayerId == seat.id;
            final seatIndex = room.seatOf(seat.id);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: panel,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                    color: isTurn ? lime : borderColor, width: isTurn ? 2 : 1),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            seatColors[seatIndex % seatColors.length])),
                const SizedBox(width: 7),
                Text(seat.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(width: 7),
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: seat.online ? lime : Colors.grey)),
              ]),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (room.isWaiting) ...[
          Text(
              'Waiting for players (${room.seats.length}/${room.maxPlayers}, need ${room.minPlayers} to start)…',
              style: const TextStyle(color: muted)),
          const SizedBox(height: 10),
          if (iAmHost)
            FilledButton(
              onPressed:
                  room.seats.length >= room.minPlayers ? state.startGame : null,
              child: const Text('▶ Start game'),
            )
          else
            const Text('Waiting for the host to start…',
                style: TextStyle(color: muted)),
        ],
        if (room.isFinished)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(
                  winnerSeat == null
                      ? '🤝 It\'s a draw!'
                      : winnerSeat.id == me.id
                          ? '🏆 You win! +100 pts'
                          : '🏆 ${winnerSeat.displayName} wins',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w900, color: lime),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    state.leaveRoom();
                    widget.onLeave();
                  },
                  child: const Text('Back to lobby'),
                ),
              ]),
            ),
          ),
        if (room.state != null) ...[
          if (room.lastEvent.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(room.lastEvent,
                  style: const TextStyle(
                      color: lime, fontWeight: FontWeight.w700)),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: renderer(context, room, me.id, state.sendMove),
          ),
        ],
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Room chat',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 180,
                  child: state.chat.isEmpty
                      ? const Align(
                          alignment: Alignment.topLeft,
                          child: Text('No messages yet. Say gg 👋',
                              style: TextStyle(color: muted)))
                      : ListView.builder(
                          controller: chatScroll,
                          itemCount: state.chat.length,
                          itemBuilder: (context, i) {
                            final m = state.chat[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: RichText(
                                text: TextSpan(children: [
                                  TextSpan(
                                      text: '${m.fromName}: ',
                                      style: const TextStyle(
                                          color: lime,
                                          fontWeight: FontWeight.w800)),
                                  TextSpan(
                                      text: m.text,
                                      style: m.pending
                                          ? const TextStyle(color: muted)
                                          : null),
                                  if (m.pending)
                                    const TextSpan(
                                        text: '  (sending…)',
                                        style: TextStyle(
                                            color: muted, fontSize: 11)),
                                ]),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: chatInput,
                      maxLength: 500,
                      decoration: const InputDecoration(
                          hintText: 'Say something…', counterText: ''),
                      onSubmitted: (_) => _sendChat(state),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                      onPressed: () => _sendChat(state),
                      child: const Text('Send')),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _sendChat(AppState state) {
    state.sendChat(chatInput.text);
    chatInput.clear();
  }
}
