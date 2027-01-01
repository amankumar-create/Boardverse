import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../theme.dart';

/// Shared dice tumble (Ludo, Snakes & Ladders).
///
/// Standing rule for server-random outcomes: the animation starts the
/// instant the player taps (or the moment an opponent's roll lands) and
/// runs ~[diceTumbleDuration]; the server's number arrives meanwhile and
/// is what the die settles on. If the server is slower than the tumble,
/// the die keeps tumbling gently until the result lands, then settles.
///
/// Usage: bump [rollSignal] to start a tumble. Pass the server result via
/// [result] + [resultSeq] (seq must change per roll — the same face can
/// legitimately repeat). [onRollingChanged] lets the board freeze token
/// movement until the die has settled.
const diceTumbleDuration = Duration(milliseconds: 1500);

/// Hard cap on a tumble. If the result feed is ever missed (identical
/// event string, reconnect replay, lost broadcast), the die settles on
/// the server face ([DiceTumbler.value]) instead of spinning forever
/// with the board locked in "Rolling…".
const diceRollTimeout = Duration(milliseconds: 3000);

class DiceTumbler extends StatefulWidget {
  /// Last settled server face (0 = never rolled).
  final int value;

  /// Increment to start a tumble immediately.
  final int rollSignal;

  /// Server result for the in-flight roll, once known.
  final int? result;

  /// Changes every time a fresh [result] arrives.
  final int resultSeq;

  final double size;
  final ValueChanged<bool>? onRollingChanged;

  const DiceTumbler({
    super.key,
    required this.value,
    required this.rollSignal,
    this.result,
    this.resultSeq = 0,
    this.size = 46,
    this.onRollingChanged,
  });

  @override
  State<DiceTumbler> createState() => _DiceTumblerState();
}

class _DiceTumblerState extends State<DiceTumbler>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _faceTimer;
  Timer? _timeoutTimer;
  final _rng = math.Random();
  bool _rolling = false;
  int _face = 0;
  int? _result;
  bool _tumbleDone = false;

  @override
  void initState() {
    super.initState();
    _face = widget.value;
    _ctrl = AnimationController(vsync: this, duration: diceTumbleDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _tumbleDone = true;
          _maybeSettle();
        }
      });
  }

  @override
  void didUpdateWidget(DiceTumbler old) {
    super.didUpdateWidget(old);
    if (widget.resultSeq != old.resultSeq && widget.result != null) {
      _result = widget.result;
      if (_rolling) {
        _maybeSettle();
      } else {
        // Late result after a timeout settle: snap to the true face.
        _face = widget.result!;
      }
    }
    if (widget.rollSignal != old.rollSignal) {
      _start();
    } else if (!_rolling && widget.resultSeq == old.resultSeq) {
      // Idle sync only — a fresh result just settled the face above and
      // widget.value may still be the pre-roll face.
      _face = widget.value;
    }
  }

  void _start() {
    // Sound starts with the tumble, same frame — own tap and
    // opponent broadcast both land here.
    AudioManager.instance.beginAnimation('dice-$hashCode');
    AudioManager.instance.play(AudioEvent.diceRoll);
    _rolling = true;
    _tumbleDone = false;
    // A result that arrived with the signal (opponent roll broadcast)
    // is already known; a local tap waits for the server.
    _result = widget.result;
    widget.onRollingChanged?.call(true);
    _ctrl.forward(from: 0);
    _scheduleFace();
    // Safety net: never stay in "Rolling…" past the cap, whatever the
    // result feed did. Settles on the known result, else the server
    // face currently in state.
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(diceRollTimeout, () {
      if (!mounted || !_rolling) return;
      _result ??= widget.value;
      _tumbleDone = true;
      _maybeSettle();
    });
  }

  /// Faces cycle fast, then decelerate as the tumble runs out.
  void _scheduleFace() {
    _faceTimer?.cancel();
    if (!_rolling) return;
    final t = _ctrl.value.clamp(0.0, 1.0);
    final interval = Duration(milliseconds: (55 + t * t * 190).round());
    _faceTimer = Timer(interval, () {
      if (!mounted || !_rolling) return;
      setState(() {
        var next = 1 + _rng.nextInt(6);
        if (next == _face) next = next % 6 + 1;
        _face = next;
      });
      _scheduleFace();
    });
  }

  void _maybeSettle() {
    // Settle only when BOTH the full tumble ran and the server result
    // is in. Result early -> controller completion settles. Server slow
    // -> face timer keeps cycling gently until the result lands here.
    if (!_rolling || !_tumbleDone || _result == null) return;
    _faceTimer?.cancel();
    _timeoutTimer?.cancel();
    // Land sound at the settle moment. Notify first so the board can
    // register its token slide/reveal animation, THEN release queued
    // sounds — the your-turn ding waits for die + slide, in order.
    AudioManager.instance.play(AudioEvent.diceLand);
    setState(() {
      _rolling = false;
      _face = _result!;
    });
    widget.onRollingChanged?.call(false);
    AudioManager.instance.endAnimation('dice-$hashCode');
  }

  @override
  void dispose() {
    AudioManager.instance.endAnimation('dice-$hashCode');
    _faceTimer?.cancel();
    _timeoutTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        if (!_rolling) return child!;
        final t = _ctrl.value;
        // Bounce + spin that decay as the die settles.
        final decay = 1 - t;
        final bounce = math.sin(t * math.pi * 5) * 7 * decay;
        final angle = math.sin(t * math.pi * 6) * 0.38 * decay;
        final scale = 1 + math.sin(t * math.pi * 4) * 0.10 * decay;
        return Transform.translate(
          offset: Offset(0, -bounce.abs()),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: DiceFace(value: _face, size: widget.size),
    );
  }
}

/// Plain dice face (pips), shared by both dice games.
class DiceFace extends StatelessWidget {
  final int value;
  final double size;
  const DiceFace({super.key, required this.value, required this.size});

  @override
  Widget build(BuildContext context) {
    const pips = {
      1: [4],
      2: [0, 8],
      3: [0, 4, 8],
      4: [0, 2, 6, 8],
      5: [0, 2, 4, 6, 8],
      6: [0, 2, 3, 5, 6, 8],
    };
    return Container(
      key: ValueKey('dice-face-$value'),
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7EC),
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(color: context.pal.border),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2))
        ],
      ),
      child: value < 1 || value > 6
          ? Icon(Icons.casino, size: size * 0.55, color: Colors.black54)
          : GridView.count(
              crossAxisCount: 3,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < 9; i++)
                  Center(
                    child: Container(
                      width: size * 0.15,
                      height: size * 0.15,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: pips[value]!.contains(i)
                            ? (value == 1
                                ? const Color(0xFFFF4747)
                                : Colors.black87)
                            : Colors.transparent,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
