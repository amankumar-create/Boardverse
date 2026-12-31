import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../games/renderers.dart';
import '../models.dart';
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
  bool _canSend = false;

  @override
  void initState() {
    super.initState();
    chatInput.addListener(() {
      final can = chatInput.text.trim().isNotEmpty;
      if (can != _canSend) setState(() => _canSend = can);
    });
  }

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
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(children: [
                  Icon(Icons.chat_bubble_outline, size: 18, color: lime),
                  SizedBox(width: 8),
                  Text('Room chat',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: state.chat.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.forum_outlined,
                                  size: 34, color: muted),
                              SizedBox(height: 8),
                              Text('No messages yet — say gg 👋',
                                  style: TextStyle(color: muted)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          controller: chatScroll,
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          itemCount: state.chat.length,
                          itemBuilder: (context, i) {
                            final m = state.chat[i];
                            final mine = m.fromId == me.id;
                            final prev = i > 0 ? state.chat[i - 1] : null;
                            final grouped = prev != null &&
                                prev.fromId == m.fromId &&
                                m.at.difference(prev.at).inMinutes < 5;
                            return _ChatBubble(
                              message: m,
                              mine: mine,
                              grouped: grouped,
                            );
                          },
                        ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: chatInput,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        decoration: InputDecoration(
                          hintText: 'Message…',
                          hintStyle: const TextStyle(color: muted),
                          counterText: '',
                          filled: true,
                          fillColor: panel2,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide:
                                const BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide:
                                const BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: const BorderSide(color: lime),
                          ),
                        ),
                        onSubmitted: (_) => _sendChat(state),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: _canSend ? lime : panel2,
                      shape: const CircleBorder(
                          side: BorderSide(color: borderColor)),
                      child: IconButton(
                        onPressed:
                            _canSend ? () => _sendChat(state) : null,
                        icon: Icon(Icons.send,
                            size: 19,
                            color: _canSend ? Colors.black : muted),
                        tooltip: 'Send',
                      ),
                    ),
                  ],
                ),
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


String _chatTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final min = t.minute.toString().padLeft(2, '0');
  return '$h:$min ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// One chat message: own messages right in lime, others left in a dark
/// bubble with avatar + name (suppressed when grouped with the previous).
class _ChatBubble extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  final bool grouped;
  const _ChatBubble(
      {required this.message, required this.mine, required this.grouped});

  @override
  Widget build(BuildContext context) {
    final maxBubble = MediaQuery.sizeOf(context).width * 0.72;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubble),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? lime : panel2,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine || grouped ? 16 : 4),
          bottomRight: Radius.circular(mine && !grouped ? 4 : 16),
        ),
        border: mine ? null : Border.all(color: borderColor),
      ),
      child: Text(
        message.text,
        style: TextStyle(
          color: mine ? Colors.black : const Color(0xFFF4F7EC),
          fontSize: 14.5,
          height: 1.3,
        ),
      ),
    );
    final meta = Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(_chatTime(message.at),
            style: const TextStyle(color: muted, fontSize: 10.5)),
        if (message.pending) ...[
          const SizedBox(width: 4),
          const Icon(Icons.schedule, size: 11, color: muted),
        ],
      ]),
    );

    return Padding(
      padding: EdgeInsets.only(top: grouped ? 2 : 10),
      child: Row(
        mainAxisAlignment:
            mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            if (grouped)
              const SizedBox(width: 30)
            else
              avatar(message.fromName, message.avatarColor, radius: 15),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Opacity(
              opacity: message.pending ? 0.65 : 1,
              child: Column(
                crossAxisAlignment:
                    mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (!mine && !grouped)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 3),
                      child: Text(message.fromName,
                          style: TextStyle(
                              color: hexColor(message.avatarColor),
                              fontSize: 12,
                              fontWeight: FontWeight.w800)),
                    ),
                  bubble,
                  meta,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
