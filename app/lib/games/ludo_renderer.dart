import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';
import 'dice.dart';

/// Classic Ludo cross board (15x15), drawn with [CustomPainter]; tokens are
/// overlay widgets so they can pulse, be tapped and slide along their path.
///
/// Backend encoding (LudoPlugin): token pos -1 = base, 0..50 = main track,
/// 51..55 = home column, 56 = finished. Absolute track square =
/// (startOffsets[seat] + pos) % 52. Start offsets: 2P [0, 26] (opposite
/// corners, red top-left vs yellow bottom-right), 3P [0, 13, 26],
/// 4P [0, 13, 26, 39] (consecutive corners; yard colours follow seatColors,
/// so 4P order around the board is red/yellow/blue/green).

/// The 52 main-track cells in play order, (col, row) on the 15x15 grid.
/// Index = absolute track square. Starts: 0=(1,6) red, 13=(8,1),
/// 26=(13,8), 39=(6,13). Safe stars at 8, 21, 34, 47 (+ the four starts).
final List<(int, int)> ludoTrackCells = [
  for (var c = 1; c <= 5; c++) (c, 6), // 0-4   left arm top row ->
  for (var r = 5; r >= 0; r--) (6, r), // 5-10  top arm left col ^
  (7, 0), (8, 0), //                     11-12 top row ->
  for (var r = 1; r <= 5; r++) (8, r), // 13-17 top arm right col v
  for (var c = 9; c <= 14; c++) (c, 6), // 18-23 right arm top row ->
  (14, 7), (14, 8), //                    24-25 right column v
  for (var c = 13; c >= 9; c--) (c, 8), // 26-30 right arm bottom row <-
  for (var r = 9; r <= 14; r++) (8, r), // 31-36 bottom arm right col v
  (7, 14), (6, 14), //                    37-38 bottom row <-
  for (var r = 13; r >= 9; r--) (6, r), // 39-43 bottom arm left col ^
  for (var c = 5; c >= 0; c--) (c, 8), //  44-49 left arm bottom row <-
  (0, 7),
  (0, 6), //                      50-51 left column ^ (50 = red home entry)
];

const ludoSafeAbsolute = {0, 8, 13, 21, 26, 34, 39, 47};
const ludoCornerOffsets = [0, 13, 26, 39];

/// Yard top-left (col, row) for a start offset.
(int, int) ludoYardOrigin(int startOffset) => switch (startOffset) {
      0 => (0, 0),
      13 => (9, 0),
      26 => (9, 9),
      _ => (0, 9), // 39
    };

/// Home-column cells for pos 51..55, in order toward the centre.
List<(int, int)> ludoHomeCells(int startOffset) => switch (startOffset) {
      0 => [(1, 7), (2, 7), (3, 7), (4, 7), (5, 7)],
      13 => [(7, 1), (7, 2), (7, 3), (7, 4), (7, 5)],
      26 => [(13, 7), (12, 7), (11, 7), (10, 7), (9, 7)],
      _ => [(7, 13), (7, 12), (7, 11), (7, 10), (7, 9)], // 39
    };

/// Centre of a token in cell units (board is 15x15, cell (c,r) centre is
/// (c+0.5, r+0.5)). Base tokens sit in their yard slots, finished tokens
/// cluster inside their centre triangle.
Offset ludoCellCenter({
  required int startOffset,
  required int tokenIndex,
  required int pos,
}) {
  if (pos < 0) {
    final (ox, oy) = ludoYardOrigin(startOffset);
    const slots = [Offset(2, 2), Offset(4, 2), Offset(2, 4), Offset(4, 4)];
    return Offset(ox + slots[tokenIndex % 4].dx, oy + slots[tokenIndex % 4].dy);
  }
  if (pos <= 50) {
    final (c, r) = ludoTrackCells[(startOffset + pos) % 52];
    return Offset(c + 0.5, r + 0.5);
  }
  if (pos <= 55) {
    final (c, r) = ludoHomeCells(startOffset)[pos - 51];
    return Offset(c + 0.5, r + 0.5);
  }
  // Finished: inside the centre triangle pointing at this player's arm.
  final base = switch (startOffset) {
    0 => const Offset(6.72, 7.5),
    13 => const Offset(7.5, 6.72),
    26 => const Offset(8.28, 7.5),
    _ => const Offset(7.5, 8.28),
  };
  const jitter = [
    Offset(-0.16, -0.16),
    Offset(0.16, -0.16),
    Offset(-0.16, 0.16),
    Offset(0.16, 0.16),
  ];
  return base + jitter[tokenIndex % 4];
}

