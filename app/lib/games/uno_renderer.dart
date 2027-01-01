import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

/// Uno renderer — Plato-Ocho-style table composition, original art:
/// opponents fanned around the top (avatar, name, card count, card backs),
/// draw + discard piles on a central felt blob with the active colour and
/// direction, and my hand as an overlapping fan along the bottom. Playable
/// cards lift and glow; the rest dim. Server state is per-viewer: my hand
/// is real, opponents are counts only.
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
  const UnoCardFace({super.key, required this.card, this.width = 64});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 1.45,
      child: CustomPaint(painter: _CardFacePainter(card)),
    );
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
  _Flight? _flight;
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
  final Map<String, GlobalKey> _cardKeys = {};
  Rect? _tapRect; // tapped card / deck rect, captured before sendMove
  String? _hiddenCardId; // drawn card held back until its flight lands
  String? _revealCardId; // just-drawn card flipping into the hand

  GlobalKey _seatKey(String id) => _seatKeys.putIfAbsent(id, GlobalKey.new);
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
    // Slower, smoother flight (was a jittery 450ms).
    _fly = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _flight = null;
            if (_hiddenCardId != null) {
              _revealCardId = _hiddenCardId;
              _hiddenCardId = null;
            }
          });
        }
      });
  }

  /// Card-sized rect centred on a seat/hand area (flight endpoint).
  Rect? _cardSized(Rect? area, double width) => area == null
      ? null
      : Rect.fromCenter(
          center: area.center, width: width, height: width * 1.45);

  void _startFlight(_Flight flight) {
    _flight = flight;
    _fly.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant _UnoView old) {
    super.didUpdateWidget(old);
    if (moveSeq < _seenSeq) {
      // Server rejected our optimistic move: AppState rolled the state
      // back — kill the flight, the card is back in hand.
      _seenSeq = moveSeq;
      _flight = null;
      _hiddenCardId = null;
      _fly.stop();
      return;
    }
    if (moveSeq == _seenSeq) {
      // Confirmation of our own optimistic move (we pre-bumped moveSeq
      // to the server's value): never replay the flight. If it was a
      // draw, hold the revealed card back until the card-back flight
      // lands, then flip it in.
      final wasOptimisticDraw = old.room.state?['optimisticDraw'] == true;
      if (wasOptimisticDraw && state['optimisticDraw'] != true) {
        final drawnId = state['myDrawnCardId'] as String?;
        final oldIds = ((old.room.state?['myHand'] as List?) ?? [])
            .map((e) => '${(e as Map)['id']}')
            .toSet();
        final newCard = myHand.where((c) => !oldIds.contains(c.id));
        final revealId = drawnId ?? (newCard.isEmpty ? null : newCard.first.id);
        if (revealId != null) {
          if (_flight != null && _fly.isAnimating) {
            _hiddenCardId = revealId;
          } else {
            _revealCardId = revealId;
          }
        }
      }
      return;
    }
    _seenSeq = moveSeq;
    // Animate the newest play/draw from its actor toward the centre/hand.
    // seq must match this move — a pass leaves lastPlayed untouched and
    // must not replay it. Our own optimistic moves arrive here too (the
    // optimistic state bumps moveSeq), starting the flight on tap.
    final played = state['lastPlayed'] as Map?;
    final drew = state['lastDraw'] as Map?;
    if (played != null && (played['seq'] as num?)?.toInt() == moveSeq) {
      final playerId = '${played['playerId']}';
      final card =
          UnoCard.fromJson(Map<String, dynamic>.from(played['card'] as Map));
      final from = (playerId == widget.myUserId
              ? (_tapRect ?? _rectOf(_cardKey(card.id)) ?? _rectOf(_handKey))
              : _cardSized(_rectOf(_seatKey(playerId)), 40)) ??
          _cardSized(_rectOf(_handKey), 62);
      final to = _rectOf(_discardKey);
      if (from != null && to != null) {
        // Keep the PREVIOUS discard visible underneath while the new
        // card flies in (optimistic state already swapped discardTop,
        // which used to make the old top vanish mid-throw).
        final prevJson = old.room.state?['discardTop'] as Map?;
        _startFlight(_Flight(
            card: card,
            from: from,
            to: to,
            toDiscard: true,
            previousDiscard: prevJson == null
                ? null
                : UnoCard.fromJson(Map<String, dynamic>.from(prevJson))));
      }
      _tapRect = null;
    } else if (drew != null &&
        (drew['seq'] as num?)?.toInt() == moveSeq &&
        ((drew['count'] as num?)?.toInt() ?? 0) > 0) {
      final playerId = '${drew['playerId']}';
      final from = _tapRect ?? _rectOf(_drawKey);
      final to = playerId == widget.myUserId
          ? _cardSized(_rectOf(_handKey), 62)
          : _cardSized(_rectOf(_seatKey(playerId)), 40);
      if (from != null && to != null) {
        _startFlight(_Flight(card: null, from: from, to: to, toDiscard: false));
      }
      _tapRect = null;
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
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Stack(
        key: _stackKey,
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _opponentsRow(width),
              _statusSlot(),
              _centreTable(top),
              const SizedBox(height: 6),
              _myHeader(),
              _handFan(width),
            ],
          ),
          if (_flight != null) _flyingCard(),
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

  Widget _opponentsRow(double width) {
    final opps = opponents;
    if (opps.isEmpty) return const SizedBox(height: 88);
    // 2P: centred. 3P: corners. 4P: left / top-centre / right thirds.
    return SizedBox(
        height: 88,
        child: Row(
          mainAxisAlignment: opps.length == 1
              ? MainAxisAlignment.center
              : MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final seat in opps)
              SizedBox(
                width: opps.length == 1 ? width * 0.5 : width / opps.length,
                child: _opponentSeat(seat),
              ),
          ],
        ));
  }

  Widget _opponentSeat(Seat seat) {
    final count = handCounts[seat.id] ?? 0;
    final active =
        widget.room.currentPlayerId == seat.id && widget.room.isPlaying;
    final shownBacks = math.min(count, 7);
    return Column(
      key: _seatKey(seat.id),
      mainAxisSize: MainAxisSize.min,
      children: [
        // Fanned card backs.
        SizedBox(
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < shownBacks; i++)
                Transform.translate(
                  offset: Offset((i - (shownBacks - 1) / 2) * 9, 0),
                  child: Transform.rotate(
                    angle: (i - (shownBacks - 1) / 2) * 0.09,
                    child: const UnoCardBack(width: 24),
                  ),
                ),
              if (count == 0)
                Text('🏆',
                    style: TextStyle(fontSize: 22, color: context.pal.ink)),
            ],
          ),
        ),
        const SizedBox(height: 4),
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
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      color: active ? context.pal.fg(lime) : context.pal.ink)),
            ),
            const SizedBox(width: 5),
            _countBadge(count, uno: unoIds.contains(seat.id)),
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
          if (awaitingDecision)
            Positioned(
              right: 4,
              child: FilledButton(
                key: const ValueKey('uno-pass'),
                onPressed: () => widget.sendMove({'action': 'pass'}),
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

  /// Desk = draw pile + discard pile only. Active colour is the desk
  /// tint/glow; no direction/colour buttons. Fixed height.
  Widget _centreTable(UnoCard? top) {
    final accent = unoColors[activeColor] ?? lime;
    final mustDraw =
        myTurn && !awaitingDecision && !pendingDraw && playableIds.isEmpty;
    final canDraw = myTurn && !awaitingDecision && !pendingDraw;
    final flyingIn = (_flight?.toDiscard ?? false) ? _flight : null;
    // During a throw, the previous top stays visible underneath.
    final shownTop = flyingIn?.previousDiscard ?? top;
    final shownTilt = flyingIn?.previousDiscard != null
        ? (((moveSeq - 1) % 5) - 2) * 0.045
        : ((moveSeq % 5) - 2) * 0.045;
    return Container(
      key: const ValueKey('uno-desk'),
      height: 116,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
            accent.withValues(alpha: context.pal.light ? 0.16 : 0.20),
            context.pal.panel),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 2),
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 18)
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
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
                    const Positioned(
                        left: 3, top: 3, child: UnoCardBack(width: 58)),
                    UnoCardBack(key: _drawKey, width: 58),
                    Positioned(
                      right: -6,
                      bottom: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                            color: context.pal.panel2,
                            borderRadius: BorderRadius.circular(999)),
                        child: Text('${state['drawCount'] ?? 0}',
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
            width: 58,
            height: 58 * 1.45,
            child: shownTop == null
                ? null
                : Transform.rotate(
                    angle: shownTilt,
                    child: Container(
                      key: const ValueKey('uno-discard-top'),
                      decoration: const BoxDecoration(boxShadow: [
                        BoxShadow(
                            color: Color(0x44000000),
                            offset: Offset(2, 3),
                            blurRadius: 5)
                      ]),
                      child: UnoCardFace(
                          key: _discardKey, card: shownTop, width: 58),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- my hand

  Widget _myHeader() {
    final me = seatOf(widget.myUserId);
    final count = handCounts[widget.myUserId] ?? myHand.length;
    return SizedBox(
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
            _countBadge(count, uno: unoIds.contains(widget.myUserId)),
          ],
        ));
  }

  Widget _handFan(double width) {
    final hand = myHand;
    const cardW = 62.0;
    const cardH = cardW * 1.45;
    if (hand.isEmpty) {
      return const SizedBox(
          height: cardH + 26,
          child:
              Center(child: Text('🏆', style: TextStyle(fontSize: 30))));
    }
    // Overlap step: spread to fit when possible, tighter + scrollable
    // when the hand grows.
    final fitStep =
        hand.length <= 1 ? cardW : (width - cardW) / (hand.length - 1);
    final step = fitStep.clamp(30.0, 48.0);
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
    final playable = myTurn && !pendingDraw && playableIds.contains(card.id);
    final dimmed = myTurn && !playable;
    final hidden = card.id == _hiddenCardId;
    final revealing = card.id == _revealCardId;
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
              opacity: dimmed ? 0.45 : 1,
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
                            if (mounted && _revealCardId == card.id) {
                              setState(() => _revealCardId = null);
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
                              key: _cardKey(card.id), card: card, width: 62),
                        )
                      : UnoCardFace(
                          key: _cardKey(card.id), card: card, width: 62),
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
  Widget _flyingCard() {
    final flight = _flight!;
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
        final t = Curves.easeInOutCubic.transform(_fly.value);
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
  const _Flight(
      {required this.card,
      required this.from,
      required this.to,
      required this.toDiscard,
      this.previousDiscard});
}
