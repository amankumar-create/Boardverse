import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';
import 'dice.dart';

/// Snakes & Ladders. Dice tumble starts instantly on tap (~1.5s) and
/// settles on the server number; token positions stay frozen at their
/// pre-roll squares until the die lands, then reveal the move.
Widget snakesRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _SnakesBoard(room: room, myUserId: myUserId, sendMove: sendMove);

class _SnakesBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _SnakesBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_SnakesBoard> createState() => _SnakesBoardState();
}

class _SnakesBoardState extends State<_SnakesBoard> {
  int _rollSignal = 0;
  int _resultSeq = 0;
  int? _rollResult;
  bool _diceRolling = false;

  /// Pre-roll positions shown while the die tumbles.
  List<int>? _frozenPositions;

  List<int> _positionsOf(Room room) =>
      ((room.state!['positions'] as List?) ?? [])
          .map((e) => (e as num).toInt())
          .toList();

  @override
  void didUpdateWidget(_SnakesBoard old) {
    super.didUpdateWidget(old);
    if (old.room.code != widget.room.code) {
      _frozenPositions = null;
      _diceRolling = false;
      return;
    }
    // A roll landed: positions/dice/event changed in one update.
    // Keyed on the server's monotonic rollSeq — the lastEvent string
    // can repeat verbatim, and the winning roll's event ("Reached
    // 100…") doesn't start with "Rolled" at all; both previously left
    // the die tumbling forever. Event check is the old-server fallback.
    final oldSeq = (old.room.state!['rollSeq'] as num?)?.toInt();
    final newSeq = (widget.room.state!['rollSeq'] as num?)?.toInt();
    final rolled = (oldSeq != null && newSeq != null)
        ? newSeq != oldSeq
        : (widget.room.lastEvent != old.room.lastEvent &&
            widget.room.lastEvent.startsWith('Rolled'));
    if (!rolled) return;
    _rollResult = (widget.room.state!['dice'] as num?)?.toInt();
    _resultSeq++;
    if (!_diceRolling) {
      // Opponent/bot roll: freeze tokens where they were, tumble now.
      _frozenPositions = _positionsOf(old.room);
      _diceRolling = true;
      _rollSignal++;
    }
    // My roll: positions were frozen at tap time; result feeds the die.
  }

  void _onDiceRollingChanged(bool rolling) {
    _diceRolling = rolling;
    if (rolling) {
      // Button label/enabled derive from _diceRolling in build(); this
      // callback fires during build, so rebuild next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    if (mounted) {
      // Reveal = token animation start: sound fires with it, and the
      // reveal is registered so turn/win sounds wait for it to land.
      // (Called before the dice animation is released.)
      final event = widget.room.lastEvent;
      AudioManager.instance.beginAnimation('snakes-reveal-$hashCode');
      AudioManager.instance.play(event.contains('snake bite')
          ? AudioEvent.tokenCapture
          : event.contains('climbed a ladder')
              ? AudioEvent.phaseChange
              : AudioEvent.tokenMove);
      _frozenPositions = null; // reveal the move
      // Settle can land during build (slow-server result arrival);
      // setState then would throw, so defer only in that phase.
      if (WidgetsBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
      // Release after the 350ms reveal (onEnd below may not fire if
      // the token's container didn't implicitly animate).
      Future.delayed(const Duration(milliseconds: 380), () {
        AudioManager.instance.endAnimation('snakes-reveal-$hashCode');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final positions = _frozenPositions ?? _positionsOf(room);
    final dice = (state['dice'] as num?)?.toInt() ?? 0;
    final snakes = (state['snakes'] as Map?) ?? {};
    final ladders = (state['ladders'] as Map?) ?? {};
    final myTurn = room.isMyTurn(widget.myUserId);

    // Square numbers in display order (top row 100..91 alternating).
    final squares = <int>[];
    for (var row = 9; row >= 0; row--) {
      final base = row * 10;
      if (row.isOdd) {
        for (var c = 10; c >= 1; c--) {
          squares.add(base + c);
        }
      } else {
        for (var c = 1; c <= 10; c++) {
          squares.add(base + c);
        }
      }
    }

    return Column(
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final cell = constraints.maxWidth / 10;
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 10, crossAxisSpacing: 3, mainAxisSpacing: 3),
            itemCount: 100,
            itemBuilder: (_, i) {
              final sq = squares[i];
              final marker = snakes.containsKey('$sq')
                  ? '🐍'
                  : ladders.containsKey('$sq')
                      ? '🪜'
                      : sq == 100
                          ? '🏆'
                          : '';
              final tokensHere = <int>[
                for (var s = 0; s < positions.length; s++)
                  if (positions[s] == sq) s,
              ];
              return Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: i.isEven ? context.pal.panel : context.pal.panel2,
                  border: Border.all(color: context.pal.border),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Stack(
                  children: [
                    Text('$sq',
                        style: TextStyle(
                            fontSize: cell * 0.3, color: context.pal.muted)),
                    if (marker.isNotEmpty)
                      Positioned(
                          right: 0,
                          top: 0,
                          child: Text(marker,
                              style: TextStyle(fontSize: cell * 0.38))),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: Row(
                        children: tokensHere
                            .map((s) => AnimatedContainer(
                                  key: ValueKey('snakes-token-$s'),
                                  onEnd: () => AudioManager.instance
                                      .endAnimation('snakes-reveal-$hashCode'),
                                  duration: const Duration(milliseconds: 350),
                                  curve: Curves.easeOutBack,
                                  width: cell * 0.4,
                                  height: cell * 0.4,
                                  margin: const EdgeInsets.only(right: 2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: seatColors[s % seatColors.length],
                                    border: Border.all(
                                        color: Colors.black, width: 1.5),
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        }),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DiceTumbler(
              value: dice,
              rollSignal: _rollSignal,
              result: _rollResult,
              resultSeq: _resultSeq,
              size: 46,
              onRollingChanged: _onDiceRollingChanged,
            ),
            const SizedBox(width: 16),
            Flexible(
              child: FilledButton(
                onPressed: (myTurn && !_diceRolling)
                    ? () {
                        // Freeze tokens + tumble this frame; the server
                        // number settles the die when it arrives.
                        setState(() {
                          _frozenPositions = _positionsOf(widget.room);
                          _rollResult = null;
                          _diceRolling = true;
                          _rollSignal++;
                        });
                        widget.sendMove({'action': 'roll'});
                      }
                    : null,
                child: Text(
                    _diceRolling
                        ? 'Rolling…'
                        : myTurn
                            ? 'Roll dice'
                            : 'Waiting…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