/// Classic corner colour used for an unused yard (dimmed in the painter).
Color _classicCornerColor(int startOffset) => switch (startOffset) {
      0 => const Color(0xFFFF4747),
      13 => const Color(0xFF35C759),
      26 => const Color(0xFFFFD23F),
      _ => const Color(0xFF3E8BFF),
    };

Widget ludoRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _LudoBoard(room: room, myUserId: myUserId, sendMove: sendMove);

class _LudoBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _LudoBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_LudoBoard> createState() => _LudoBoardState();
}

class _LudoBoardState extends State<_LudoBoard> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650))
    ..repeat(reverse: true);
  late final AnimationController _slide = AnimationController(vsync: this);

  /// Token key 'seat-token' -> path of cell-unit centres being animated.
  Map<String, List<Offset>> _paths = const {};

  // Dice tumble: starts instantly on tap (or on an opponent's roll
  // broadcast), ~1.5s, settles on the server number. Token slides queue
  // behind it so movement never starts before the die lands.
  int _rollSignal = 0;
  int _resultSeq = 0;
  int? _rollResult;
  bool _diceRolling = false;
  Map<String, List<Offset>>? _queuedPaths;
  int _queuedSteps = 0;
  bool _queuedCapture = false;
  int _lastStepSound = -1;

  List<List<int>> get _tokens => (widget.room.state!['tokens'] as List)
      .map((row) => (row as List).map((e) => (e as num).toInt()).toList())
      .toList();

  List<int> get _offsets {
    final raw = widget.room.state!['startOffsets'] as List?;
    if (raw != null && raw.length >= _tokens.length) {
      return raw.map((e) => (e as num).toInt()).toList();
    }
    return [for (var s = 0; s < _tokens.length; s++) s * 13];
  }

  @override
  void dispose() {
    AudioManager.instance.endAnimation('ludo-slide-$hashCode');
    _pulse.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_LudoBoard old) {
    super.didUpdateWidget(old);
    if (old.room.code != widget.room.code) {
      _paths = const {};
      _queuedPaths = null;
      _diceRolling = false;
      _slide.stop();
      return;
    }

    // Fresh-roll detection FIRST, before the token diff: a catch-up
    // broadcast can carry roll + token move together, and the roll
    // must still feed/start the tumble (slide queues behind it).
    // Keyed on the server's monotonic rollSeq — NOT the lastEvent
    // string, which repeats verbatim ("Rolled 6 — choose a token"
    // twice, identical no-legal-move rolls, reconnect replays) and
    // previously left the die tumbling forever with tokens locked.
    final oldSeq = (old.room.state!['rollSeq'] as num?)?.toInt();
    final newSeq = (widget.room.state!['rollSeq'] as num?)?.toInt();
    final event = widget.room.lastEvent;
    final isRollEvent = widget.room.state!['awaitingMove'] == true ||
        event.contains('no legal move') ||
        event.contains('roll again');
    final rollChanged = (oldSeq != null && newSeq != null)
        ? newSeq != oldSeq
        : (isRollEvent && event != old.room.lastEvent);
    if (rollChanged) {
      _rollResult = (widget.room.state!['dice'] as num?)?.toInt();
      _resultSeq++;
      if (!_diceRolling) {
        // Opponent/bot roll (or reconnect catch-up): tumble now.
        // Set the flag synchronously so a token slide in this same
        // update queues behind the die instead of starting instantly.
        _diceRolling = true;
        _rollSignal++;
      }
    }

    final oldTokens = (old.room.state!['tokens'] as List)
        .map((row) => (row as List).map((e) => (e as num).toInt()).toList())
        .toList();
    final newTokens = _tokens;
    if (oldTokens.length != newTokens.length) return;

    // Diff: a normal move changes 1 token (mover), a capture changes 2
    // (mover + victim back to base). Anything else is a reconnect jump.
    final changed = <(int, int, int, int)>[]; // seat, token, from, to
    for (var s = 0; s < newTokens.length; s++) {
      for (var t = 0; t < newTokens[s].length; t++) {
        if (oldTokens[s][t] != newTokens[s][t]) {
          changed.add((s, t, oldTokens[s][t], newTokens[s][t]));
        }
      }
    }
    if (changed.isEmpty) return;
    if (changed.length > 2) return;
    final offsets = _offsets;
    final paths = <String, List<Offset>>{};
    var maxSteps = 0;
    for (final (seat, token, from, to) in changed) {
      Offset at(int pos) => ludoCellCenter(
          startOffset: offsets[seat], tokenIndex: token, pos: pos);
      if (to == -1 && from >= 0) {
        paths['$seat-$token'] = [at(from), at(-1)]; // captured: fly home
        maxSteps = math.max(maxSteps, 3);
      } else if (from == -1 && to == 0) {
        paths['$seat-$token'] = [at(-1), at(0)]; // out of base
        maxSteps = math.max(maxSteps, 2);
      } else if (to > from && to - from <= 6) {
        paths['$seat-$token'] = [for (var p = from; p <= to; p++) at(p)];
        maxSteps = math.max(maxSteps, to - from);
      } else {
        return; // unexpected jump: snap, no animation
      }
    }
    final capture = changed.any((c) => c.$4 == -1 && c.$3 >= 0);
    if (_diceRolling) {
      // Bot/opponent moved while the die is still tumbling: hold the
      // token slide until it settles.
      _queuedPaths = paths;
      _queuedSteps = maxSteps;
      _queuedCapture = capture;
      return;
    }
    _startSlide(paths, maxSteps, capture: capture);
  }

  Offset _animatedCenter(String key, Offset target) {
    final path = _paths[key];
    if (path == null || path.length < 2 || !_slide.isAnimating) return target;
    final t = Curves.easeInOut.transform(_slide.value) * (path.length - 1);
    final i = t.floor().clamp(0, path.length - 2);
    return Offset.lerp(path[i], path[i + 1], t - i)!;
  }

  void _startSlide(Map<String, List<Offset>> paths, int maxSteps,
      {bool capture = false}) {
    _paths = paths;
    _slide.duration = Duration(milliseconds: (maxSteps * 95).clamp(200, 650));
    // Register before the dice animation is released so queued
    // turn/win sounds wait for the slide, not just the die.
    AudioManager.instance.beginAnimation('ludo-slide-$hashCode');
    _lastStepSound = -1;
    void stepSounds() {
      // One click per cell crossed, driven by the slide's own
      // progress — sound and token can never drift apart.
      final step = (_slide.value * maxSteps).floor();
      if (step != _lastStepSound) {
        _lastStepSound = step;
        AudioManager.instance.play(AudioEvent.tokenMove);
      }
    }

    _slide.addListener(stepSounds);
    _slide.forward(from: 0).whenComplete(() {
      _slide.removeListener(stepSounds);
      if (capture) AudioManager.instance.play(AudioEvent.tokenCapture);
      AudioManager.instance.endAnimation('ludo-slide-$hashCode');
      if (mounted) setState(() => _paths = const {});
    });
  }

  void _onDiceRollingChanged(bool rolling) {
    _diceRolling = rolling;
    if (!rolling && _queuedPaths != null && mounted) {
      final paths = _queuedPaths!;
      final steps = _queuedSteps;
      final capture = _queuedCapture;
      _queuedPaths = null;
      _queuedCapture = false;
      // Synchronous: registers the slide animation before the dice
      // releases the audio queue, so turn/win sounds wait for it.
      _startSlide(paths, steps, capture: capture);
    }
    // ALWAYS rebuild: status text, Roll button and token glow/tap are
    // computed from _diceRolling in build(). Previously only the
    // queued-slide path called setState, so after my own roll settled
    // (awaiting token pick, no further broadcast coming) the board
    // stayed on "Rolling…" with tokens locked until some unrelated
    // rebuild happened by. This callback can fire during build
    // (DiceTumbler.didUpdateWidget), so defer only then; a settle from
    // the tumble controller rebuilds immediately, same frame as the
    // land sound.
    if (!mounted) return;
    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final tokens = _tokens;
    final offsets = _offsets;
    final dice = (state['dice'] as num?)?.toInt() ?? 0;
    final awaiting = state['awaitingMove'] == true;
    final movable = ((state['movableTokens'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toSet();
    final myTurn = room.isMyTurn(widget.myUserId);
    final mySeat = room.seatOf(widget.myUserId);
    final currentSeat =
        room.seats.indexWhere((s) => s.id == room.currentPlayerId);

    // Corner colour per start offset: seat colour if occupied, else classic.
    final cornerColors = <int, Color>{
      for (final o in ludoCornerOffsets) o: _classicCornerColor(o),
    };
    final activeOffsets = <int>{};
    for (var s = 0; s < tokens.length; s++) {
      cornerColors[offsets[s]] = seatColors[s % seatColors.length];
      activeOffsets.add(offsets[s]);
    }

    // Group tokens sharing a target cell so they shrink/offset visibly.
    final groups = <String, List<String>>{};
    final centers = <String, Offset>{};
    for (var s = 0; s < tokens.length; s++) {
      for (var t = 0; t < tokens[s].length; t++) {
        final key = '$s-$t';
        final c = ludoCellCenter(
            startOffset: offsets[s], tokenIndex: t, pos: tokens[s][t]);
        centers[key] = c;
        groups
            .putIfAbsent(
                '${c.dx.toStringAsFixed(1)},${c.dy.toStringAsFixed(1)}',
                () => [])
            .add(key);
      }
    }
    const stackOffsets = [
      Offset(-0.19, -0.19),
      Offset(0.19, -0.19),
      Offset(-0.19, 0.19),
      Offset(0.19, 0.19),
      Offset(0, 0),
    ];

    final status = !room.isPlaying
        ? ''
        : _diceRolling
            ? 'Rolling… 🎲'
            : myTurn
                ? (awaiting ? 'Pick a glowing token' : 'Your turn — roll!')
                : '${currentSeat >= 0 ? room.seats[currentSeat].displayName : 'Opponent'} is rolling…';

    return Column(
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final size = constraints.maxWidth;
          final cell = size / 15;

          // Token entries with their on-board (stack-offset) centres.
          // Movable tokens sort last so they render on top of any stack.
          final entries = <({
            int seat,
            int token,
            Offset center,
            Offset displayCenter,
            int stackIndex,
            bool canMove,
          })>[];
          for (var s = 0; s < tokens.length; s++) {
            for (var t = 0; t < tokens[s].length; t++) {
              final c = centers['$s-$t']!;
              final group = groups[
                  '${c.dx.toStringAsFixed(1)},${c.dy.toStringAsFixed(1)}']!;
              final stackIndex = group.length > 1 ? group.indexOf('$s-$t') : -1;
              entries.add((
                seat: s,
                token: t,
                center: c,
                displayCenter: stackIndex >= 0
                    ? c + stackOffsets[stackIndex % stackOffsets.length]
                    : c,
                stackIndex: stackIndex,
                canMove: myTurn &&
                    s == mySeat &&
                    awaiting &&
                    !_diceRolling &&
                    movable.contains(t),
              ));
            }
          }
          entries
              .sort((a, b) => (a.canMove ? 1 : 0).compareTo(b.canMove ? 1 : 0));

          // Board-level tap handling: tokens are IgnorePointer, so an
          // opponent token stacked over mine can never swallow the tap.
          // A tap within ~1 cell of a movable token moves the nearest one.
          void onBoardTap(TapUpDetails details) {
            if (!myTurn || !awaiting) return;
            final tap = details.localPosition / cell; // in cell units
            ({int token, double dist})? best;
            for (final e in entries) {
              if (!e.canMove) continue;
              final dist = (tap - e.displayCenter).distance;
              if (dist <= 1.0 && (best == null || dist < best.dist)) {
                best = (token: e.token, dist: dist);
              }
            }
            if (best != null) {
              widget.sendMove({'action': 'move', 'token': best.token});
            }
          }

          return SizedBox(
            width: size,
            height: size,
            child: GestureDetector(
              key: const ValueKey('ludo-board'),
              behavior: HitTestBehavior.opaque,
              onTapUp: onBoardTap,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  CustomPaint(
                    size: Size(size, size),
                    painter: _LudoBoardPainter(
                        cornerColors: cornerColors,
                        activeOffsets: activeOffsets,
                        light: context.pal.light),
                  ),
                  AnimatedBuilder(
                    animation: Listenable.merge([_pulse, _slide]),
                    builder: (context, _) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final e in entries)
                          _tokenWidget(
                            seat: e.seat,
                            token: e.token,
                            cell: cell,
                            center: _animatedCenter(
                                '${e.seat}-${e.token}', e.center),
                            stackIndex: e.stackIndex,
                            stackOffset: stackOffsets,
                            canMove: e.canMove,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 10),
        Row(
          children: [
            DiceTumbler(
              value: dice,
              rollSignal: _rollSignal,
              result: _rollResult,
              resultSeq: _resultSeq,
              size: 46,
              onRollingChanged: _onDiceRollingChanged,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Row(children: [
                if (currentSeat >= 0) ...[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: seatColors[currentSeat % seatColors.length],
                      border: Border.all(color: context.pal.base, width: 1.5),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color:
                              myTurn ? context.pal.fg(lime) : context.pal.muted,
                          fontWeight: FontWeight.w700,
                          fontSize: 14)),
                ),
              ]),
            ),
            FilledButton(
              onPressed: (myTurn && !awaiting && !_diceRolling)
                  ? () {
                      // Tumble starts this frame; server number lands
                      // during the ~1.5s roll.
                      setState(() {
                        _rollResult = null;
                        _diceRolling = true;
                        _rollSignal++;
                      });
                      widget.sendMove({'action': 'roll'});
                    }
                  : null,
              child: Text(_diceRolling
                  ? 'Rolling…'
                  : awaiting && myTurn
                      ? 'Pick token'
                      : 'Roll dice'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tokenWidget({
    required int seat,
    required int token,
    required double cell,
    required Offset center,
    required int stackIndex,
    required List<Offset> stackOffset,
    required bool canMove,
  }) {
    final stacked = stackIndex >= 0;
    final c = stacked
        ? center + stackOffset[stackIndex % stackOffset.length]
        : center;
    // A movable token in a stack stays larger than its neighbours so it
    // reads (and glows) on top of opponent tokens sharing the cell.
    final diameter = cell * (stacked ? (canMove ? 0.76 : 0.62) : 0.86);
    final pulse =
        canMove ? 1 + 0.16 * Curves.easeInOut.transform(_pulse.value) : 1.0;
    final color = seatColors[seat % seatColors.length];
    return Positioned(
      left: c.dx * cell - cell * 0.75,
      top: c.dy * cell - cell * 0.75,
      width: cell * 1.5,
      height: cell * 1.5,
      // Taps are handled at board level (see onBoardTap); tokens never
      // intercept them, so stacked opponent tokens can't block mine.
      child: IgnorePointer(
        key: ValueKey('ludo-token-$seat-$token'),
        child: Center(
          child: Transform.scale(
            scale: pulse,
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.35, -0.4),
                  colors: [
                    Color.lerp(color, Colors.white, 0.55)!,
                    color,
                    Color.lerp(color, Colors.black, 0.35)!,
                  ],
                ),
                border: Border.all(
                    color: canMove ? context.pal.fg(lime) : Colors.white,
                    width: canMove ? 2.6 : 1.8),
                boxShadow: [
                  const BoxShadow(
                      color: Colors.black54,
                      blurRadius: 3,
                      offset: Offset(0, 1.5)),
                  if (canMove)
                    BoxShadow(
                        color: lime.withValues(alpha: 0.9),
                        blurRadius: 10 + 6 * _pulse.value,
                        spreadRadius: stacked ? 2.5 : 1.0),
                ],
              ),
              child: Center(
                child: Container(
                  width: diameter * 0.38,
                  height: diameter * 0.38,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LudoBoardPainter extends CustomPainter {
  final Map<int, Color> cornerColors;
  final Set<int> activeOffsets;
  final bool light;
  const _LudoBoardPainter(
      {required this.cornerColors,
      required this.activeOffsets,
      this.light = false});

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15;
    Rect rect(int c, int r, [int w = 1, int h = 1]) =>
        Rect.fromLTWH(c * cell, r * cell, w * cell, h * cell);
    final line = Paint()
      ..color = const Color(0xFF1C2113)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, cell * 0.045);
    const cellWhite = Color(0xFFF2F5E9);

    // Inactive corners fade toward the backdrop: near-black on dark,
    // warm grey on light (never a dark slab on the cream base).
    Color dim(Color c, bool active) => active
        ? c
        : Color.lerp(c,
            light ? const Color(0xFFE8E2D4) : const Color(0xFF141810), 0.72)!;

    // Board backdrop.
    final boardRect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRRect(
        RRect.fromRectAndRadius(boardRect, Radius.circular(cell * 0.45)),
        Paint()
          ..color = light ? const Color(0xFFFFFDF6) : const Color(0xFF0D1008));
    canvas.drawRRect(
        RRect.fromRectAndRadius(boardRect, Radius.circular(cell * 0.45)),
        Paint()
          ..color = light ? const Color(0xFFE7DCC9) : const Color(0xFF2A2E42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4);

    // Yards.
    for (final offset in ludoCornerOffsets) {
      final (ox, oy) = ludoYardOrigin(offset);
      final active = activeOffsets.contains(offset);
      final color = dim(cornerColors[offset]!, active);
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect(ox, oy, 6, 6).deflate(cell * 0.06),
              Radius.circular(cell * 0.4)),
          Paint()..color = color);
      // Inner box.
      final inner =
          Rect.fromLTWH((ox + 1) * cell, (oy + 1) * cell, 4 * cell, 4 * cell);
      canvas.drawRRect(
          RRect.fromRectAndRadius(inner, Radius.circular(cell * 0.35)),
          Paint()
            ..color = active
                ? cellWhite
                : (light ? const Color(0xFFF1EBDD) : const Color(0xFF23281B)));
      canvas.drawRRect(
          RRect.fromRectAndRadius(inner, Radius.circular(cell * 0.35)), line);
      // Token slots.
      for (final slot in const [
        Offset(2, 2),
        Offset(4, 2),
        Offset(2, 4),
        Offset(4, 4)
      ]) {
        final centre = Offset((ox + slot.dx) * cell, (oy + slot.dy) * cell);
        canvas.drawCircle(
            centre,
            cell * 0.52,
            Paint()
              ..color = active
                  ? color.withValues(alpha: 0.28)
                  : (light
                      ? const Color(0xFFEDE6D6)
                      : const Color(0xFF171C10)));
        canvas.drawCircle(
            centre,
            cell * 0.52,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.2, cell * 0.09));
      }
    }

    // Track cells.
    for (var abs = 0; abs < 52; abs++) {
      final (c, r) = ludoTrackCells[abs];
      final isStart = ludoCornerOffsets.contains(abs);
      final fill = isStart
          ? dim(cornerColors[abs]!, activeOffsets.contains(abs))
          : cellWhite;
      canvas.drawRect(rect(c, r), Paint()..color = fill);
      canvas.drawRect(rect(c, r), line);
    }

    // Home columns.
    for (final offset in ludoCornerOffsets) {
      final color = dim(cornerColors[offset]!, activeOffsets.contains(offset));
      for (final (c, r) in ludoHomeCells(offset)) {
        canvas.drawRect(rect(c, r), Paint()..color = color);
        canvas.drawRect(rect(c, r), line);
      }
    }

    // Home-entry arrows on the cell before each home column.
    void arrow(int c, int r, Offset dir, Color color) {
      final centre = Offset((c + 0.5) * cell, (r + 0.5) * cell);
      final tip = centre + dir * cell * 0.34;
      final perp = Offset(-dir.dy, dir.dx);
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(centre.dx - dir.dx * cell * 0.26 + perp.dx * cell * 0.24,
            centre.dy - dir.dy * cell * 0.26 + perp.dy * cell * 0.24)
        ..lineTo(centre.dx - dir.dx * cell * 0.26 - perp.dx * cell * 0.24,
            centre.dy - dir.dy * cell * 0.26 - perp.dy * cell * 0.24)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    arrow(0, 7, const Offset(1, 0),
        dim(cornerColors[0]!, activeOffsets.contains(0)));
    arrow(7, 0, const Offset(0, 1),
        dim(cornerColors[13]!, activeOffsets.contains(13)));
    arrow(14, 7, const Offset(-1, 0),
        dim(cornerColors[26]!, activeOffsets.contains(26)));
    arrow(7, 14, const Offset(0, -1),
        dim(cornerColors[39]!, activeOffsets.contains(39)));

    // Safe stars (drawn as paths; no font glyph dependency).
    for (final abs in ludoSafeAbsolute) {
      final (c, r) = ludoTrackCells[abs];
      final isStart = ludoCornerOffsets.contains(abs);
      final centre = Offset((c + 0.5) * cell, (r + 0.5) * cell);
      final outer = cell * 0.34;
      final inner = outer * 0.45;
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final radius = i.isEven ? outer : inner;
        final angle = -math.pi / 2 + i * math.pi / 5;
        final pt = centre + Offset(math.cos(angle), math.sin(angle)) * radius;
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      path.close();
      canvas.drawPath(path,
          Paint()..color = isStart ? Colors.white : const Color(0xFF8A927A));
    }

    // Centre home triangles.
    final centre = Offset(7.5 * cell, 7.5 * cell);
    void triangle(Offset a, Offset b, int offset) {
      final path = Path()
        ..moveTo(a.dx * cell, a.dy * cell)
        ..lineTo(b.dx * cell, b.dy * cell)
        ..lineTo(centre.dx, centre.dy)
        ..close();
      canvas.drawPath(
          path,
          Paint()
            ..color =
                dim(cornerColors[offset]!, activeOffsets.contains(offset)));
      canvas.drawPath(path, line);
    }

    triangle(const Offset(6, 6), const Offset(6, 9), 0);
    triangle(const Offset(6, 6), const Offset(9, 6), 13);
    triangle(const Offset(9, 6), const Offset(9, 9), 26);
    triangle(const Offset(9, 9), const Offset(6, 9), 39);
  }

  @override
  bool shouldRepaint(_LudoBoardPainter old) =>
      old.cornerColors != cornerColors ||
      old.light != light ||
      old.activeOffsets.length != activeOffsets.length ||
      !old.activeOffsets.containsAll(activeOffsets);
}
