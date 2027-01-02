import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Dots and Boxes board renderer: 4x4 boxes (5x5 dots), 2-4 seats,
/// each seat a fixed colour (seatColors, deepened on the light theme
/// via Palette.fg so yellow stays readable) used identically for the
/// score chip, claimed edges and box fills.
///
/// Edge ids mirror the backend: horizontal row * 4 + col (0..19),
/// vertical 20 + row * 5 + col (20..39). The server sends edges/boxes
/// (-1 = unclaimed/unowned, else seat), scores, and — for animation —
/// `lastEdge` + `lastCompleted` with a `moveSeq` bumped once per move.
/// Own moves render optimistically (see optimistic.dart, which
/// pre-bumps moveSeq), so this widget animates each moveSeq exactly
/// once whether it arrived from a tap or a broadcast, and the server
/// confirmation never replays it.
///
/// Interaction is two-dot selection: tap a dot (it rings in my seat
/// colour, its reachable neighbours glow), then tap a glowing
/// neighbour to draw exactly that edge. Tapping the selected dot
/// again or tapping empty board cancels; tapping a different dot
/// with moves of its own reselects it. The one shortcut is tapping
/// directly on an unclaimed edge's midpoint. There is deliberately
/// NO nearest-edge guessing — a tap inside a box draws nothing.
Widget dotsAndBoxesRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _DotsBoard(room: room, myUserId: myUserId, sendMove: sendMove);

const _size = 4; // boxes per side

/// Dot-grid endpoints of [edge] in dot units (0..4 on both axes).
(Offset, Offset) _edgeDots(int edge) {
  if (edge < 20) {
    final row = edge ~/ _size, col = edge % _size;
    return (
      Offset(col.toDouble(), row.toDouble()),
      Offset(col + 1.0, row.toDouble())
    );
  }
  final v = edge - 20;
  final row = v ~/ (_size + 1), col = v % (_size + 1);
  return (
    Offset(col.toDouble(), row.toDouble()),
    Offset(col.toDouble(), row + 1.0)
  );
}

/// Board geometry: dots are inset from the square's edges so border
/// edges and dots never clip.
double _inset(Size size) => size.width * 0.065;
double _cell(Size size) => (size.width - 2 * _inset(size)) / _size;
Offset _dotPos(Size size, Offset dot) => Offset(
    _inset(size) + dot.dx * _cell(size), _inset(size) + dot.dy * _cell(size));

/// Dot ids are row * 5 + col (0..24) over the 5x5 dot grid.
int _dotId(Offset dot) => dot.dy.round() * (_size + 1) + dot.dx.round();
Offset _dotCoord(int dot) =>
    Offset((dot % (_size + 1)).toDouble(), (dot ~/ (_size + 1)).toDouble());

/// The unclaimed edge directly connecting dots [a] and [b], or null
/// when they are not orthogonal neighbours or that edge is claimed.
/// This is the ONLY edge a two-dot tap sequence can ever draw: the
/// line the player chose, never a nearest-edge guess.
int? dotsEdgeBetween(int a, int b, List<int> edges) {
  final ca = _dotCoord(a), cb = _dotCoord(b);
  final int edge;
  if (ca.dy == cb.dy && (ca.dx - cb.dx).abs() == 1) {
    edge = ca.dy.round() * _size + math.min(ca.dx, cb.dx).round();
  } else if (ca.dx == cb.dx && (ca.dy - cb.dy).abs() == 1) {
    edge = 20 + math.min(ca.dy, cb.dy).round() * (_size + 1) + ca.dx.round();
  } else {
    return null;
  }
  return edge < edges.length && edges[edge] == -1 ? edge : null;
}

/// Dots reachable from [dot] over an unclaimed edge — the glowing
/// targets shown while [dot] is selected.
Set<int> dotsValidNeighbours(int dot, List<int> edges) {
  final c = _dotCoord(dot);
  return {
    for (final d in const [
      Offset(1, 0),
      Offset(-1, 0),
      Offset(0, 1),
      Offset(0, -1)
    ])
      if ((c + d).dx >= 0 &&
          (c + d).dx <= _size &&
          (c + d).dy >= 0 &&
          (c + d).dy <= _size &&
          dotsEdgeBetween(dot, _dotId(c + d), edges) != null)
        _dotId(c + d),
  };
}

