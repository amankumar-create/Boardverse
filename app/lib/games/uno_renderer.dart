import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Uno renderer — Plato-Ocho-style table composition, original art:
/// opponents seated around the piles (card backs, identity below), draw +
/// discard piles in open space at the centre (active colour as a glow
/// under the discard), and my hand as an overlapping fan with my identity
/// below it. Playable cards lift and glow; unplayable cards stay fully
/// readable (slight fade + desaturation only). The column spreads over
/// the full available height — opponent seat high, piles centred, hand
/// low — with flexible spacers that depend on screen height only, never
/// on turn/state, so nothing shifts mid-game. Server state is
/// per-viewer: my hand is real, opponents are counts only.
///
/// Seat map (Aman spec; "Player N" = seat order after me, i.e. the
/// opponents list starting from the seat after mine; seats stay fixed
/// when direction reverses — only the turn moves):
///   2P: You bottom, Player 2 top.
///   3P: You bottom, Player 2 left, Player 3 right.
///   4P: You bottom, Player 2 top, Player 3 left, Player 4 right.
Widget unoRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _UnoView(room: room, myUserId: myUserId, sendMove: sendMove);

// ---------------------------------------------------------------- card model

const unoColors = <String, Color>{
  'red': Color(0xFFFF4747),
  'yellow': Color(0xFFFFC61A),
  'green': Color(0xFF2ED573),
  'blue': Color(0xFF3FA9F5),
};

class UnoCard {
  final String id;
  final String color; // red|yellow|green|blue|wild
  final String type; // number|skip|reverse|draw2|wild|wild4
  final int value;
  const UnoCard(this.id, this.color, this.type, this.value);

  factory UnoCard.fromJson(Map j) => UnoCard(
        '${j['id']}',
        j['color'] as String? ?? 'wild',
        j['type'] as String? ?? 'number',
        (j['value'] as num?)?.toInt() ?? -1,
      );

  bool get isWild => type == 'wild' || type == 'wild4';

  String get glyph => switch (type) {
        'number' => '$value',
        'skip' => '⊘',
        'reverse' => '⇄',
        'draw2' => '+2',
        'wild' => '★',
        'wild4' => '+4',
        _ => '?',
      };

  String get label => switch (type) {
        'number' => '$color $value',
        'skip' => '$color skip',
        'reverse' => '$color reverse',
        'draw2' => '$color draw two',
        'wild' => 'wild',
        'wild4' => 'wild draw four',
        _ => type,
      };

  int get sortKey {
    const colorOrder = {
      'red': 0,
      'yellow': 1,
      'green': 2,
      'blue': 3,
      'wild': 4
    };
    const typeOrder = {
      'number': 0,
      'skip': 1,
      'reverse': 2,
      'draw2': 3,
      'wild': 4,
      'wild4': 5
    };
    return (colorOrder[color] ?? 9) * 100 +
        (typeOrder[type] ?? 9) * 10 +
        (value < 0 ? 0 : value);
  }
}

/// Original vector card face: colour field, white inner frame, diagonal
/// oval swoosh, big centre glyph, small corner glyphs. Wilds get a dark
/// field with a four-colour oval.
class UnoCardFace extends StatelessWidget {
  final UnoCard card;
  final double width;

  /// Slightly desaturated (unplayable hand cards) — still readable,
  /// just less vivid than playable cards.
  final bool muted;
  const UnoCardFace(
      {super.key, required this.card, this.width = 64, this.muted = false});

  // Saturation ~0.55 matrix.
  static const _mutedFilter = ColorFilter.matrix(<double>[
    0.55, 0.32, 0.05, 0, 0, //
    0.15, 0.72, 0.05, 0, 0, //
    0.15, 0.32, 0.45, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final face = SizedBox(
      width: width,
      height: width * 1.45,
      child: CustomPaint(painter: _CardFacePainter(card)),
    );
    return muted ? ColorFiltered(colorFilter: _mutedFilter, child: face) : face;
  }
}

class _CardFacePainter extends CustomPainter {
  final UnoCard card;
  const _CardFacePainter(this.card);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect =
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.14));
    // White border card, colour field inset.
    canvas.drawRRect(rect, Paint()..color = Colors.white);
    canvas.drawRRect(
        rect,
        Paint()
          ..color = const Color(0x33000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    final inner = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.07, h * 0.05, w * 0.86, h * 0.90),
        Radius.circular(w * 0.11));
    final field = card.isWild
        ? const Color(0xFF191B26)
        : (unoColors[card.color] ?? Colors.grey);
    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRect(Offset.zero & size, Paint()..color = field);
    // Diagonal oval swoosh.
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-0.6);
    final oval =
        Rect.fromCenter(center: Offset.zero, width: w * 1.25, height: h * 0.62);
    if (card.isWild) {
      // Four-colour oval, quadrant arcs.
      final cols = [
        unoColors['red']!,
        unoColors['blue']!,
        unoColors['yellow']!,
        unoColors['green']!
      ];
      for (var i = 0; i < 4; i++) {
        canvas.drawArc(
            oval, i * math.pi / 2, math.pi / 2, true, Paint()..color = cols[i]);
      }
    } else {
      canvas.drawOval(
          oval, Paint()..color = Colors.white.withValues(alpha: 0.28));
    }
    canvas.restore();
    canvas.restore();

    final ink = card.color == 'yellow' && !card.isWild
        ? const Color(0xFF3A2E00)
        : Colors.white;
    _glyph(canvas, card.glyph, Offset(w / 2, h / 2), w * 0.52, ink,
        shadow: true);
    _glyph(canvas, card.glyph, Offset(w * 0.20, h * 0.13), w * 0.20, ink);
    canvas.save();
    canvas.translate(w * 0.80, h * 0.87);
    canvas.rotate(math.pi);
    _glyph(canvas, card.glyph, Offset.zero, w * 0.20, ink);
    canvas.restore();
  }

  void _glyph(
      Canvas canvas, String text, Offset center, double fontSize, Color color,
      {bool shadow = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          color: color,
          shadows: shadow
              ? const [
                  Shadow(
                      color: Color(0x66000000),
                      offset: Offset(1.5, 2),
                      blurRadius: 2)
                ]
              : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_CardFacePainter old) => old.card.id != card.id;
}

