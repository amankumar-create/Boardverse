import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../games/renderers.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/chat_bubble.dart';
import 'profile_sheet.dart';

/// Game room: the board owns the screen. One slim header row (game name,
/// room code, Leave), one compact player-chip row, the game filling all
/// remaining height, and chat as a collapsed bar pinned to the bottom that
/// expands upward on tap. Same shell for every game renderer.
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
  int _unread = 0;
  bool _canSend = false;
  bool _chatExpanded = false;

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
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _setChatExpanded(bool expanded) {
    if (_chatExpanded == expanded) return;
    setState(() {
      _chatExpanded = expanded;
      if (expanded) _unread = 0;
    });
    if (expanded) {
      // Scroll once the expand animation has given the list its height.
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted && _chatExpanded) _scrollChatToBottom();
      });
    }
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

    // Track arrivals for the collapsed-chat unread badge / auto-scroll.
    if (state.chat.length > _seenChatCount) {
      final fresh = state.chat.sublist(_seenChatCount);
      if (_chatExpanded) {
        _scrollChatToBottom();
      } else {
        _unread += fresh.where((m) => m.fromId != me.id).length;
      }
      _seenChatCount = state.chat.length;
    } else if (state.chat.length < _seenChatCount) {
      _seenChatCount = state.chat.length; // chat cleared (room switch)
      _unread = 0;
    }

    final renderer = gameRenderers[room.gameId] ?? unknownGameRenderer;
    final iAmHost = room.hostId == me.id;
    final winnerSeat = room.winnerId == null
        ? null
        : room.seats.where((s) => s.id == room.winnerId).firstOrNull;

    return SafeArea(
      bottom: false, // the chat bar handles the bottom inset itself
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(state, room),
          _playerChips(room),
          if (!state.wsConnected) _reconnectBanner(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Board as large as the space allows: width-driven on
                // phones, height-capped on wide screens so it never
                // overflows (renderer chrome like captured rows/status
                // needs roughly 100px beyond the square board itself).
                final maxBoardWidth = math
                    .min(constraints.maxWidth - 16,
                        math.max(280.0, constraints.maxHeight - 100))
                    .clamp(0.0, 680.0);
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(
                      child: SizedBox(
                        width: maxBoardWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (room.isWaiting) ...[
                              Text('⏳ ${room.seats.length}/${room.maxPlayers}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: orange,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900)),
                              const SizedBox(height: 8),
                              if (iAmHost)
                                FilledButton(
                                  onPressed:
                                      room.seats.length >= room.minPlayers
                                          ? state.startGame
                                          : null,
                                  child: const Text('▶ Start'),
                                )
                              else
                                const Text('⏳',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 22)),
                              const SizedBox(height: 10),
                            ],
                            if (room.isFinished)
                              Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  child: Row(children: [
                                    Expanded(
                                      child: Text(
                                        winnerSeat == null
                                            ? ((room.state?['winners'] as List?)
                                                        ?.isNotEmpty ==
                                                    true
                                                ? '🎉🏆 Joint winners!'
                                                : '🤝 It\'s a draw!')
                                            : winnerSeat.id == me.id
                                                ? '🎉🏆 You win! +100 ⭐'
                                                : '🏆 ${winnerSeat.displayName} wins',
                                        style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w900,
                                            color: lime),
                                      ),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        state.leaveRoom();
                                        widget.onLeave();
                                      },
                                      child: const Text('🏠 Lobby'),
                                    ),
                                  ]),
                                ),
                              ),
                            if (room.state != null) ...[
                              if (room.lastEvent.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(room.lastEvent,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: lime,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700)),
                                ),
                              renderer(context, room, me.id, state.sendMove),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          _chatBar(context, state, me),
        ],
      ),
    );
  }

  /// One slim row: game name, room-code chip, Leave.
  Widget _header(AppState state, Room room) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 2),
      child: Row(children: [
        Flexible(
          child: Text(room.gameName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: gameAccent(room.gameId))),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: gameAccent(room.gameId).withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(room.code,
              style: TextStyle(
                  color: gameAccent(room.gameId),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  fontSize: 12.5)),
        ),
        const Spacer(),
        OutlinedButton(
          onPressed: () {
            state.leaveRoom();
            widget.onLeave();
          },
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          child: const Text('← Leave'),
        ),
      ]),
    );
  }

  /// Players as one horizontally scrolling row of compact chips.
  Widget _playerChips(Room room) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: room.seats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final seat = room.seats[i];
          // Simultaneous-phase games (Punchline) have no single turn.
          final isTurn = room.isPlaying &&
              room.state?['phase'] == null &&
              room.currentPlayerId == seat.id;
          return InkWell(
            onTap: seat.bot ? null : () => openProfile(context, seat.id),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: isTurn
                    ? seatColors[i % seatColors.length]
                    : seatColors[i % seatColors.length].withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                avatar(seat.displayName, seat.avatarColor, radius: 10),
                const SizedBox(width: 3),
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: seatColors[i % seatColors.length])),
                const SizedBox(width: 6),
                Text(seat.displayName,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isTurn ? Colors.black : null)),
                const SizedBox(width: 6),
                Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: seat.online ? lime : Colors.grey)),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _reconnectBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF2A1A00),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFFB020)),
      ),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: Color(0xFFFFB020))),
        SizedBox(width: 8),
        Flexible(
          child: Text('Reconnecting…',
              style: TextStyle(color: Color(0xFFFFB020), fontSize: 13)),
        ),
      ]),
    );
  }

  /// Chat pinned to the bottom: collapsed it's just the input bar (with an
  /// unread badge + last-message hint); tapping the chat icon expands the
  /// history upward, tapping again (or the chevron) collapses it. The
  /// Scaffold resizes for the keyboard, so this bar stays above it and the
  /// board area shrinks/scrolls instead.
  Widget _chatBar(BuildContext context, AppState state, User me) {
    final mq = MediaQuery.of(context);
    // Expanded history height: ~36% of the screen, but never so tall that
    // header + chat overflow the space left above an open keyboard.
    final available = mq.size.height - mq.viewInsets.bottom - mq.padding.top;
    final expandedListHeight = math.min(
        (mq.size.height * 0.36).clamp(200.0, 340.0),
        math.max(140.0, available * 0.5));
    final last = state.chat.isEmpty ? null : state.chat.last;
    final hint = _chatExpanded || last == null
        ? 'Message…'
        : '${last.fromId == me.id ? 'You' : last.fromName}: ${last.text}';

    return Container(
      decoration: const BoxDecoration(
        color: panel,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      padding: EdgeInsets.fromLTRB(8, 6, 8, 8 + mq.padding.bottom),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_chatExpanded) ...[
              Row(children: [
                const Icon(Icons.chat_bubble, size: 17, color: teal),
                const SizedBox(width: 7),
                const Text('Chat',
                    style:
                        TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                const Spacer(),
                IconButton(
                  onPressed: () => _setChatExpanded(false),
                  icon: const Icon(Icons.expand_more, color: muted),
                  tooltip: 'Collapse chat',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 32),
                ),
              ]),
              SizedBox(
                height: expandedListHeight,
                child: state.chat.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.forum_outlined, size: 32, color: muted),
                            SizedBox(height: 8),
                            Text('👋 gg', style: TextStyle(color: muted)),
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
                          return ChatBubble(
                            text: m.text,
                            mine: mine,
                            grouped: grouped,
                            pending: m.pending,
                            at: m.at,
                            fromName: m.fromName,
                            avatarColor: m.avatarColor,
                            onAvatarTap: m.fromId == null
                                ? null
                                : () => openProfile(context, m.fromId!),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: () => _setChatExpanded(!_chatExpanded),
                  tooltip: _chatExpanded ? 'Collapse chat' : 'Open chat',
                  visualDensity: VisualDensity.compact,
                  icon: Badge(
                    isLabelVisible: !_chatExpanded && _unread > 0,
                    backgroundColor: lime,
                    textColor: Colors.black,
                    label: Text(_unread > 9 ? '9+' : '$_unread'),
                    child: Icon(
                      _chatExpanded
                          ? Icons.expand_more
                          : Icons.chat_bubble_outline,
                      color: lime,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: chatInput,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onTap: () => _setChatExpanded(true),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: const TextStyle(color: muted),
                      counterText: '',
                      filled: true,
                      fillColor: panel2,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: borderColor),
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
                  shape:
                      const CircleBorder(side: BorderSide(color: borderColor)),
                  child: IconButton(
                    onPressed: _canSend ? () => _sendChat(state) : null,
                    icon: Icon(Icons.send,
                        size: 19, color: _canSend ? Colors.black : muted),
                    tooltip: 'Send',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _sendChat(AppState state) {
    state.sendChat(chatInput.text);
    chatInput.clear();
  }
}