/// The dot tapped at [point], or null. Generous radius (~0.44 cell,
/// so a fat-finger tap near a dot still counts) but unambiguous:
/// the NEAREST dot within the radius wins, and a dot tap is only
/// ever a selection — it never falls through to an edge guess.
int? dotsDotAt(Offset point, Size size) {
  final cell = _cell(size);
  int? best;
  var bestDist = double.infinity;
  for (var row = 0; row <= _size; row++) {
    for (var col = 0; col <= _size; col++) {
      final dist =
          (point - _dotPos(size, Offset(col.toDouble(), row.toDouble())))
              .distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = row * (_size + 1) + col;
      }
    }
  }
  return bestDist <= cell * 0.44 ? best : null;
}

/// Shortcut: the unclaimed edge whose MIDPOINT was tapped directly,
/// or null. Deliberately tight — the tap must land on the middle
/// fifth of the edge line itself (projection 0.40..0.60, within
/// 0.13 cell of the line), far from both endpoint dots, so it can
/// never be confused with a dot tap or a tap inside a box.
int? dotsMidpointEdge(Offset point, Size size, List<int> edges) {
  final cell = _cell(size);
  int? best;
  var bestDist = double.infinity;
  for (var edge = 0; edge < edges.length && edge < 40; edge++) {
    if (edges[edge] != -1) continue;
    final (a, b) = _edgeDots(edge);
    final pa = _dotPos(size, a), pb = _dotPos(size, b);
    final ab = pb - pa;
    final t = ((point - pa).dx * ab.dx + (point - pa).dy * ab.dy) /
        (ab.dx * ab.dx + ab.dy * ab.dy);
    if (t < 0.40 || t > 0.60) continue;
    final dist = (point - (pa + ab * t)).distance;
    if (dist < bestDist) {
      bestDist = dist;
      best = edge;
    }
  }
  return bestDist <= cell * 0.13 ? best : null;
}

/// Whether [edge] has [dot] as one of its endpoints.
bool _edgeTouches(int edge, int dot) {
  final (a, b) = _edgeDots(edge);
  return _dotId(a) == dot || _dotId(b) == dot;
}

class _DotsBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _DotsBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_DotsBoard> createState() => _DotsBoardState();
}