/// Card back: deep navy field, lime ring, dice dots — BoardVerse mark.
class UnoCardBack extends StatelessWidget {
  final double width;
  const UnoCardBack({super.key, this.width = 64});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 1.45,
      child: const CustomPaint(painter: _CardBackPainter()),
    );
  }
}

class _CardBackPainter extends CustomPainter {
  const _CardBackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect =
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.14));
    canvas.drawRRect(rect, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.07, h * 0.05, w * 0.86, h * 0.90),
        Radius.circular(w * 0.11));
    canvas.drawRRect(inner, Paint()..color = const Color(0xFF14172B));
    canvas.save();
    canvas.clipRRect(inner);
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-0.6);
    canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * 1.2, height: h * 0.6),
        Paint()
          ..color = lime
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.07);
    canvas.restore();
    // Dice five.
    final dot = Paint()..color = lime;
    for (final p in const [
      Offset(-0.18, -0.16),
      Offset(0.18, -0.16),
      Offset(0, 0),
      Offset(-0.18, 0.16),
      Offset(0.18, 0.16),
    ]) {
      canvas.drawCircle(
          Offset(w / 2 + p.dx * w, h / 2 + p.dy * h), w * 0.075, dot);
    }
  }

  @override
  bool shouldRepaint(_CardBackPainter old) => false;
}

// ---------------------------------------------------------------- table view

class _UnoView extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _UnoView(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_UnoView> createState() => _UnoViewState();
}

class _UnoViewState extends State<_UnoView> with TickerProviderStateMixin {
  late final AnimationController _pulse;
  late final AnimationController _fly;
  int _seenSeq = -1;
  // Flight sequence: a throw plus any staggered penalty draws, on one
  // timeline. Events arriving mid-sequence (next bot move) queue behind
  // it instead of replacing it.
  List<_Flight> _flights = [];
  final List<_SeqEvent> _queue = [];
  int _seqTotalMs = 700;
  String? _unoBanner;
  Timer? _bannerTimer;
  UnoCard? _pendingWild;

  // Real geometry for flights: exact source/dest rects, no approximated
  // fractions (that was the jitter — cards jumped at start/end).
  final _stackKey = GlobalKey();
  final _discardKey = GlobalKey();
  final _drawKey = GlobalKey();
  final _handKey = GlobalKey();
  final Map<String, GlobalKey> _seatKeys = {};
  final Map<String, GlobalKey> _backsKeys = {};
  final Map<String, GlobalKey> _cardKeys = {};
  Rect? _tapRect; // tapped card / deck rect, captured before sendMove
  // Card sizes grow a little on tall screens (set in build from height
  // only, so they never change mid-game on a given screen).
  double _pileW = 58;
  double _handW = 62;
  final Set<String> _hiddenCardIds = {}; // drawn cards held till landing
  final Set<String> _revealCardIds = {}; // just-landed, flipping in

  bool get _animating => _flights.isNotEmpty || _queue.isNotEmpty;
  double get _elapsedMs => _fly.value * _seqTotalMs;

  GlobalKey _seatKey(String id) => _seatKeys.putIfAbsent(id, GlobalKey.new);
  GlobalKey _backsKey(String id) => _backsKeys.putIfAbsent(id, GlobalKey.new);

  /// Flight endpoint for an opponent: their card-backs fan (actual seat
  /// position — top/left/right), falling back to the whole seat.
  Rect? _seatFlightRect(String id) =>
      _cardSized(_rectOf(_backsKey(id)) ?? _rectOf(_seatKey(id)), 40);
  GlobalKey _cardKey(String id) => _cardKeys.putIfAbsent(id, GlobalKey.new);

