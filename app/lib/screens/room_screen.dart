import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../audio/audio_manager.dart';
import '../games/game_tiles.dart';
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
  // Game-end overlay state (per finished match, see _syncEndOverlay).
  String? _endKey;
  bool _endVisible = false;
  bool _endDismissed = false;
  bool _endScheduled = false;
  Timer? _endTimer;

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
    _endTimer?.cancel();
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
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: context.pal.fg(lime)),
          const SizedBox(height: 14),
          Text('Entering room…', style: TextStyle(color: context.pal.muted)),
          const SizedBox(height: 22),
          Semantics(
            button: true,
            label: 'Back',
            child: PressableScale(
              onTap: () {
                state.leaveRoom();
                widget.onLeave();
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(
                  color: context.pal.panel2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.arrow_back_rounded, size: 18),
                  SizedBox(width: 6),
                  Text('Back', style: TextStyle(fontWeight: FontWeight.w900)),
                ]),
              ),
            ),
          ),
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
    _syncEndOverlay(room, me);

    return SafeArea(
      bottom: false, // the chat bar handles the bottom inset itself
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(state, room),
          // Waiting lobby has its own big seat circles; chips would repeat.
          if (!room.isWaiting) _playerChips(room),
          if (!state.wsConnected) _reconnectBanner(),
          Expanded(
            child: Stack(children: [
              room.isWaiting
                  ? _WaitingLobby(
                      room: room,
                      meId: me.id,
                      iAmHost: iAmHost,
                      onStart: state.startGame,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        // Board as large as the space allows: width-driven on
                        // phones, height-capped on wide screens so it never
                        // overflows (renderer chrome like captured rows/status
                        // needs roughly 100px beyond the square board itself).
                        final maxBoardWidth = math
                            .min(constraints.maxWidth - 16,
                                math.max(280.0, constraints.maxHeight - 100))
                            .clamp(0.0, 680.0);
                        if (room.gameId == 'uno' && room.state != null) {
                          // Uno spreads over the full height (seat high,
                          // piles centred, hand low): bound it instead of
                          // scrolling a centred, concentrated column.
                          return Center(
                            child: SizedBox(
                              // Full width: Uno opponent hands hug (and
                              // are cropped by) the screen edges.
                              width: math.min(constraints.maxWidth, 680.0),
                              height: constraints.maxHeight,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (room.isFinished && _endDismissed)
                                    _finishedCard(state, room, me, winnerSeat),
                                  Expanded(
                                    child: renderer(
                                        context, room, me.id, state.sendMove),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                                minHeight: constraints.maxHeight),
                            child: Center(
                              child: SizedBox(
                                width: maxBoardWidth,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (room.isFinished && _endDismissed)
                                      _finishedCard(
                                          state, room, me, winnerSeat),
                                    if (room.state != null) ...[
                                      // Fixed-height event slot: appearing/
                                      // disappearing text must not shift the
                                      // board. Uno hides it (card shows it).
                                      if (room.gameId != 'uno')
                                        SizedBox(
                                          height: 25,
                                          child: room.lastEvent.isEmpty
                                              ? null
                                              : Text(room.lastEvent,
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      color:
                                                          context.pal.fg(lime),
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700)),
                                        ),
                                      renderer(
                                          context, room, me.id, state.sendMove),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
              if (_endVisible && room.isFinished)
                Positioned.fill(child: _gameEndOverlay(state, room, me)),
            ]),
          ),
          _chatBar(context, state, me),
        ],
      ),
    );
  }

  // ---------------------------------------------------------- game end

  /// Winners of a finished match: joint list (Punchline) or single.
  List<String> _winnerIds(Room room) {
    final joint =
        ((room.state?['winners'] as List?) ?? []).map((e) => '$e').toList();
    if (joint.isNotEmpty) return joint;
    return room.winnerId == null ? [] : [room.winnerId!];
  }

  String _endHeadline(Room room, User me) {
    final winners = _winnerIds(room);
    if (winners.isEmpty) return 'Draw 🤝';
    String nameOf(String id) => id == me.id
        ? 'You'
        : room.seats
                .where((s) => s.id == id)
                .map((s) => s.displayName)
                .firstOrNull ??
            'Player';
    if (winners.length == 1) {
      return winners.first == me.id
          ? 'You won 🏆'
          : '${nameOf(winners.first)} won 🏆';
    }
    return '${winners.map(nameOf).join(' & ')} won 🏆';
  }

  /// Show the game-end overlay once the final animation settles
  /// (animation registry + a beat), never instantly on the finished
  /// state. Dismissed stays dismissed for this match; an opponent
  /// rematch request reopens it. A fresh match (rematch) resets.
  void _syncEndOverlay(Room room, User me) {
    if (!room.isFinished) {
      if (_endKey != null) {
        _endKey = null;
        _endVisible = false;
        _endDismissed = false;
        _endScheduled = false;
        _endTimer?.cancel();
      }
      return;
    }
    final key =
        '${room.code}|${room.state?['moveSeq']}|${_winnerIds(room)}|${room.lastEvent}';
    if (key != _endKey) {
      _endKey = key;
      _endVisible = false;
      _endDismissed = false;
      _endScheduled = false;
    }
    if (_endDismissed &&
        room.rematchRequestedBy != null &&
        room.rematchRequestedBy != me.id) {
      _endDismissed = false;
      _endVisible = true;
      return;
    }
    if (_endVisible || _endDismissed || _endScheduled) return;
    _endScheduled = true;
    // Post-frame: the renderer's final flight/slide registers itself
    // during this frame's build; checking earlier would miss it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _endKey != key) return;
      AudioManager.instance.runAfterAnimations(() {
        _endTimer = Timer(const Duration(milliseconds: 350), () {
          if (mounted && _endKey == key && !_endDismissed) {
            setState(() => _endVisible = true);
          }
        });
      });
    });
  }

  bool _showPlayVsAi(Room room, User me) {
    if (room.seats.length > 2) return true; // rematch is 2P-only
    final other = room.seats.where((s) => s.id != me.id).firstOrNull;
    return other != null &&
        !other.bot &&
        (room.rematchDeclinedBy == other.id ||
            room.rematchLeft.contains(other.id));
  }

  void _playVsAi(AppState state, Room room) {
    AudioManager.instance.play(AudioEvent.buttonTap);
    final gameId = room.gameId;
    final size = room.seats.length;
    final rounds = (room.state?['totalRounds'] as num?)?.toInt() ?? 0;
    state.leaveRoom();
    state.createRoom(gameId, vsBot: true, roomSize: size, rounds: rounds);
  }

  /// Generic game-end overlay for every game: dimmed board, centred
  /// card, ✕ dismisses to the finished board (compact card keeps the
  /// same actions reachable). Punchline avatars sort by final
  /// standings with their score; ✕ reveals its detailed FINAL
  /// rankings underneath.
  Widget _gameEndOverlay(AppState state, Room room, User me) {
    final winners = _winnerIds(room).toSet();
    final standings = <String, int>{
      for (final r in ((room.state?['standings'] as List?) ?? []))
        '${(r as Map)['playerId']}': ((r)['score'] as num?)?.toInt() ?? 0
    };
    final seats = [...room.seats];
    if (room.gameId == 'punchline' && standings.isNotEmpty) {
      seats.sort(
          (a, b) => (standings[b.id] ?? 0).compareTo(standings[a.id] ?? 0));
    }
    return GestureDetector(
      key: const ValueKey('game-end-overlay'),
      onTap: _dismissEndOverlay,
      child: Container(
        color: Colors.black.withValues(alpha: 0.55),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: GestureDetector(
          onTap: () {}, // card taps don't dismiss
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutBack,
            builder: (_, t, child) => Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 348),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                decoration: BoxDecoration(
                  color: context.pal.panel,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: const [
                    BoxShadow(color: Color(0x66000000), blurRadius: 24)
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const ValueKey('game-end-close'),
                        icon: const Icon(Icons.close_rounded),
                        tooltip: 'Close',
                        onPressed: _dismissEndOverlay,
                      ),
                    ),
                    Text(_endHeadline(room, me),
                        key: const ValueKey('game-end-headline'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: context.pal.ink)),
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        for (final seat in seats)
                          _endSeat(seat, winners.contains(seat.id),
                              standings[seat.id]),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (room.seats.length == 2) _rematchArea(state, room, me),
                    if (_showPlayVsAi(room, me)) ...[
                      const SizedBox(height: 10),
                      FilledButton(
                        key: const ValueKey('game-end-play-ai'),
                        onPressed: () => _playVsAi(state, room),
                        style: FilledButton.styleFrom(
                            backgroundColor: lime,
                            foregroundColor: Colors.black),
                        child: const Text('▶ Play vs AI'),
                      ),
                    ],
                    const SizedBox(height: 10),
                    OutlinedButton(
                      key: const ValueKey('game-end-leave'),
                      onPressed: () {
                        state.leaveRoom();
                        widget.onLeave();
                      },
                      child: const Text('Leave'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _dismissEndOverlay() {
    if (!_endVisible) return;
    setState(() {
      _endVisible = false;
      _endDismissed = true;
    });
  }

  /// One player in the end card: crown + lime ring for winners,
  /// points earned this match (+100 winner / +10 other humans,
  /// mirroring the backend reward; bots earn none) and career wins.
  Widget _endSeat(Seat seat, bool won, int? punchlineScore) {
    return SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: won ? lime : Colors.transparent, width: 3),
                  boxShadow: won
                      ? [
                          BoxShadow(
                              color: lime.withValues(alpha: 0.55),
                              blurRadius: 14)
                        ]
                      : null,
                ),
                child: avatar(seat.displayName, seat.avatarColor, radius: 26),
              ),
              if (won)
                const Positioned(
                    top: -16,
                    child: Text('👑', style: TextStyle(fontSize: 20))),
            ],
          ),
          const SizedBox(height: 6),
          Text(seat.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: won ? FontWeight.w900 : FontWeight.w700,
                  color: context.pal.ink)),
          if (punchlineScore != null)
            Text('⭐ $punchlineScore',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: context.pal.fg(pink))),
          Text(seat.bot ? '🤖' : (won ? '+100 ⭐' : '+10 ⭐'),
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: won ? context.pal.fg(lime) : context.pal.muted)),
          if (!seat.bot)
            Text('${seat.wins} wins',
                style: TextStyle(fontSize: 11, color: context.pal.muted)),
        ],
      ),
    );
  }

  /// Compact finished-match card shown after the end overlay is
  /// dismissed: result + Lobby + rematch (2P) / Play vs AI.
  Widget _finishedCard(AppState state, Room room, User me, Seat? winnerSeat) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  _endHeadline(room, me),
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: context.pal.fg(lime)),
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
            if (room.seats.length == 2) _rematchArea(state, room, me),
            if (_showPlayVsAi(room, me))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: FilledButton(
                    key: const ValueKey('game-end-play-ai'),
                    onPressed: () => _playVsAi(state, room),
                    style: FilledButton.styleFrom(
                        backgroundColor: lime, foregroundColor: Colors.black),
                    child: const Text('▶ Play vs AI'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// One slim row: game name, room-code pill, Leave. Code pill and Leave
  /// share one fixed height and centre line so they sit flush together.
  Widget _header(AppState state, Room room) {
    final accent = gameAccent(room.gameId);
    // Explicit full width + symmetric 16px insets: title flush left,
    // Leave flush right. (Flexible+Spacer previously left a visibly
    // larger gap on the right on device.)
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: SizedBox(
        width: double.infinity,
        height: 44,
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Row(children: [
              Flexible(
                child: Text(room.gameName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: context.pal.fg(accent),
                        height: 1)),
              ),
              const SizedBox(width: 8),
              Container(
                height: 36,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(room.code,
                    style: TextStyle(
                        color: context.pal.fg(accent),
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                        fontSize: 12.5,
                        height: 1)),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () {
              state.leaveRoom();
              widget.onLeave();
            },
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Leave'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 36),
              maximumSize: const Size(double.infinity, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.center,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999)),
              textStyle: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, height: 1),
            ),
          ),
        ]),
      ),
    );
  }

  /// Rematch row inside the finished card (2-seat rooms only). States:
  /// idle -> 🔁 Rematch; I asked -> waiting + cancel; they asked ->
  /// Accept/Decline prompt; they declined or left -> muted note.
  /// Vs a bot the tap restarts instantly (server auto-accepts).
  Widget _rematchArea(AppState state, Room room, User me) {
    final other = room.seats
        .firstWhere((s) => s.id != me.id, orElse: () => room.seats.first);
    final accent = gameAccent(room.gameId);
    Widget note(String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: context.pal.muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w700)),
        );
    if (room.rematchRequestedBy == other.id && !other.bot) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(children: [
          Text('🔁 ${other.displayName} wants a rematch!',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: context.pal.fg(accent))),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            FilledButton(
              onPressed: () {
                AudioManager.instance.play(AudioEvent.buttonTap);
                state.rematch('accept');
              },
              style: FilledButton.styleFrom(
                  backgroundColor: lime, foregroundColor: Colors.black),
              child: const Text('✅ Accept'),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () {
                AudioManager.instance.play(AudioEvent.buttonTap);
                state.rematch('decline');
              },
              child: const Text('✕ Decline'),
            ),
          ]),
        ]),
      );
    }
    if (!other.bot && room.rematchLeft.contains(other.id)) {
      return note('👋 ${other.displayName} left');
    }
    if (room.rematchRequestedBy == me.id) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(
            child: Text('⏳ Waiting for ${other.displayName}…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: context.pal.muted,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () {
              AudioManager.instance.play(AudioEvent.buttonTap);
              state.rematch('decline');
            },
            child: const Text('✕ Cancel'),
          ),
        ]),
      );
    }
    if (!other.bot && room.rematchDeclinedBy == other.id) {
      return note('🙅 ${other.displayName} declined the rematch');
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Center(
        child: FilledButton(
          onPressed: () {
            AudioManager.instance.play(AudioEvent.buttonTap);
            state.rematch('request');
          },
          style: FilledButton.styleFrom(
              backgroundColor: accent, foregroundColor: Colors.black),
          child: const Text('🔁 Rematch'),
        ),
      ),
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
        color: context.pal.warnBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.pal.fg(const Color(0xFFFFB020))),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.pal.fg(const Color(0xFFFFB020)))),
        const SizedBox(width: 8),
        Flexible(
          child: Text('Reconnecting…',
              style: TextStyle(
                  color: context.pal.fg(const Color(0xFFFFB020)),
                  fontSize: 13)),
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
      decoration: BoxDecoration(
        color: context.pal.panel,
        border: Border(top: BorderSide(color: context.pal.border)),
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
                Icon(Icons.chat_bubble, size: 17, color: context.pal.fg(teal)),
                const SizedBox(width: 7),
                const Text('Chat',
                    style:
                        TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                const Spacer(),
                IconButton(
                  onPressed: () => _setChatExpanded(false),
                  icon: Icon(Icons.expand_more, color: context.pal.muted),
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
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.forum_outlined,
                                size: 32, color: context.pal.muted),
                            const SizedBox(height: 8),
                            Text('👋 gg',
                                style: TextStyle(color: context.pal.muted)),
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
                      color: context.pal.fg(lime),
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
                      hintStyle: TextStyle(color: context.pal.muted),
                      counterText: '',
                      filled: true,
                      fillColor: context.pal.panel2,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: context.pal.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: context.pal.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(color: context.pal.fg(lime)),
                      ),
                    ),
                    onSubmitted: (_) => _sendChat(state),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: _canSend ? lime : context.pal.panel2,
                  shape:
                      CircleBorder(side: BorderSide(color: context.pal.border)),
                  child: IconButton(
                    onPressed: _canSend ? () => _sendChat(state) : null,
                    icon: Icon(Icons.send,
                        size: 19,
                        color: _canSend ? Colors.black : context.pal.muted),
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

/// Playful waiting lobby: the game's vector art centre stage, big seat
/// circles (filled = player, dashed pulsing = empty), a big tappable room
/// code to copy/share, and a round Start button for the host once enough
/// players are seated. Minimal text — the screen's one job is getting
/// friends in.
class _WaitingLobby extends StatefulWidget {
  final Room room;
  final String meId;
  final bool iAmHost;
  final VoidCallback onStart;
  const _WaitingLobby({
    required this.room,
    required this.meId,
    required this.iAmHost,
    required this.onStart,
  });

  @override
  State<_WaitingLobby> createState() => _WaitingLobbyState();
}

class _WaitingLobbyState extends State<_WaitingLobby>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.room.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final accent = gameAccent(room.gameId);
    return PlayfulBackground(
      accent: accent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final artSize =
              math.min(constraints.maxWidth * 0.58, 230.0).clamp(150.0, 230.0);
          return SingleChildScrollView(
            child: ConstrainedBox(
              // minWidth matters: without it the box shrink-wraps to the
              // widest child (the art blob) and the whole column hugs the
              // left edge instead of centring in the viewport.
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
                minWidth: constraints.maxWidth,
              ),
              child: Center(
                child: ConstrainedBox(
                  // Cap the column on desktop so seats wrap into a tidy
                  // centred block instead of one very long row.
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        KeyedSubtree(
                          key: const ValueKey('waiting-art'),
                          child: _artBlob(room, accent, artSize),
                        ),
                        const SizedBox(height: 22),
                        KeyedSubtree(
                          key: const ValueKey('waiting-seats'),
                          child: _seats(room, accent),
                        ),
                        const SizedBox(height: 24),
                        KeyedSubtree(
                          key: const ValueKey('waiting-code'),
                          child: _codePill(room, accent),
                        ),
                        const SizedBox(height: 26),
                        KeyedSubtree(
                          key: const ValueKey('waiting-start'),
                          child: _startArea(room, accent),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Game artwork in a rounded blob with accent glow, gently floating.
  Widget _artBlob(Room room, Color accent, double size) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final float = math.sin(_pulse.value * math.pi * 2) * 4;
        return Transform.translate(offset: Offset(0, float), child: child);
      },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          border: Border.all(color: accent.withValues(alpha: 0.65), width: 2.5),
          boxShadow: [
            BoxShadow(
                color: accent.withValues(alpha: 0.35),
                blurRadius: 42,
                spreadRadius: 2),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(38),
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(
                painter:
                    gameTilePainter(room.gameId, light: context.pal.light)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.62, 1.0],
                  colors: [Colors.transparent, Color(0xB3000000)],
                ),
              ),
            ),
            Positioned(
              right: 14,
              bottom: 11,
              child: Text(room.gameName,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
            ),
          ]),
        ),
      ),
    );
  }

  /// Capacity slots as big circles: seated players filled, empty seats
  /// dashed and pulsing. Wraps for 8-player Punchline.
  Widget _seats(Room room, Color accent) {
    final capacity = math.max(room.maxPlayers, room.seats.length);
    return Wrap(
      alignment: WrapAlignment.center,
      runAlignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 14,
      runSpacing: 14,
      children: [
        for (var i = 0; i < capacity; i++)
          if (i < room.seats.length)
            _filledSeat(room, room.seats[i], accent)
          else
            _emptySeat(accent, i),
      ],
    );
  }

  Widget _filledSeat(Room room, Seat seat, Color accent) {
    final isHost = seat.id == room.hostId;
    final isMe = seat.id == widget.meId;
    return Semantics(
      explicitChildNodes: true,
      button: !seat.bot,
      label: '${seat.displayName}${isHost ? ', host' : ''}'
          '${isMe ? ', you' : ''}',
      child: PressableScale(
        onTap: seat.bot ? null : () => openProfile(context, seat.id),
        child: SizedBox(
          width: 74,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: accent.withValues(alpha: isMe ? 0.55 : 0.25),
                        blurRadius: 18),
                  ],
                ),
                child: avatar(seat.displayName, seat.avatarColor, radius: 30),
              ),
              if (isHost)
                Positioned(
                  top: -9,
                  right: -6,
                  child: Transform.rotate(
                    angle: 0.35,
                    child: const Text('👑', style: TextStyle(fontSize: 20)),
                  ),
                ),
              Positioned(
                bottom: 2,
                right: 2,
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: seat.online ? lime : Colors.grey,
                    border: Border.all(color: context.pal.base, width: 2.5),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Text(
              seat.bot ? '🤖 ${seat.displayName}' : seat.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: isMe ? context.pal.fg(accent) : null),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _emptySeat(Color accent, int index) {
    return Semantics(
      explicitChildNodes: true,
      label: 'Empty seat',
      child: SizedBox(
        width: 74,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              // Each empty seat pulses slightly out of phase.
              final t = math.sin((_pulse.value + index * 0.13) * math.pi * 2);
              return Transform.scale(scale: 1 + t * 0.045, child: child);
            },
            child: SizedBox(
              width: 64,
              height: 64,
              child: CustomPaint(
                painter: _DashedCirclePainter(
                    context.pal.fg(accent).withValues(alpha: 0.55)),
                child: Icon(Icons.add,
                    size: 26,
                    color: context.pal.fg(accent).withValues(alpha: 0.8)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('···',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: context.pal.muted)),
        ]),
      ),
    );
  }

  /// The room code, big — tap to copy. The waiting screen's main job.
  Widget _codePill(Room room, Color accent) {
    return Semantics(
      explicitChildNodes: true,
      button: true,
      label: 'Copy room code ${room.code}',
      child: PressableScale(
        onTap: _copyCode,
        child: Container(
          padding: const EdgeInsets.fromLTRB(26, 13, 18, 13),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border:
                Border.all(color: accent.withValues(alpha: 0.5), width: 1.6),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(room.code,
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                    color: context.pal.fg(accent))),
            const SizedBox(width: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                _copied ? Icons.check_circle : Icons.copy_rounded,
                key: ValueKey(_copied),
                size: 24,
                color: context.pal.fg(_copied ? lime : accent),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _startArea(Room room, Color accent) {
    final seated = room.seats.length;
    final enough = seated >= room.minPlayers;
    if (!widget.iAmHost) {
      // Guests: bouncing dots, no disabled belt.
      return Semantics(
        explicitChildNodes: true,
        label: 'Waiting for host to start',
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 9),
                Transform.translate(
                  offset: Offset(
                      0,
                      -math.max(
                              0.0,
                              math.sin(
                                  (_pulse.value - i * 0.16) * math.pi * 2)) *
                          9),
                  child: Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: candy[i * 2]),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (!enough) {
      // Host, still short: clean muted Start pill (play + Start only —
      // the seat circles above already show who's missing).
      final needed = room.minPlayers - seated;
      return Semantics(
        explicitChildNodes: true,
        label: 'Waiting for $needed more '
            '${needed == 1 ? 'player' : 'players'}',
        child: Container(
          padding: const EdgeInsets.fromLTRB(30, 16, 36, 16),
          decoration: BoxDecoration(
            color: context.pal.panel2,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.play_arrow_rounded,
                size: 30, color: context.pal.muted.withValues(alpha: 0.6)),
            const SizedBox(width: 8),
            Text('Start',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: context.pal.muted.withValues(alpha: 0.6))),
          ]),
        ),
      );
    }
    // Host + enough players: big round Start with a soft pulse glow.
    return Semantics(
      explicitChildNodes: true,
      button: true,
      label: 'Start game',
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final glow = 0.35 + 0.2 * math.sin(_pulse.value * math.pi * 2);
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                    color: lime.withValues(alpha: glow),
                    blurRadius: 30,
                    spreadRadius: 1),
              ],
            ),
            child: child,
          );
        },
        child: PressableScale(
          onTap: () {
            AudioManager.instance.play(AudioEvent.buttonTap);
            widget.onStart();
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(30, 16, 36, 16),
            decoration: BoxDecoration(
              color: lime,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.play_arrow_rounded, size: 30, color: Colors.black),
              SizedBox(width: 8),
              Text('Start',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: Colors.black)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Dashed circle outline for empty seats.
class _DashedCirclePainter extends CustomPainter {
  final Color color;
  const _DashedCirclePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final rect = Offset.zero & size;
    const dashes = 14;
    for (var i = 0; i < dashes; i++) {
      final start = (i / dashes) * math.pi * 2;
      canvas.drawArc(
          rect.deflate(2), start, math.pi * 2 / dashes * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter old) => old.color != color;
}
