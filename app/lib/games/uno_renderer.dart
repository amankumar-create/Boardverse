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
    const colorOrder = {'red': 0, 'yellow': 1, 'green': 2, 'blue': 3, 'wild': 4};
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
    final rect = RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(w * 0.14));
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
    final oval = Rect.fromCenter(
        center: Offset.zero, width: w * 1.25, height: h * 0.62);
    if (card.isWild) {
      // Four-colour oval, quadrant arcs.
      final cols = [unoColors['red']!, unoColors['blue']!,
          unoColors['yellow']!, unoColors['green']!];
      for (var i = 0; i < 4; i++) {
        canvas.drawArc(oval, i * math.pi / 2, math.pi / 2, true,
            Paint()..color = cols[i]);
      }
    } else {
      canvas.drawOval(oval,
          Paint()..color = Colors.white.withValues(alpha: 0.28));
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

  void _glyph(Canvas canvas, String text, Offset center, double fontSize,
      Color color,
      {bool shadow = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          color: color,
          shadows: shadow
              ? const [Shadow(color: Color(0x66000000), offset: Offset(1.5, 2), blurRadius: 2)]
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
    final rect = RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(w * 0.14));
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

class _UnoViewState extends State<_UnoView>
    with TickerProviderStateMixin {
  late final AnimationController _pulse;
  late final AnimationController _fly;
  int _seenSeq = -1;
  _Flight? _flight;
  String? _unoBanner;
  Timer? _bannerTimer;
  UnoCard? _pendingWild;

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
        vsync: this, duration: const Duration(milliseconds: 450));
  }

  @override
  void didUpdateWidget(covariant _UnoView old) {
    super.didUpdateWidget(old);
    if (moveSeq == _seenSeq) return;
    _seenSeq = moveSeq;
    // Animate the newest play/draw from its actor toward the centre/hand.
    final played = state['lastPlayed'] as Map?;
    final drew = state['lastDraw'] as Map?;
    if (played != null) {
      _flight = _Flight(
        card: UnoCard.fromJson(Map<String, dynamic>.from(played['card'] as Map)),
        fromPlayer: '${played['playerId']}',
        toDiscard: true,
      );
      _fly.forward(from: 0);
    } else if (drew != null && ((drew['count'] as num?)?.toInt() ?? 0) > 0) {
      _flight = _Flight(
          card: null, fromPlayer: '${drew['playerId']}', toDiscard: false);
      _fly.forward(from: 0);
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
  int get direction => (state['direction'] as num?)?.toInt() ?? 1;
  bool get awaitingDecision => state['awaitingDrawDecision'] == true && myTurn;

  @override
  Widget build(BuildContext context) {
    final top = state['discardTop'] == null
        ? null
        : UnoCard.fromJson(
            Map<String, dynamic>.from(state['discardTop'] as Map));
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _opponentsRow(width),
              const SizedBox(height: 8),
              _centreTable(top),
              const SizedBox(height: 6),
              _myHeader(),
              _handFan(width),
            ],
          ),
          if (_flight != null) _flyingCard(width),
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
    if (opps.isEmpty) return const SizedBox(height: 8);
    // 2P: centred. 3P: corners. 4P: left / top-centre / right thirds.
    return Row(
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
    );
  }

  Widget _opponentSeat(Seat seat) {
    final count = handCounts[seat.id] ?? 0;
    final active = widget.room.currentPlayerId == seat.id &&
        widget.room.isPlaying;
    final shownBacks = math.min(count, 7);
    return Column(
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
                Text('🏆', style: TextStyle(fontSize: 22, color: context.pal.ink)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            _turnRing(active, avatar(seat.displayName, seat.avatarColor, radius: 15)),
            const SizedBox(width: 5),
            Flexible(
              child: Text(seat.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      color: active
                          ? context.pal.fg(lime)
                          : context.pal.ink)),
            ),
            const SizedBox(width: 5),
            _countBadge(count, uno: unoIds.contains(seat.id)),
          ],
        ),
      ],
    );
  }

  Widget _turnRing(bool active, Widget child) {
    if (!active) return child;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Container(
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
              color: lime.withValues(alpha: 0.55 + _pulse.value * 0.45),
              width: 2.5),
          boxShadow: [
            BoxShadow(
                color: lime.withValues(alpha: 0.35 + _pulse.value * 0.3),
                blurRadius: 10 + _pulse.value * 8)
          ],
        ),
        child: child,
      ),
      child: child,
    );
  }

  Widget _countBadge(int count, {bool uno = false}) {
    return Container(
      key: ValueKey('uno-count-$count-${uno ? 'uno' : ''}'),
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

  Widget _centreTable(UnoCard? top) {
    final accent = unoColors[activeColor] ?? lime;
    final mustDraw = myTurn && !awaitingDecision && playableIds.isEmpty;
    final canDraw = myTurn && !awaitingDecision;
    final currentSeat = widget.room.currentPlayerId == null
        ? null
        : seatOf(widget.room.currentPlayerId!);
    final status = widget.room.isFinished
        ? (state['finalScore'] != null
            ? '🏆 +${state['finalScore']} pts'
            : '')
        : awaitingDecision
            ? 'Play it or pass'
            : myTurn
                ? (mustDraw ? 'No match — draw!' : 'Your turn')
                : '${currentSeat?.displayName ?? '…'}…';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        // Felt blob tinted by the active colour.
        color: Color.alphaBlend(
            accent.withValues(alpha: context.pal.light ? 0.16 : 0.20),
            context.pal.panel),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Direction + active colour.
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(direction >= 0 ? '↻' : '↺',
                  key: const ValueKey('uno-direction'),
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: context.pal.fg(accent))),
              Container(
                key: const ValueKey('uno-active-color'),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                        color: accent.withValues(alpha: 0.6), blurRadius: 10)
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 22),
          // Draw pile.
          Semantics(
            button: true,
            label: 'Draw a card',
            child: GestureDetector(
              key: const ValueKey('uno-draw-pile'),
              onTap: canDraw
                  ? () => widget.sendMove({'action': 'draw'})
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
                    const UnoCardBack(width: 58),
                    Positioned(
                      right: -8,
                      bottom: -8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                            color: context.pal.panel2,
                            borderRadius: BorderRadius.circular(999)),
                        child: Text('${state['drawCount'] ?? 0}',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: context.pal.ink)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 26),
          // Discard pile.
          if (top != null)
            Transform.rotate(
              angle: ((moveSeq % 5) - 2) * 0.045,
              child: Container(
                key: const ValueKey('uno-discard-top'),
                decoration: const BoxDecoration(boxShadow: [
                  BoxShadow(
                      color: Color(0x44000000),
                      offset: Offset(2, 3),
                      blurRadius: 5)
                ]),
                child: UnoCardFace(card: top, width: 58),
              ),
            ),
          const SizedBox(width: 22),
          // Status / pass.
          SizedBox(
            width: 76,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(status,
                    key: const ValueKey('uno-status'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: myTurn
                            ? context.pal.fg(lime)
                            : context.pal.muted)),
                if (awaitingDecision) ...[
                  const SizedBox(height: 6),
                  FilledButton(
                    key: const ValueKey('uno-pass'),
                    onPressed: () => widget.sendMove({'action': 'pass'}),
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8)),
                    child: const Text('Pass'),
                  ),
                ],
              ],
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
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _turnRing(myTurn && widget.room.isPlaying,
            avatar(me?.displayName ?? 'You', me?.avatarColor ?? '#B4FF39', radius: 13)),
        const SizedBox(width: 6),
        Text(me?.displayName ?? 'You',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: context.pal.ink)),
        const SizedBox(width: 6),
        _countBadge(count, uno: unoIds.contains(widget.myUserId)),
      ],
    );
  }

  Widget _handFan(double width) {
    final hand = myHand;
    const cardW = 62.0;
    const cardH = cardW * 1.45;
    if (hand.isEmpty) {
      return const SizedBox(
          height: 60,
          child: Center(child: Text('🏆', style: TextStyle(fontSize: 30))));
    }
    // Overlap step: spread to fit when possible, tighter + scrollable
    // when the hand grows.
    final fitStep = hand.length <= 1
        ? cardW
        : (width - cardW) / (hand.length - 1);
    final step = fitStep.clamp(30.0, 48.0);
    final fanWidth = cardW + step * (hand.length - 1);
    final drawnId = state['myDrawnCardId'] as String?;
    return SizedBox(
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
    final playable = myTurn && playableIds.contains(card.id);
    final dimmed = myTurn && !playable;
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
                          color: (drawn ? gold : lime)
                              .withValues(alpha: 0.75),
                          blurRadius: 14)
                    else
                      const BoxShadow(
                          color: Color(0x33000000),
                          offset: Offset(1, 2),
                          blurRadius: 3),
                  ],
                ),
                child: UnoCardFace(card: card, width: 62),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _tapCard(UnoCard card) {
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
                                      color: entry.value
                                          .withValues(alpha: 0.6),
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
  /// Positions are fractions of the table width; exact seat geometry is
  /// approximated (opponents top, me bottom, piles centre) which reads
  /// perfectly well at 450ms.
  Widget _flyingCard(double width) {
    final flight = _flight!;
    final opps = opponents;
    final oppIdx = opps.indexWhere((s) => s.id == flight.fromPlayer);
    final isMe = flight.fromPlayer == widget.myUserId;
    final seatX = isMe
        ? width / 2
        : opps.length <= 1
            ? width / 2
            : width * (oppIdx + 0.5) / opps.length;
    final seatY = isMe ? 430.0 : 30.0;
    const centreX = 0.56; // discard pile, fraction of width
    const centreY = 185.0;
    const drawX = 0.40;
    return AnimatedBuilder(
      animation: _fly,
      builder: (_, child) {
        final t = Curves.easeOutCubic.transform(_fly.value);
        final fromX = flight.toDiscard ? seatX : width * drawX;
        final fromY = flight.toDiscard ? centreY - (centreY - seatY) : centreY;
        final toX = flight.toDiscard ? width * centreX : seatX;
        final toY = flight.toDiscard ? centreY : seatY;
        final x = fromX + (toX - fromX) * t;
        final y = (flight.toDiscard ? seatY : fromY) +
            (toY - (flight.toDiscard ? seatY : fromY)) * t;
        return Positioned(
          left: x - 29,
          top: y - 42,
          child: IgnorePointer(
            child: Opacity(
              opacity: _fly.value >= 1 ? 0 : 1,
              child: Transform.rotate(
                angle: (1 - t) * 0.35,
                child: flight.card != null
                    ? UnoCardFace(card: flight.card!, width: 58)
                    : const UnoCardBack(width: 58),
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
  final String fromPlayer;
  final bool toDiscard;
  const _Flight(
      {required this.card, required this.fromPlayer, required this.toDiscard});
}