class _DotsBoardState extends State<_DotsBoard> with TickerProviderStateMixin {
  // Edge draws dot-to-dot, then claimed boxes pop in staggered, each
  // chime synced to its pop; the extra-turn ding queues behind the
  // whole animation via the AudioManager registry.
  static const _edgeMs = 260;
  static const _boxDelayMs = 150;
  static const _boxStaggerMs = 90;
  static const _boxMs = 340;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _animEdge = null;
          _animBoxes = const [];
        });
        AudioManager.instance.endAnimation('dots-draw-$hashCode');
      }
    });

  /// Selection pulse: runs only while a dot is selected, so the
  /// selected ring and neighbour glows breathe without a perpetual
  /// ticker on an idle board.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  /// Last moveSeq already animated (or adopted on first load / reconnect).
  int _animSeq = 0;
  int? _animEdge;
  List<int> _animBoxes = const [];
  int? _hoverEdge;
  int? _hoverDot;

  /// First dot of the two-dot selection (my turn only); null = none.
  int? _selectedDot;
  final List<Timer> _chimeTimers = [];

  /// Mutate selection fields without setState (safe inside
  /// didUpdateWidget, where a rebuild is already scheduled).
  void _applySelection(int? dot) {
    _selectedDot = dot;
    _hoverEdge = null;
    _hoverDot = null;
    if (dot != null) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  void _setSelection(int? dot) => setState(() => _applySelection(dot));

  int _seqOf(Room room) => (room.state?['moveSeq'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    // First load (or rejoin mid-game): adopt the position silently —
    // never replay historical draws or sounds.
    _animSeq = _seqOf(widget.room);
  }

  @override
  void dispose() {
    _cancelChimes();
    AudioManager.instance.endAnimation('dots-draw-$hashCode');
    _anim.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _cancelChimes() {
    for (final t in _chimeTimers) {
      t.cancel();
    }
    _chimeTimers.clear();
  }

  /// Selection lives only on my turn, on a dot that still has an
  /// unclaimed edge. Anything else (turn passed, game finished, the
  /// dot got boxed in) drops it.
  bool get _selectionStillValid {
    final dot = _selectedDot;
    if (dot == null) return true;
    final room = widget.room;
    final finished = room.state?['finished'] == true || room.isFinished;
    if (finished || !room.isMyTurn(widget.myUserId)) return false;
    return dotsValidNeighbours(dot, _intList('edges', 40, -1)).isNotEmpty;
  }

  @override
  void didUpdateWidget(_DotsBoard old) {
    super.didUpdateWidget(old);
    final seq = _seqOf(widget.room);
    if (old.room.code != widget.room.code || seq < _animSeq) {
      // New room, rematch (seq resets), or optimistic rollback on
      // ERROR: adopt the shown position, stop any draw mid-flight,
      // and drop any selection made against the old position.
      _animSeq = seq;
      _cancelChimes();
      _anim.stop();
      _animEdge = null;
      _animBoxes = const [];
      _applySelection(null);
      AudioManager.instance.endAnimation('dots-draw-$hashCode');
      return;
    }
    if (seq == _animSeq) {
      // Server confirm of my optimistic move, or a turn/presence
      // update: keep a selection only while it is still mine to use.
      if (!_selectionStillValid) _applySelection(null);
      return;
    }
    // Any move landed (mine, opponent's, extra-turn chain, or a
    // reconnect catch-up jump): the selection it was made against
    // is stale, so it clears even when the turn stays with me.
    _applySelection(null);
    if (seq > _animSeq + 1) {
      _animSeq = seq; // reconnect catch-up jump: no replay
      return;
    }
    _animSeq = seq;
    _startDraw(widget.room);
  }

  /// One move arrived (own optimistic tap or opponent broadcast):
  /// scratch as the edge draws, a chime as each box fill pops, and
  /// the extra-turn ding queued until the board settles.
  void _startDraw(Room room) {
    final state = room.state;
    final lastEdge = (state?['lastEdge'] as num?)?.toInt();
    if (lastEdge == null) return;
    _animEdge = lastEdge;
    _animBoxes = ((state?['lastCompleted'] as List?) ?? [])
        .map((e) => (e as num).toInt())
        .toList();
    _applySelection(null);
    _hoverEdge = null;
    final totalMs = _animBoxes.isEmpty
        ? 300
        : _boxDelayMs + (_animBoxes.length - 1) * _boxStaggerMs + _boxMs;
    _anim.duration = Duration(milliseconds: totalMs);
    _cancelChimes();
    if (_anim.isAnimating) {
      // Fast extra-turn chain: settle the previous move now so its
      // queued ding fires in context instead of after this move.
      AudioManager.instance.endAnimation('dots-draw-$hashCode');
    }
    AudioManager.instance.beginAnimation('dots-draw-$hashCode');
    AudioManager.instance.play(AudioEvent.lineDraw);
    for (var i = 0; i < _animBoxes.length; i++) {
      _chimeTimers.add(Timer(
        Duration(milliseconds: _boxDelayMs + i * _boxStaggerMs),
        () => AudioManager.instance.play(AudioEvent.boxClaim),
      ));
    }
    if (state?['extraTurn'] == true) {
      AudioManager.instance.playAfterAnimations(AudioEvent.extraTurn,
          dedupeKey: 'dots:${room.code}:$_animSeq:extra');
    }
    _anim.forward(from: 0);
  }

  double get _elapsedMs => _anim.value * (_anim.duration?.inMilliseconds ?? 0);

  /// Draw progress 0..1 for the animating edge (1 when settled).
  double get _edgeProgress {
    if (_animEdge == null || !_anim.isAnimating) return 1;
    final t = (_elapsedMs / _edgeMs).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(t);
  }

  /// Fill-pop progress per animating box (staggered).
  Map<int, double> get _boxProgress {
    if (_animBoxes.isEmpty || !_anim.isAnimating) return const {};
    return {
      for (var i = 0; i < _animBoxes.length; i++)
        _animBoxes[i]:
            ((_elapsedMs - (_boxDelayMs + i * _boxStaggerMs)) / _boxMs)
                .clamp(0.0, 1.0),
    };
  }

  List<int> _intList(String key, int length, int fill) {
    final raw = (widget.room.state?[key] as List?) ?? [];
    return [
      for (var i = 0; i < length; i++)
        i < raw.length ? (raw[i] as num).toInt() : fill
    ];
  }

  Color _seatColor(int seat) =>
      context.pal.fg(seatColors[seat % seatColors.length]);

  Widget _scoreChip(int seat, int score, bool isTurn) {
    final room = widget.room;
    final seatInfo = seat < room.seats.length ? room.seats[seat] : null;
    final color = _seatColor(seat);
    // Fixed height, fixed avatar/score slots, constant border width:
    // turn and score changes only recolour, never shift the board.
    return Container(
      key: Key('dots-score-$seat'),
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isTurn
            ? color.withValues(alpha: context.pal.light ? 0.18 : 0.16)
            : context.pal.panel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isTurn ? color : context.pal.border,
          width: 2,
        ),
      ),
      child: Row(children: [
        SizedBox(
          width: 30,
          height: 30,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (seatInfo != null)
                avatar(seatInfo.displayName, seatInfo.avatarColor,
                    radius: 12, config: seatInfo.avatar),
              // Seat colour dot: ties chip -> edges -> boxes at a glance.
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: Border.all(color: context.pal.panel, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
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
          width: 34,
          child: Text(
            '$score',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
    );
  }

  /// Score chips: one row for 2P, two-per-row for 3-4P (an empty
  /// slot keeps chip widths identical on the odd row).
  Widget _chips(int seatCount, List<int> scores, int turnSeat, bool finished) {
    Widget chip(int seat) => Expanded(
          child: _scoreChip(seat, seat < scores.length ? scores[seat] : 0,
              !finished && turnSeat == seat),
        );
    if (seatCount <= 2) {
      return Row(children: [
        for (var seat = 0; seat < seatCount; seat++) ...[
          if (seat > 0) const SizedBox(width: 8),
          chip(seat),
        ],
      ]);
    }
    return Column(children: [
      for (var row = 0; row * 2 < seatCount; row++) ...[
        if (row > 0) const SizedBox(height: 8),
        Row(children: [
          chip(row * 2),
          const SizedBox(width: 8),
          if (row * 2 + 1 < seatCount)
            chip(row * 2 + 1)
          else
            const Expanded(child: SizedBox(height: 46)),
        ]),
      ],
    ]);
  }

  /// Draw [edge] optimistically: clear the selection first so the
  /// optimistic rebuild (turn flips / extra turn) starts clean; the
  /// line-draw animation and its audio fire from the moveSeq bump
  /// exactly as for an opponent broadcast.
  void _draw(int edge) {
    _setSelection(null);
    widget.sendMove({'edge': edge});
  }

  /// Tap handling (my turn only — the GestureDetector is disabled
  /// otherwise). Order matters and is the whole fix:
  /// 1. A tight midpoint tap draws that edge — unless a dot is
  ///    selected and the edge doesn't touch it, in which case it is
  ///    just "tap elsewhere" and cancels (no surprise lines while
  ///    choosing). A midpoint tap is by construction far from every
  ///    dot, so a dot tap can never trigger this shortcut.
  /// 2. A dot tap: with a selection, the same dot cancels, a
  ///    reachable neighbour draws exactly the edge between them,
  ///    and any other dot reselects if it has moves (else cancels).
  ///    Without a selection, a dot with moves becomes selected; a
  ///    boxed-in dot does nothing.
  /// 3. Anywhere else (box interior, claimed edge, margin): cancel
  ///    the selection, draw nothing. Ever.
  void _onTap(Offset point, Size size, List<int> edges) {
    final selected = _selectedDot;
    final midpoint = dotsMidpointEdge(point, size, edges);
    if (midpoint != null &&
        (selected == null || _edgeTouches(midpoint, selected))) {
      _draw(midpoint);
      return;
    }
    final dot = dotsDotAt(point, size);
    if (dot == null) {
      if (selected != null) _setSelection(null);
      return;
    }
    if (selected != null) {
      if (dot == selected) {
        _setSelection(null);
        return;
      }
      final edge = dotsEdgeBetween(selected, dot, edges);
      if (edge != null) {
        _draw(edge);
        return;
      }
      _setSelection(dotsValidNeighbours(dot, edges).isNotEmpty ? dot : null);
      return;
    }
    if (dotsValidNeighbours(dot, edges).isNotEmpty) _setSelection(dot);
  }

  /// Hover preview mirrors the tap rules: with a selection, only a
  /// glowing neighbour (or the midpoint of an edge touching the
  /// selected dot) previews a line; without one, only a midpoint
  /// previews, and a selectable dot rings. Nothing previews a
  /// nearest-edge guess.
  void _onHover(Offset point, Size size, List<int> edges) {
    final selected = _selectedDot;
    final midpoint = dotsMidpointEdge(point, size, edges);
    int? hoverEdge;
    int? hoverDot;
    if (midpoint != null &&
        (selected == null || _edgeTouches(midpoint, selected))) {
      hoverEdge = midpoint;
    } else {
      final dot = dotsDotAt(point, size);
      if (dot != null && selected != null && dot != selected) {
        hoverEdge = dotsEdgeBetween(selected, dot, edges);
        if (hoverEdge == null && dotsValidNeighbours(dot, edges).isNotEmpty) {
          hoverDot = dot;
        }
      } else if (dot != null &&
          selected == null &&
          dotsValidNeighbours(dot, edges).isNotEmpty) {
        hoverDot = dot;
      }
    }
    if (hoverEdge != _hoverEdge || hoverDot != _hoverDot) {
      setState(() {
        _hoverEdge = hoverEdge;
        _hoverDot = hoverDot;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final edges = _intList('edges', 40, -1);
    final boxes = _intList('boxes', 16, -1);
    final seatCount =
        math.max(room.seats.length, ((state['players'] as List?) ?? []).length);
    final scores = _intList('scores', math.max(seatCount, 2), 0);
    final finished = state['finished'] == true || room.isFinished;
    final mySeat = room.seatOf(widget.myUserId);
    final myTurn = !finished && room.isMyTurn(widget.myUserId);
    final turnSeat = (state['turn'] as num?)?.toInt() ?? 0;
    final lastEdge = (state['lastEdge'] as num?)?.toInt();
    final winners =
        ((state['winners'] as List?) ?? []).map((e) => '$e').toList();
    final extraTurn = state['extraTurn'] == true;
    // Effective selection: only on my turn, only while the dot still
    // has a reachable neighbour (didUpdateWidget clears stale state;
    // this guards the paint regardless).
    final neighbourDots = (myTurn && _selectedDot != null)
        ? dotsValidNeighbours(_selectedDot!, edges)
        : const <int>{};
    final selectedDot = neighbourDots.isEmpty ? null : _selectedDot;

    String nameOfSeat(int seat) => seat < room.seats.length
        ? room.seats[seat].displayName
        : 'Player ${seat + 1}';

    final status = finished
        ? (winners.isEmpty
            ? 'Draw 🤝'
            : winners.contains(widget.myUserId)
                ? 'You win 🏆'
                : winners.length > 1
                    ? 'Joint win 🏆'
                    : '${nameOfSeat(room.seatOf(winners.first))} wins 🏆')
        : myTurn
            ? (selectedDot != null
                ? 'Tap a glowing dot ✨'
                : extraTurn
                    ? 'Box! Go again 🔁'
                    : 'Your move — tap a dot')
            : extraTurn
                ? '${nameOfSeat(turnSeat)} goes again 🔁'
                : (turnSeat < room.seats.length && room.seats[turnSeat].bot
                    ? '🤖 thinking…'
                    : 'Waiting…');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chips(seatCount, scores, turnSeat, finished),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.pal.panel,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: orange.withValues(alpha: context.pal.light ? 0.55 : 0.4),
                width: 1.6),
            boxShadow: [
              BoxShadow(
                color: Colors.black
                    .withValues(alpha: context.pal.light ? 0.10 : 0.4),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size.square(constraints.maxWidth);
                return Semantics(
                  button: myTurn,
                  label: !myTurn
                      ? 'Dots and Boxes board'
                      : selectedDot != null
                          ? 'Dots and Boxes board. Dot selected — tap a '
                              'glowing neighbouring dot to draw that line, '
                              'or tap elsewhere to cancel.'
                          : 'Dots and Boxes board. Tap a dot, then a '
                              'neighbouring dot, to draw that line.',
                  child: MouseRegion(
                    onHover: myTurn
                        ? (event) => _onHover(event.localPosition, size, edges)
                        : null,
                    onExit: (_) {
                      if (_hoverEdge != null || _hoverDot != null) {
                        setState(() {
                          _hoverEdge = null;
                          _hoverDot = null;
                        });
                      }
                    },
                    child: GestureDetector(
                      key: const Key('dots-board'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: myTurn
                          ? (details) =>
                              _onTap(details.localPosition, size, edges)
                          : null,
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_anim, _pulse]),
                        builder: (context, _) => CustomPaint(
                          size: size,
                          painter: _DotsPainter(
                            edges: edges,
                            boxes: boxes,
                            seatColors: [
                              for (var seat = 0; seat < 4; seat++)
                                _seatColor(seat)
                            ],
                            initials: [
                              for (var seat = 0; seat < 4; seat++)
                                nameOfSeat(seat).trim().isEmpty
                                    ? '${seat + 1}'
                                    : nameOfSeat(seat).trim()[0].toUpperCase()
                            ],
                            light: context.pal.light,
                            ink: context.pal.ink,
                            muted: context.pal.muted,
                            panel2: context.pal.panel2,
                            hoverEdge: myTurn ? _hoverEdge : null,
                            hoverColor:
                                mySeat >= 0 ? _seatColor(mySeat) : orange,
                            selectedDot: selectedDot,
                            neighbourDots: neighbourDots,
                            hoverDot: myTurn ? _hoverDot : null,
                            pulse: Curves.easeInOut.transform(_pulse.value),
                            animEdge: _animEdge,
                            edgeProgress: _edgeProgress,
                            boxProgress: _boxProgress,
                            lastEdge: lastEdge,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 20,
          child: Text(
            status,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: myTurn ? context.pal.fg(orange) : context.pal.muted,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

/// The board itself: checker-tinted boxes, faint guides for unclaimed
/// edges, thick rounded seat-colour lines for claimed ones, box fills
/// with the owner's initial, and ink dots on top of every joint.
class _DotsPainter extends CustomPainter {
  final List<int> edges;
  final List<int> boxes;
  final List<Color> seatColors;
  final List<String> initials;
  final bool light;
  final Color ink;
  final Color muted;
  final Color panel2;
  final int? hoverEdge;
  final Color hoverColor;

  /// Two-dot selection: selected dot, its glowing reachable
  /// neighbours, a hovered selectable dot, and the 0..1 pulse.
  /// [hoverColor] (my seat colour) paints all of it.
  final int? selectedDot;
  final Set<int> neighbourDots;
  final int? hoverDot;
  final double pulse;
  final int? animEdge;
  final double edgeProgress;
  final Map<int, double> boxProgress;
  final int? lastEdge;

  const _DotsPainter({
    required this.edges,
    required this.boxes,
    required this.seatColors,
    required this.initials,
    required this.light,
    required this.ink,
    required this.muted,
    required this.panel2,
    required this.hoverEdge,
    required this.hoverColor,
    required this.selectedDot,
    required this.neighbourDots,
    required this.hoverDot,
    required this.pulse,
    required this.animEdge,
    required this.edgeProgress,
    required this.boxProgress,
    required this.lastEdge,
  });

  Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  int _boxSides(int box) {
    final row = box ~/ _size, col = box % _size;
    var sides = 0;
    for (final edge in [
      row * _size + col,
      (row + 1) * _size + col,
      20 + row * (_size + 1) + col,
      20 + row * (_size + 1) + col + 1,
    ]) {
      if (edges[edge] != -1) sides++;
    }
    return sides;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = _cell(size);
    final edgeWidth = (cell * 0.115).clamp(7.0, 11.0);
    final dotRadius = (cell * 0.062).clamp(4.5, 7.0);

    // Box cells: faint checker, a gold wash on three-sided boxes
    // (claimable now), then owned fills with the owner's initial.
    for (var box = 0; box < 16; box++) {
      final row = box ~/ _size, col = box % _size;
      final topLeft = _dotPos(size, Offset(col.toDouble(), row.toDouble()));
      final rect = Rect.fromLTWH(topLeft.dx, topLeft.dy, cell, cell);
      if ((row + col).isEven) {
        canvas.drawRect(rect.deflate(1),
            Paint()..color = panel2.withValues(alpha: light ? 0.55 : 0.5));
      }
      final owner = boxes[box];
      if (owner == -1) {
        if (_boxSides(box) == 3) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                rect.deflate(cell * 0.07), Radius.circular(cell * 0.14)),
            Paint()..color = gold.withValues(alpha: light ? 0.26 : 0.13),
          );
        }
        continue;
      }
      final progress = boxProgress[box];
      final scale = progress == null
          ? 1.0
          : 0.55 + 0.45 * Curves.easeOutBack.transform(progress);
      final fade = progress == null ? 1.0 : progress.clamp(0.0, 1.0);
      final fillRect = Rect.fromCenter(
        center: rect.center,
        width: (cell - cell * 0.16) * scale,
        height: (cell - cell * 0.16) * scale,
      );
      final color = seatColors[owner % seatColors.length];
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, Radius.circular(cell * 0.14)),
        Paint()..color = color.withValues(alpha: (light ? 0.30 : 0.34) * fade),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: initials[owner % initials.length],
          style: TextStyle(
            fontSize: cell * 0.33 * scale,
            fontWeight: FontWeight.w900,
            color: color.withValues(alpha: 0.92 * fade),
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
    }

    // Unclaimed edges: faint guides, shortened so dots stay clean.
    final guide = _line(muted.withValues(alpha: light ? 0.42 : 0.36), 3);
    for (var edge = 0; edge < 40; edge++) {
      if (edges[edge] != -1 || edge == hoverEdge) continue;
      final (a, b) = _edgeDots(edge);
      final pa = _dotPos(size, a), pb = _dotPos(size, b);
      final shrink = (dotRadius + 3) / cell;
      canvas.drawLine(
        Offset.lerp(pa, pb, shrink)!,
        Offset.lerp(pb, pa, shrink)!,
        guide,
      );
    }

    // Claimed edges: thick rounded seat-colour lines. The animating
    // edge draws dot-to-dot; the last edge gets a pale core stripe.
    for (var edge = 0; edge < 40; edge++) {
      final seat = edges[edge];
      if (seat == -1) continue;
      final (a, b) = _edgeDots(edge);
      final pa = _dotPos(size, a);
      var pb = _dotPos(size, b);
      if (edge == animEdge) pb = Offset.lerp(pa, pb, edgeProgress)!;
      canvas.drawLine(pa + const Offset(0, 2), pb + const Offset(0, 2),
          _line(Colors.black.withValues(alpha: 0.28), edgeWidth + 1.5));
      canvas.drawLine(
          pa, pb, _line(seatColors[seat % seatColors.length], edgeWidth));
      if (edge == lastEdge && (edge != animEdge || edgeProgress > 0.85)) {
        canvas.drawLine(
            pa, pb, _line(Colors.white.withValues(alpha: 0.55), 2.2));
      }
    }

    // Selection guides: a soft pulsing thread from the selected dot
    // to each glowing neighbour, so the exact lines on offer read at
    // a glance without looking claimed (thinner, translucent).
    if (selectedDot != null) {
      final from = _dotPos(size, _dotCoord(selectedDot!));
      for (final dot in neighbourDots) {
        canvas.drawLine(
          from,
          _dotPos(size, _dotCoord(dot)),
          _line(hoverColor.withValues(alpha: 0.22 + 0.20 * pulse),
              edgeWidth * 0.55),
        );
      }
    }

    // Hover/press preview: my colour, translucent, with a midpoint
    // bead so the exact edge about to be claimed is unmistakable.
    if (hoverEdge != null && edges[hoverEdge!] == -1) {
      final (a, b) = _edgeDots(hoverEdge!);
      final pa = _dotPos(size, a), pb = _dotPos(size, b);
      canvas.drawLine(
          pa, pb, _line(hoverColor.withValues(alpha: 0.55), edgeWidth));
      final mid = Offset.lerp(pa, pb, 0.5)!;
      canvas.drawCircle(mid, 6.5, Paint()..color = hoverColor);
      canvas.drawCircle(
          mid,
          6.5,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }

    // Dots on top of every joint. Selection state paints around
    // them: neighbours glow with a pulsing halo + ring, the
    // selected dot gets a bigger breathing ring and my seat colour,
    // a hovered selectable dot a quiet ring.
    for (var row = 0; row <= _size; row++) {
      for (var col = 0; col <= _size; col++) {
        final dot = row * (_size + 1) + col;
        final center = _dotPos(size, Offset(col.toDouble(), row.toDouble()));
        if (neighbourDots.contains(dot)) {
          canvas.drawCircle(
              center,
              dotRadius + 7 + 3 * pulse,
              Paint()
                ..color = hoverColor.withValues(alpha: 0.16 + 0.14 * pulse));
          canvas.drawCircle(
              center,
              dotRadius + 4.5 + 2 * pulse,
              Paint()
                ..color = hoverColor.withValues(alpha: 0.75 + 0.25 * pulse)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.6);
        } else if (dot == hoverDot && dot != selectedDot) {
          canvas.drawCircle(
              center,
              dotRadius + 4.5,
              Paint()
                ..color = hoverColor.withValues(alpha: 0.55)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.4);
        }
        if (dot == selectedDot) {
          canvas.drawCircle(
              center,
              dotRadius + 9 + 3.5 * pulse,
              Paint()
                ..color = hoverColor.withValues(alpha: 0.18 + 0.12 * pulse));
          canvas.drawCircle(
              center,
              dotRadius + 5.5 + 2.5 * pulse,
              Paint()
                ..color = hoverColor
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3.4);
        }
        canvas.drawCircle(center + const Offset(0, 1.5), dotRadius,
            Paint()..color = Colors.black.withValues(alpha: 0.25));
        canvas.drawCircle(center, dotRadius,
            Paint()..color = dot == selectedDot ? hoverColor : ink);
        canvas.drawCircle(
            center + Offset(-dotRadius * 0.32, -dotRadius * 0.36),
            dotRadius * 0.3,
            Paint()..color = Colors.white.withValues(alpha: 0.35));
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.edges != edges ||
      old.boxes != boxes ||
      old.light != light ||
      old.hoverEdge != hoverEdge ||
      old.selectedDot != selectedDot ||
      old.neighbourDots != neighbourDots ||
      old.hoverDot != hoverDot ||
      old.pulse != pulse ||
      old.animEdge != animEdge ||
      old.edgeProgress != edgeProgress ||
      old.boxProgress != boxProgress ||
      old.lastEdge != lastEdge;
}