  /// Rect of [key]'s widget in stack-local coordinates, or null if it
  /// isn't laid out (yet/anymore).
  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || stack == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: stack) & box.size;
  }

  Json get state => widget.room.state ?? const {};
  bool get myTurn => widget.room.isMyTurn(widget.myUserId);
  int get moveSeq => (state['moveSeq'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _seenSeq = moveSeq;
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
    _fly = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..addListener(_onFlyTick)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _landAll();
          setState(() => _flights = []);
          if (_queue.isNotEmpty) {
            _startEvent(_queue.removeAt(0));
          } else {
            // Sequence settled: release queued turn/win sounds.
            AudioManager.instance.endAnimation('uno-flights-$hashCode');
          }
        }
      });
  }

  /// Counts/badges update as each flight starts (leaves the pile) and
  /// lands (joins the hand) — never all at once.
  void _onFlyTick() {
    if (_flights.isEmpty || !mounted) return;
    var changed = false;
    for (final f in _flights) {
      if (!f.started && _elapsedMs >= f.delayMs) {
        f.started = true;
        changed = true;
        // Sound at flight start, driven by the animation timeline —
        // each penalty card whooshes as it lifts, never before.
        if (f.sound != null) AudioManager.instance.play(f.sound!);
      }
      if (!f.landed && _elapsedMs >= f.delayMs + f.durationMs) {
        _land(f);
        changed = true;
      }
    }
    if (changed) setState(() {});
  }

  void _land(_Flight f) {
    f.landed = true;
    if (f.landSound != null) AudioManager.instance.play(f.landSound!);
    final id = f.revealCardId;
    if (id != null && _hiddenCardIds.remove(id)) _revealCardIds.add(id);
  }

  void _landAll() {
    for (final f in _flights) {
      if (!f.landed) _land(f);
    }
  }

  /// Card-sized rect centred on a seat/hand area (flight endpoint).
  Rect? _cardSized(Rect? area, double width) => area == null
      ? null
      : Rect.fromCenter(
          center: area.center, width: width, height: width * 1.45);

  /// Build + start the flight timeline for one move event: throw first
  /// (650ms), penalty/voluntary draws staggered 300ms apart, 600ms each,
  /// slight fan offset so cards don't fly in a single-file line.
  void _startEvent(_SeqEvent e) {
    final flights = <_Flight>[];
    var drawBaseMs = 0;
    if (e.playedCard != null) {
      final from = (e.playedBy == widget.myUserId
              ? (e.tapRect ??
                  _rectOf(_cardKey(e.playedCard!.id)) ??
                  _rectOf(_handKey))
              : _seatFlightRect(e.playedBy!)) ??
          _cardSized(_rectOf(_handKey), _handW);
      final to = _rectOf(_discardKey);
      if (from != null && to != null) {
        flights.add(_Flight(
            card: e.playedCard,
            from: from,
            to: to,
            toDiscard: true,
            previousDiscard: e.previousDiscard,
            delayMs: 0,
            durationMs: 650,
            sound:
                (e.playedCard!.type == 'wild' || e.playedCard!.type == 'wild4')
                    ? AudioEvent.wildCard
                    : AudioEvent.cardPlay,
            landSound: e.unoCall ? AudioEvent.unoCall : null));
        drawBaseMs = 550; // first penalty card lifts as throw settles
      }
    }
    if (e.drawCount > 0 && e.drawPlayerId != null) {
      final deck = e.tapRect ?? _rectOf(_drawKey);
      final dest = e.drawPlayerId == widget.myUserId
          ? _cardSized(_rectOf(_handKey), _handW)
          : _seatFlightRect(e.drawPlayerId!);
      if (deck != null && dest != null) {
        for (var i = 0; i < e.drawCount; i++) {
          final fan = (i - (e.drawCount - 1) / 2) * 12.0;
          flights.add(_Flight(
            card: null,
            from: deck.shift(Offset(fan * 0.3, -i * 2.0)),
            to: dest.shift(Offset(fan, (i % 2) * 4.0)),
            toDiscard: false,
            delayMs: drawBaseMs + i * 300,
            durationMs: 600,
            sound: e.playedCard != null
                ? AudioEvent.cardPenalty
                : AudioEvent.cardDraw,
            drawPlayerId: e.drawPlayerId,
            revealCardId:
                i < e.revealCardIds.length ? e.revealCardIds[i] : null,
          ));
        }
      } else {
        // No geometry (shouldn't happen): reveal instantly, no pop-hiding.
        for (final id in e.revealCardIds) {
          if (_hiddenCardIds.remove(id)) _revealCardIds.add(id);
        }
      }
    }
    if (flights.isEmpty) {
      if (_queue.isNotEmpty) _startEvent(_queue.removeAt(0));
      return;
    }
    _flights = flights;
    AudioManager.instance.beginAnimation('uno-flights-$hashCode');
    _seqTotalMs = flights.map((f) => f.delayMs + f.durationMs).reduce(math.max);
    _fly.duration = Duration(milliseconds: _seqTotalMs);
    _fly.forward(from: 0);
  }

  /// Displayed hand count: final count minus cards still in flight /
  /// queued, so the badge increments as each card lands.
  int displayedCount(String playerId) {
    var pending = 0;
    for (final f in _flights) {
      if (f.drawPlayerId == playerId && !f.landed) pending++;
    }
    for (final e in _queue) {
      if (e.drawPlayerId == playerId) pending += e.drawCount;
    }
    final total = handCounts[playerId] ??
        (playerId == widget.myUserId ? myHand.length : 0);
    return math.max(0, total - pending);
  }

  /// Draw-pile badge: cards leave the pile as each flight starts.
  int get displayedDrawCount {
    var notYetLeft = 0;
    for (final f in _flights) {
      if (f.drawPlayerId != null && !f.started) notYetLeft++;
    }
    for (final e in _queue) {
      notYetLeft += e.drawCount;
    }
    return ((state['drawCount'] as num?)?.toInt() ?? 0) + notYetLeft;
  }

  @override
  void didUpdateWidget(covariant _UnoView old) {
    super.didUpdateWidget(old);
    if (moveSeq < _seenSeq) {
      // Server rejected our optimistic move: AppState rolled the state
      // back — kill flights/queue, the card is back in hand.
      _seenSeq = moveSeq;
      _flights = [];
      _queue.clear();
      _hiddenCardIds.clear();
      _fly.stop();
      AudioManager.instance.endAnimation('uno-flights-$hashCode');
      return;
    }
    if (moveSeq == _seenSeq) {
      // Confirmation of our own optimistic move (we pre-bumped moveSeq
      // to the server's value): never replay flights. Voluntary draw:
      // hold the revealed card back until its flight lands. Penalty
      // draw with a short deck: trim unstarted flights the server
      // couldn't deal.
      final wasOptimisticDraw = old.room.state?['optimisticDraw'] == true;
      if (wasOptimisticDraw && state['optimisticDraw'] != true) {
        final drawnId = state['myDrawnCardId'] as String?;
        final oldIds = ((old.room.state?['myHand'] as List?) ?? [])
            .map((e) => '${(e as Map)['id']}')
            .toSet();
        final newCards = myHand.where((c) => !oldIds.contains(c.id));
        final revealId =
            drawnId ?? (newCards.isEmpty ? null : newCards.first.id);
        if (revealId != null) {
          final flight = _flights.where((f) => f.drawPlayerId != null);
          if (flight.isNotEmpty && !flight.first.landed) {
            flight.first.revealCardId = revealId;
            _hiddenCardIds.add(revealId);
          } else {
            _revealCardIds.add(revealId);
          }
        }
      }
      final drew = state['lastDraw'] as Map?;
      if (drew != null && (drew['seq'] as num?)?.toInt() == moveSeq) {
        final serverCount = (drew['count'] as num?)?.toInt() ?? 0;
        final drawFlights =
            _flights.where((f) => f.drawPlayerId != null).toList();
        if (drawFlights.length > serverCount) {
          final excess = drawFlights.skip(serverCount).where((f) => !f.started);
          _flights.removeWhere(excess.contains);
        }
      }
      return;
    }
    _seenSeq = moveSeq;
    // One event per move: a throw AND its penalty draws (+2/+4), or a
    // voluntary draw. seq must match — a pass leaves lastPlayed/lastDraw
    // untouched and must not replay them. Our own optimistic moves
    // arrive here too, starting flights on tap.
    final played = state['lastPlayed'] as Map?;
    final drew = state['lastDraw'] as Map?;
    final hasPlayed =
        played != null && (played['seq'] as num?)?.toInt() == moveSeq;
    final drawCount =
        (drew != null && (drew['seq'] as num?)?.toInt() == moveSeq)
            ? ((drew['count'] as num?)?.toInt() ?? 0)
            : 0;
    if (hasPlayed || drawCount > 0) {
      final prevJson = old.room.state?['discardTop'] as Map?;
      final drawPlayerId = drawCount > 0 ? '${drew!['playerId']}' : null;
      // My penalty cards: hide until each flight lands + flips in.
      var revealIds = <String>[];
      if (drawPlayerId == widget.myUserId) {
        final oldIds = ((old.room.state?['myHand'] as List?) ?? [])
            .map((e) => '${(e as Map)['id']}')
            .toSet();
        revealIds = [
          for (final c in myHand)
            if (!oldIds.contains(c.id)) c.id
        ];
        _hiddenCardIds.addAll(revealIds);
      }
      final event = _SeqEvent(
        playedBy: hasPlayed ? '${played['playerId']}' : null,
        playedCard: hasPlayed
            ? UnoCard.fromJson(Map<String, dynamic>.from(played['card'] as Map))
            : null,
        previousDiscard: prevJson == null
            ? null
            : UnoCard.fromJson(Map<String, dynamic>.from(prevJson)),
        drawPlayerId: drawPlayerId,
        drawCount: drawCount,
        revealCardIds: revealIds,
        tapRect: _tapRect,
        unoCall: hasPlayed && (handCounts['${played['playerId']}'] ?? 0) == 1,
      );
      _tapRect = null;
      if (_flights.isEmpty) {
        _startEvent(event);
      } else {
        _queue.add(event); // next move waits its turn, no replacement
      }
    }
    final event = widget.room.lastEvent;
    if (event.contains('UNO')) {
      _unoBanner = 'UNO! 🃏';
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(milliseconds: 1700), () {
        if (mounted) setState(() => _unoBanner = null);
      });
    }
    if (!myTurn) _pendingWild = null;
  }

  @override
  void dispose() {
    AudioManager.instance.endAnimation('uno-flights-$hashCode');
    _pulse.dispose();
    _fly.dispose();
    _bannerTimer?.cancel();
    super.dispose();
  }

  Seat? seatOf(String id) {
    for (final s in widget.room.seats) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<Seat> get opponents {
    // Seat order starting after me, so play direction reads around table.
    final seats = widget.room.seats;
    final myIdx = seats.indexWhere((s) => s.id == widget.myUserId);
    if (myIdx < 0) return seats;
    return [
      for (var i = 1; i < seats.length; i++) seats[(myIdx + i) % seats.length]
    ];
  }

  Map<String, int> get handCounts => {
        for (final e in ((state['handCounts'] as Map?) ?? {}).entries)
          '${e.key}': (e.value as num).toInt()
      };

  Set<String> get unoIds =>
      ((state['unoPlayerIds'] as List?) ?? []).map((e) => '$e').toSet();

  List<UnoCard> get myHand {
    final cards = ((state['myHand'] as List?) ?? [])
        .map((e) => UnoCard.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return cards;
  }

  Set<String> get playableIds =>
      ((state['playableCardIds'] as List?) ?? []).map((e) => '$e').toSet();

  String get activeColor => state['activeColor'] as String? ?? 'red';
  bool get awaitingDecision => state['awaitingDrawDecision'] == true && myTurn;
  bool get pendingDraw => state['optimisticDraw'] == true;

  @override
  Widget build(BuildContext context) {
    final top = state['discardTop'] == null
        ? null
        : UnoCard.fromJson(
            Map<String, dynamic>.from(state['discardTop'] as Map));
    // Seat map: opponents in seat order after me (see file doc).
    final opps = opponents;
    Seat? topSeat, leftSeat, rightSeat;
    if (opps.length == 1) {
      topSeat = opps[0];
    } else if (opps.length == 2) {
      leftSeat = opps[0]; // Player 2
      rightSeat = opps[1]; // Player 3
    } else if (opps.length >= 3) {
      topSeat = opps[0]; // Player 2
      leftSeat = opps[1]; // Player 3
      rightSeat = opps[2]; // Player 4
    }
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      // Fill the height we're given (room shell bounds it for Uno);
      // unbounded (scroll) hosts fall back to screen height minus the
      // room chrome (header + chips + chat bar).
      final available = constraints.maxHeight.isFinite
          ? constraints.maxHeight
          : MediaQuery.sizeOf(context).height - 210;
      // Grow piles/hand a little when there's room; sizes depend on
      // height only, so they never change mid-game.
      _pileW = available >= 600 ? 66 : (available >= 500 ? 62 : 58);
      _handW = available >= 600 ? 70 : (available >= 500 ? 66 : 62);
      final middleH = math.max(132.0, _pileW * 1.45 + 36);
      final minContent = (topSeat != null ? 88.0 : 0) +
          38 + // status
          middleH +
          (_handW * 1.45 + 26) +
          38; // my identity
      // Cap the spread on very tall screens; floor at the fixed slots
      // (short screens scroll instead of overflowing).
      final height = available.clamp(minContent, 780.0);
      final table = SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (topSeat != null) _topSeatRow(topSeat, width),
            // Flexible spacers: opponent high, piles centred, hand low.
            // They flex with screen height only — turn/state changes
            // can never move anything.
            const Spacer(),
            _statusSlot(),
            _middleBand(top, leftSeat, rightSeat, middleH),
            const Spacer(),
            _handFan(width),
            _myIdentity(),
          ],
        ),
      );
      return Stack(
        key: _stackKey,
        clipBehavior: Clip.none,
        children: [
          if (available < minContent)
            SingleChildScrollView(child: table)
          else
            Align(alignment: Alignment.topCenter, child: table),
          for (var i = 0; i < _flights.length; i++) _flyingCard(i),
          if (_unoBanner != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.6, end: 1),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.elasticOut,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 26, vertical: 12),
                      decoration: BoxDecoration(
                        color: danger,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: const [
                          BoxShadow(color: Color(0x66000000), blurRadius: 18)
                        ],
                      ),
                      child: Text(_unoBanner!,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
              ),
            ),
          if (_pendingWild != null) _colorPicker(),
        ],
      );
    });
  }

  // -------------------------------------------------------------- opponents

  /// Top seat (2P Player 2 / 4P Player 2), centred. Fixed height.
  Widget _topSeatRow(Seat seat, double width) {
    return SizedBox(
      key: const ValueKey('uno-seat-top'),
      height: 88,
      child: Center(
        child: SizedBox(width: width * 0.62, child: _opponentSeat(seat)),
      ),
    );
  }

  /// Middle band: left seat | central piles | right seat, side seats
  /// vertically centred beside the piles. Fixed height, piles centred,
  /// nothing shifts on turn change. 2P has no side seats (piles alone).
  Widget _middleBand(
      UnoCard? top, Seat? leftSeat, Seat? rightSeat, double height) {
    if (leftSeat == null && rightSeat == null) {
      return SizedBox(height: height, child: _centreTable(top));
    }
    const sideWidth = 100.0;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            key: const ValueKey('uno-seat-left'),
            width: sideWidth,
            child:
                leftSeat == null ? null : _opponentSeat(leftSeat, side: true),
          ),
          Expanded(child: _centreTable(top)),
          SizedBox(
            key: const ValueKey('uno-seat-right'),
            width: sideWidth,
            child:
                rightSeat == null ? null : _opponentSeat(rightSeat, side: true),
          ),
        ],
      ),
    );
  }

  Widget _opponentSeat(Seat seat, {bool side = false}) {
    final count = displayedCount(seat.id);
    final active =
        widget.room.currentPlayerId == seat.id && widget.room.isPlaying;
    final shownBacks = math.min(count, side ? 5 : 7);
    final nameStyle = TextStyle(
        fontSize: 12.5,
        fontWeight: active ? FontWeight.w900 : FontWeight.w700,
        color: active ? context.pal.fg(lime) : context.pal.ink);
    return Column(
      key: _seatKey(seat.id),
      mainAxisSize: MainAxisSize.min,
      children: [
        // Fanned card backs, identity below them.
        SizedBox(
          key: ValueKey('uno-opponent-backs-${seat.id}'),
          height: 40,
          child: SizedBox(
            key: _backsKey(seat.id),
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (var i = 0; i < shownBacks; i++)
                  Transform.translate(
                    offset:
                        Offset((i - (shownBacks - 1) / 2) * (side ? 7 : 9), 0),
                    child: Transform.rotate(
                      angle: (i - (shownBacks - 1) / 2) * 0.09,
                      child: UnoCardBack(width: side ? 22 : 24),
                    ),
                  ),
                if (count == 0)
                  Text('🏆',
                      style: TextStyle(fontSize: 22, color: context.pal.ink)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (side)
          // Narrow slot: avatar + badge row, name underneath (centred).
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _turnRing(
                      active,
                      avatar(seat.displayName, seat.avatarColor, radius: 13),
                      13),
                  const SizedBox(width: 4),
                  _countBadge(count, uno: count == 1 && widget.room.isPlaying),
                ],
              ),
              Text(seat.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: nameStyle),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              _turnRing(active,
                  avatar(seat.displayName, seat.avatarColor, radius: 15), 15),
              const SizedBox(width: 5),
              Flexible(
                child: Text(seat.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: nameStyle),
              ),
              const SizedBox(width: 5),
              _countBadge(count, uno: count == 1 && widget.room.isPlaying),
            ],
          ),
      ],
    );
  }

  /// Fixed-size ring slot: same box whether the ring is lit or not,
  /// so the desk never shifts when the turn changes.
  Widget _turnRing(bool active, Widget child, double radius) {
    final size = radius * 2 + 10;
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, child) => Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: active
                    ? lime.withValues(alpha: 0.55 + _pulse.value * 0.45)
                    : Colors.transparent,
                width: 2.5),
            boxShadow: active
                ? [
                    BoxShadow(
                        color:
                            lime.withValues(alpha: 0.35 + _pulse.value * 0.3),
                        blurRadius: 10 + _pulse.value * 8)
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: child,
        ),
        child: child,
      ),
    );
  }

  Widget _countBadge(int count, {bool uno = false}) {
    return Container(
      key: ValueKey('uno-count-$count-${uno ? 'uno' : ''}'),
      constraints: const BoxConstraints(minWidth: 46, minHeight: 20),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: uno ? danger : context.pal.panel2,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(uno ? 'UNO!' : '🃏 $count',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: uno ? Colors.white : context.pal.ink)),
    );
  }

  // -------------------------------------------------------------- centre

  /// One small status line in a fixed-height slot above the desk.
  /// Pass lives here too (overlay, right) so nothing ever shifts.
  Widget _statusSlot() {
    final mustDraw =
        myTurn && !awaitingDecision && !pendingDraw && playableIds.isEmpty;
    final currentSeat = widget.room.currentPlayerId == null
        ? null
        : seatOf(widget.room.currentPlayerId!);
    final status = widget.room.isFinished
        ? (state['finalScore'] != null ? '🏆 +${state['finalScore']} pts' : '')
        : pendingDraw
            ? 'Drawing…'
            : awaitingDecision
                ? 'Play it or pass'
                : myTurn
                    ? (mustDraw ? 'No match — draw!' : 'Your turn')
                    : '${currentSeat?.displayName ?? '…'}…';
    return SizedBox(
      height: 38,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(status,
              key: const ValueKey('uno-status'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: myTurn ? context.pal.fg(lime) : context.pal.muted)),
          if (awaitingDecision && !_animating)
            Positioned(
              right: 4,
              child: FilledButton(
                key: const ValueKey('uno-pass'),
                onPressed: () {
                  AudioManager.instance.play(AudioEvent.buttonTap);
                  widget.sendMove({'action': 'pass'});
                },
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8)),
                child: const Text('Pass'),
              ),
            ),
        ],
      ),
    );
  }

  /// Piles in open space — no desk boundary/blob. Active colour is a
  /// subtle glow under the discard pile. Fixed height, no shift.
  Widget _centreTable(UnoCard? top) {
    final accent = unoColors[activeColor] ?? lime;
    final mustDraw =
        myTurn && !awaitingDecision && !pendingDraw && playableIds.isEmpty;
    final canDraw = myTurn && !awaitingDecision && !pendingDraw && !_animating;
    final throwFlight = _flights.where((f) => f.toDiscard && !f.landed);
    final queuedThrow = _queue.where((e) => e.playedCard != null);
    final prevDiscard = throwFlight.isNotEmpty
        ? throwFlight.first.previousDiscard
        : (queuedThrow.isNotEmpty ? queuedThrow.first.previousDiscard : null);
    // During a throw, the previous top stays visible underneath.
    final shownTop = prevDiscard ?? top;
    final shownTilt = prevDiscard != null
        ? (((moveSeq - 1) % 5) - 2) * 0.045
        : ((moveSeq % 5) - 2) * 0.045;
    return SizedBox(
      key: const ValueKey('uno-desk'),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Semantics(
            button: true,
            label: 'Draw a card',
            child: GestureDetector(
              key: const ValueKey('uno-draw-pile'),
              onTap: canDraw
                  ? () {
                      _tapRect = _rectOf(_drawKey);
                      widget.sendMove({'action': 'draw'});
                    }
                  : null,
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, child) => Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: mustDraw
                        ? [
                            BoxShadow(
                                color: lime.withValues(
                                    alpha: 0.45 + _pulse.value * 0.4),
                                blurRadius: 14 + _pulse.value * 8)
                          ]
                        : const [
                            BoxShadow(
                                color: Color(0x44000000),
                                offset: Offset(2, 3),
                                blurRadius: 5)
                          ],
                  ),
                  child: child,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                        left: 3, top: 3, child: UnoCardBack(width: _pileW)),
                    UnoCardBack(key: _drawKey, width: _pileW),
                    Positioned(
                      right: -6,
                      bottom: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                            color: context.pal.panel2,
                            borderRadius: BorderRadius.circular(999)),
                        child: Text('$displayedDrawCount',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: context.pal.ink)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 30),
          SizedBox(
            width: _pileW,
            height: _pileW * 1.45,
            child: shownTop == null
                ? null
                : Transform.rotate(
                    angle: shownTilt,
                    child: Container(
                      key: const ValueKey('uno-discard-top'),
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                                color: accent.withValues(alpha: 0.55),
                                blurRadius: 18,
                                spreadRadius: 2),
                            const BoxShadow(
                                color: Color(0x44000000),
                                offset: Offset(2, 3),
                                blurRadius: 5)
                          ]),
                      child: UnoCardFace(
                          key: _discardKey, card: shownTop, width: _pileW),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- my hand

  /// My identity row, below the hand fan (mirrors opponent seats:
  /// cards first, profile/username underneath). Fixed height.
  Widget _myIdentity() {
    final me = seatOf(widget.myUserId);
    final count = displayedCount(widget.myUserId);
    return SizedBox(
        key: const ValueKey('uno-my-identity'),
        height: 38,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _turnRing(
                myTurn && widget.room.isPlaying,
                avatar(me?.displayName ?? 'You', me?.avatarColor ?? '#B4FF39',
                    radius: 13),
                13),
            const SizedBox(width: 6),
            Text(me?.displayName ?? 'You',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: context.pal.ink)),
            const SizedBox(width: 6),
            _countBadge(count, uno: count == 1 && widget.room.isPlaying),
          ],
        ));
  }

  Widget _handFan(double width) {
    final hand = myHand;
    final cardW = _handW;
    final cardH = cardW * 1.45;
    if (hand.isEmpty) {
      return SizedBox(
          height: cardH + 26,
          child:
              const Center(child: Text('🏆', style: TextStyle(fontSize: 30))));
    }
    // Overlap step: spread to fit when possible, tighter + scrollable
    // when the hand grows.
    final fitStep =
        hand.length <= 1 ? cardW : (width - cardW) / (hand.length - 1);
    final step = fitStep.clamp(30.0, 54.0);
    final fanWidth = cardW + step * (hand.length - 1);
    final drawnId = state['myDrawnCardId'] as String?;
    return SizedBox(
      key: _handKey,
      height: cardH + 26,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(fanWidth, width),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < hand.length; i++)
                Positioned(
                  left: (math.max(fanWidth, width) - fanWidth) / 2 + i * step,
                  bottom: 0,
                  child: _handCard(hand[i], i, hand.length,
                      drawn: hand[i].id == drawnId),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _handCard(UnoCard card, int index, int total, {bool drawn = false}) {
    final playable =
        myTurn && !pendingDraw && !_animating && playableIds.contains(card.id);
    final dimmed = myTurn && !playable;
    final hidden = _hiddenCardIds.contains(card.id);
    final revealing = _revealCardIds.contains(card.id);
    final tilt = total <= 1 ? 0.0 : (index / (total - 1) - 0.5) * 0.16;
    return Semantics(
      button: true,
      label: '${card.label}${playable ? ', playable' : ''}',
      child: GestureDetector(
        key: ValueKey('uno-card-${card.id}'),
        onTap: playable ? () => _tapCard(card) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, playable ? -16 : 0, 0),
          child: Transform.rotate(
            angle: tilt,
            child: Opacity(
              // Unplayable stays readable: slight fade only. Playable
              // is told apart by lift + glow + full saturation.
              opacity: dimmed ? 0.82 : 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    if (playable)
                      BoxShadow(
                          color: (drawn ? gold : lime).withValues(alpha: 0.75),
                          blurRadius: 14)
                    else
                      const BoxShadow(
                          color: Color(0x33000000),
                          offset: Offset(1, 2),
                          blurRadius: 3),
                  ],
                ),
                child: Opacity(
                  // Drawn card stays invisible until its flight lands,
                  // then flips in (scaleX sweep) as the reveal.
                  opacity: hidden ? 0 : 1,
                  child: revealing
                      ? TweenAnimationBuilder<double>(
                          key: ValueKey('uno-reveal-${card.id}'),
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 380),
                          curve: Curves.easeOutCubic,
                          onEnd: () {
                            if (mounted && _revealCardIds.contains(card.id)) {
                              setState(() => _revealCardIds.remove(card.id));
                            }
                          },
                          builder: (_, t, child) => Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.001)
                              ..rotateY((1 - t) * math.pi / 2),
                            child: child,
                          ),
                          child: UnoCardFace(
                              key: _cardKey(card.id),
                              card: card,
                              width: _handW,
                              muted: dimmed),
                        )
                      : UnoCardFace(
                          key: _cardKey(card.id),
                          card: card,
                          width: _handW,
                          muted: dimmed),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _tapCard(UnoCard card) {
    _tapRect = _rectOf(_cardKey(card.id));
    if (card.isWild) {
      setState(() => _pendingWild = card);
    } else {
      widget.sendMove({'action': 'play', 'cardId': card.id});
    }
  }

  Widget _colorPicker() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _pendingWild = null),
        child: Container(
          color: const Color(0x99000000),
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.pal.panel,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Pick a colour',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: context.pal.ink)),
                const SizedBox(height: 14),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in unoColors.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Semantics(
                          button: true,
                          label: 'Choose ${entry.key}',
                          child: GestureDetector(
                            key: ValueKey('uno-color-${entry.key}'),
                            onTap: () {
                              final card = _pendingWild!;
                              setState(() => _pendingWild = null);
                              widget.sendMove({
                                'action': 'play',
                                'cardId': card.id,
                                'chosenColor': entry.key,
                              });
                            },
                            child: Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: entry.value,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 3),
                                boxShadow: [
                                  BoxShadow(
                                      color: entry.value.withValues(alpha: 0.6),
                                      blurRadius: 12)
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------- flight

  /// Card flying hand/opponent -> discard, or draw pile -> hand/opponent.
  /// Exact source/dest rects captured from the laid-out widgets, an arc
  /// path (quadratic bezier, control point lifted), size interpolated
  /// between the two rects, rotation settling onto the discard tilt.
  /// Transform/position only — no layout work per frame.
  Widget _flyingCard(int index) {
    final flight = _flights[index];
    final from = flight.from;
    final to = flight.to;
    // Arc control point: midpoint lifted toward the table centre.
    final mid = Offset.lerp(from.center, to.center, 0.5)!;
    final lift = (from.center - to.center).distance * 0.22 + 24;
    final control = mid + Offset(0, flight.toDiscard ? -lift : -lift * 0.7);
    final endTilt = ((moveSeq % 5) - 2) * 0.045;
    return AnimatedBuilder(
      animation: _fly,
      builder: (_, child) {
        // This flight's window on the sequence timeline; outside it the
        // card isn't airborne yet / has already landed.
        final local = (_elapsedMs - flight.delayMs) / flight.durationMs;
        if (local < 0 || local > 1) return const SizedBox.shrink();
        final t = Curves.easeInOutCubic.transform(local.clamp(0.0, 1.0));
        // Quadratic bezier centre.
        final a = Offset.lerp(from.center, control, t)!;
        final b = Offset.lerp(control, to.center, t)!;
        final centre = Offset.lerp(a, b, t)!;
        final width = from.width + (to.width - from.width) * t;
        // Slight grow mid-flight, settle exactly onto the dest rect.
        final scale = 1 + math.sin(t * math.pi) * 0.08;
        final angle =
            flight.toDiscard ? (1 - t) * 0.30 + endTilt * t : (1 - t) * -0.18;
        // Draw flights flip near the end (back -> face reveal happens in
        // the hand; here the back just turns edge-on as it lands).
        final flip =
            flight.toDiscard ? 0.0 : (t > 0.78 ? (t - 0.78) / 0.22 : 0.0);
        return Positioned(
          key: ValueKey('uno-flight-$index'),
          left: centre.dx - width / 2,
          top: centre.dy - width * 1.45 / 2,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: angle,
              child: Transform.scale(
                scale: scale,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.001)
                    ..rotateY(flip * math.pi / 2),
                  child: flight.card != null
                      ? UnoCardFace(card: flight.card!, width: width)
                      : UnoCardBack(width: width),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Flight {
  final UnoCard? card; // null = card back (a draw)
  final Rect from;
  final Rect to;
  final bool toDiscard;
  final UnoCard? previousDiscard; // shown under a card flying in
  final int delayMs; // start offset on the sequence timeline
  final int durationMs;
  final String? drawPlayerId; // set for draw flights (count increments)
  final AudioEvent? sound; // fired the frame this flight starts
  final AudioEvent? landSound; // fired the frame this flight lands
  String? revealCardId; // own drawn card revealed on landing
  bool started = false;
  bool landed = false;
  _Flight(
      {required this.card,
      required this.from,
      required this.to,
      required this.toDiscard,
      this.previousDiscard,
      required this.delayMs,
      required this.durationMs,
      this.drawPlayerId,
      this.sound,
      this.landSound,
      this.revealCardId});
}

/// One move's animation event: optional throw + optional multi-draw.
class _SeqEvent {
  final String? playedBy;
  final UnoCard? playedCard;
  final UnoCard? previousDiscard;
  final String? drawPlayerId;
  final int drawCount;
  final List<String> revealCardIds;
  final Rect? tapRect;
  final bool unoCall; // thrower is down to one card
  const _SeqEvent(
      {this.playedBy,
      this.playedCard,
      this.previousDiscard,
      this.drawPlayerId,
      this.drawCount = 0,
      this.revealCardIds = const [],
      this.tapRect,
      this.unoCall = false});
}
