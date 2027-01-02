import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Reversi (Othello) board renderer. Seat 0 is Black (moves first), seat 1
/// is White. The server sends the board, legal moves for the side to move,
/// scores, and — for animation — `lastMove` + `flipped` (nearest-first)
/// with a `moveSeq` bumped once per move. Own moves render optimistically
/// (see optimistic.dart, which pre-bumps moveSeq), so this widget animates
/// each moveSeq exactly once whether it arrived from a tap or a broadcast,
/// and the server confirmation never replays it.
Widget reversiRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _ReversiBoard(room: room, myUserId: myUserId, sendMove: sendMove);

class _ReversiBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _ReversiBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_ReversiBoard> createState() => _ReversiBoardState();
}

class _ReversiBoardState extends State<_ReversiBoard>
    with SingleTickerProviderStateMixin {
  // Flip wave timing: disc thock on landing, first flip just after, then
  // one disc every 80ms, each flip a 240ms scaleX squash with the colour
  // swapping at the midpoint.
  static const _firstFlipMs = 90;
  static const _staggerMs = 80;
  static const _flipMs = 240;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _placed = null;
          _flipOrder = const [];
        });
        AudioManager.instance.endAnimation('reversi-flip-$hashCode');
      }
    });

  /// Last moveSeq already animated (or adopted on first load / reconnect).
  int _animSeq = 0;
  int? _placed;
  List<int> _flipOrder = const [];
  final List<Timer> _tickTimers = [];

  int _seqOf(Room room) => (room.state?['moveSeq'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    // First load (or rejoin mid-game): adopt the position silently —
    // never replay historical flips or sounds.
    _animSeq = _seqOf(widget.room);
  }

  @override
  void dispose() {
    _cancelTicks();
    AudioManager.instance.endAnimation('reversi-flip-$hashCode');
    _anim.dispose();
    super.dispose();
  }

  void _cancelTicks() {
    for (final t in _tickTimers) {
      t.cancel();
    }
    _tickTimers.clear();
  }

  @override
  void didUpdateWidget(_ReversiBoard old) {
    super.didUpdateWidget(old);
    final seq = _seqOf(widget.room);
    if (old.room.code != widget.room.code || seq < _animSeq) {
      // New room, rematch (seq resets), or optimistic rollback on ERROR:
      // adopt the shown position, stop any wave mid-flight.
      _animSeq = seq;
      _cancelTicks();
      _anim.stop();
      _placed = null;
      _flipOrder = const [];
      AudioManager.instance.endAnimation('reversi-flip-$hashCode');
      return;
    }
    if (seq == _animSeq) return; // server confirm of my optimistic move
    if (seq > _animSeq + 1) {
      _animSeq = seq; // reconnect catch-up jump: no replay
      return;
    }
    _animSeq = seq;
    _startWave(widget.room);
  }

  /// One move arrived (own optimistic tap or opponent broadcast): thock as
  /// the disc lands, then a tick synced to each disc's flip start.
  void _startWave(Room room) {
    final state = room.state;
    final lastMove = (state?['lastMove'] as num?)?.toInt();
    if (lastMove == null) return;
    _placed = lastMove;
    _flipOrder = ((state?['flipped'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toList();
    final totalMs = _flipOrder.isEmpty
        ? 220
        : _firstFlipMs + (_flipOrder.length - 1) * _staggerMs + _flipMs;
    _anim.duration = Duration(milliseconds: totalMs);
    _cancelTicks();
    AudioManager.instance.beginAnimation('reversi-flip-$hashCode');
    AudioManager.instance.play(AudioEvent.discPlace);
    for (var i = 0; i < _flipOrder.length; i++) {
      _tickTimers.add(Timer(
        Duration(milliseconds: _firstFlipMs + i * _staggerMs),
        () => AudioManager.instance.play(AudioEvent.discFlip),
      ));
    }
    _anim.forward(from: 0);
  }

  double get _elapsedMs => _anim.value * (_anim.duration?.inMilliseconds ?? 0);

  /// Flip progress 0..1 for [cell], or null when it is not flipping.
  double? _flipProgress(int cell) {
    final i = _flipOrder.indexOf(cell);
    if (i < 0 || !_anim.isAnimating) return null;
    final t = (_elapsedMs - (_firstFlipMs + i * _staggerMs)) / _flipMs;
    return t.clamp(0.0, 1.0);
  }

  Widget _disc(int colour, {double scaleX = 1, double scale = 1}) {
    final black = colour == 1;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(scaleX * scale, scale, 1),
      child: FractionallySizedBox(
        widthFactor: 0.84,
        heightFactor: 0.84,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.35, -0.45),
              radius: 0.95,
              colors: black
                  ? const [
                      Color(0xFF565E6E),
                      Color(0xFF1B1E26),
                      Color(0xFF050607)
                    ]
                  : const [
                      Color(0xFFFFFFFF),
                      Color(0xFFE9EDF3),
                      Color(0xFFB7BFCB)
                    ],
              stops: const [0, 0.55, 1],
            ),
            border: Border.all(
              color: black
                  ? Colors.white.withValues(alpha: 0.22)
                  : Colors.black.withValues(alpha: 0.18),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 3,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: FractionallySizedBox(
            widthFactor: 0.66,
            heightFactor: 0.66,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: black
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.10),
                  width: 1.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _scoreChip(int seat, int score, bool isTurn) {
    final room = widget.room;
    final seatInfo = seat < room.seats.length ? room.seats[seat] : null;
    final accent = context.pal.fg(emerald);
    // Fixed height + fixed count slot: turn/score changes only recolour,
    // they never shift the board.
    return Container(
      key: Key('reversi-score-$seat'),
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isTurn
            ? emerald.withValues(alpha: context.pal.light ? 0.20 : 0.16)
            : context.pal.panel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isTurn ? accent : context.pal.border,
          width: 2,
        ),
      ),
      child: Row(children: [
        if (seatInfo != null)
          avatar(seatInfo.displayName, seatInfo.avatarColor,
              radius: 13, config: seatInfo.avatar),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            seatInfo?.displayName ?? '?',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: isTurn ? context.pal.ink : context.pal.muted,
            ),
          ),
        ),
        SizedBox(
          width: 26,
          height: 26,
          child: _disc(seat + 1),
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$score',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final board = ((state['board'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toList();
    final scores = ((state['scores'] as List?) ?? [0, 0])
        .map((e) => (e as num).toInt())
        .toList();
    final legal = ((state['legalMoves'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toSet();
    final finished = state['finished'] == true || room.isFinished;
    final mySeat = room.seatOf(widget.myUserId);
    final myTurn = !finished && room.isMyTurn(widget.myUserId);
    final turnSeat = (state['turn'] as num?)?.toInt() ?? 0;
    final lastMove = (state['lastMove'] as num?)?.toInt();
    final light = context.pal.light;

    // Me on the left, rival on the right (spectators see seat order);
    // the disc in each chip says who is Black/White after a rematch swap.
    final leftSeat = mySeat >= 0 ? mySeat : 0;
    final rightSeat = 1 - leftSeat;

    final status = finished
        ? (scores.length == 2 && scores[0] == scores[1]
            ? 'Draw 🤝'
            : '🏆 ${scores.isEmpty ? '' : scores.reduce(math.max)}–'
                '${scores.isEmpty ? '' : scores.reduce(math.min)}')
        : myTurn
            ? (state['passed'] == true ? 'Go again 🔁' : 'Your move')
            : (room.seats.any((s) => s.bot && s.id != widget.myUserId)
                ? '🤖 thinking…'
                : 'Waiting…');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
              child: _scoreChip(
                  leftSeat,
                  leftSeat < scores.length ? scores[leftSeat] : 0,
                  !finished && turnSeat == leftSeat)),
          const SizedBox(width: 8),
          Expanded(
              child: _scoreChip(
                  rightSeat,
                  rightSeat < scores.length ? scores[rightSeat] : 0,
                  !finished && turnSeat == rightSeat)),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: light
                  ? const [Color(0xFF2FA85C), Color(0xFF1C7A40)]
                  : const [Color(0xFF176B41), Color(0xFF0B4426)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: emerald.withValues(alpha: light ? 0.55 : 0.35),
                width: 1.6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: light ? 0.18 : 0.45),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8, crossAxisSpacing: 2, mainAxisSpacing: 2),
                itemCount: 64,
                itemBuilder: (_, i) {
                  final disc = i < board.length ? board[i] : 0;
                  final isLegal = myTurn && legal.contains(i);
                  final flip = _flipProgress(i);
                  // Before the squash midpoint the disc still shows its
                  // old colour; it swaps exactly at the narrowest point.
                  final shownColour = (flip != null && flip < 0.5 && disc != 0)
                      ? 3 - disc
                      : disc;
                  final scaleX = flip == null
                      ? 1.0
                      : math.max(0.08, 1 - math.sin(math.pi * flip) * 0.92);
                  var scale = 1.0;
                  if (_placed == i && _anim.isAnimating) {
                    final t = (_elapsedMs / 180).clamp(0.0, 1.0);
                    scale = 0.45 + 0.55 * Curves.easeOutBack.transform(t);
                  }
                  return Semantics(
                    button: isLegal,
                    label: isLegal
                        ? 'Play row ${i ~/ 8 + 1} column ${i % 8 + 1}'
                        : null,
                    child: GestureDetector(
                      key: Key('reversi-cell-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap:
                          isLegal ? () => widget.sendMove({'cell': i}) : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color: ((i ~/ 8 + i % 8).isEven
                                  ? Colors.white
                                  : Colors.black)
                              .withValues(alpha: light ? 0.09 : 0.055),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (disc != 0)
                              KeyedSubtree(
                                key: Key('reversi-disc-$i'),
                                child: _disc(shownColour,
                                    scaleX: scaleX, scale: scale),
                              ),
                            if (disc != 0 && lastMove == i)
                              FractionallySizedBox(
                                widthFactor: 0.96,
                                heightFactor: 0.96,
                                child: Container(
                                  key: const Key('reversi-last-move'),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: gold, width: 2.4),
                                  ),
                                ),
                              ),
                            if (isLegal)
                              FractionallySizedBox(
                                widthFactor: 0.34,
                                heightFactor: 0.34,
                                child: Container(
                                  key: Key('reversi-legal-$i'),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: (mySeat == 0
                                            ? Colors.black
                                            : Colors.white)
                                        .withValues(alpha: 0.62),
                                    border: Border.all(
                                      color: (mySeat == 0
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.45),
                                      width: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 20,
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: myTurn ? context.pal.fg(emerald) : context.pal.muted,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
