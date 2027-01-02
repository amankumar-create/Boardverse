import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Battleship renderer: secret placement, then alternating shots.
///
/// Placement is edited locally (the server only ever sees the final
/// fleet): a random draft fleet is already afloat, 🎲 Shuffle re-rolls
/// it instantly, tapping a ship selects it, tapping a cell moves the
/// selected ship's bow there, ⟳ Rotate turns it in place (first pivot
/// that fits), and Ready sends the full placement list. Battle shows
/// the enemy grid big (tap to fire) over my own grid small (incoming
/// shots). The enemy fleet is never in client state — only my shots'
/// hit/miss results and sunk ships' outlines — so there is nothing
/// here to peek at.
///
/// Optimistic/audio: firing renders a pending crosshair + shell whoosh
/// the instant of the tap (see optimistic.dart, which pre-bumps
/// moveSeq); the server reveal on that same seq plays the splash /
/// boom / sunk horn synced to its animation. An opponent shot animates
/// on broadcast once (shell streak, then impact), deduped by moveSeq;
/// first load / reconnect adopts the position silently.
Widget battleshipRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _BattleshipBoard(room: room, myUserId: myUserId, sendMove: sendMove);

const _size = 10;
const _fleetLengths = [5, 4, 3, 3, 2];
const _shipNames = ['Carrier', 'Battleship', 'Cruiser', 'Submarine', 'Destroyer'];

class _Ship {
  final String name;
  final int length;
  final int row;
  final int col;
  final bool horizontal;
  const _Ship(this.name, this.length, this.row, this.col, this.horizontal);

  List<int> get cells => [
        for (var k = 0; k < length; k++)
          (horizontal ? row : row + k) * _size + (horizontal ? col + k : col)
      ];

  _Ship moved(int row, int col, bool horizontal) =>
      _Ship(name, length, row, col, horizontal);
}

class _BattleshipBoard extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _BattleshipBoard(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_BattleshipBoard> createState() => _BattleshipBoardState();
}

class _BattleshipBoardState extends State<_BattleshipBoard>
    with SingleTickerProviderStateMixin {
  static const _impactMs = 320; // incoming shell flight before impact

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _animKind = null);
        AudioManager.instance.endAnimation('battleship-shot-$hashCode');
      }
    });

  /// Last moveSeq already animated (or adopted on first load/reconnect).
  int _animSeq = 0;

  /// Seq of my optimistic shot still awaiting its server reveal.
  int? _awaitingSeq;
  String? _animKind; // pending|miss|hit|sunk|incomingMiss|incomingHit|incomingSunk
  int? _animCell;
  bool _animOnEnemy = true;
  List<int> _animSunkCells = const [];
  Timer? _impactTimer;

  // Local placement editing (server sees only the confirmed fleet).
  List<_Ship> _localFleet = const [];
  int _selected = 0;
  bool _dirty = false;
  String _serverFleetSig = '';
  String _phase = '';

  final math.Random _random = math.Random();

  int _seqOf(Room room) => (room.state?['moveSeq'] as num?)?.toInt() ?? 0;
  String _phaseOf(Room room) => room.state?['phase'] as String? ?? 'PLACEMENT';
  int get _mySeat => widget.room.seatOf(widget.myUserId);

  List<_Ship> _parseFleet(Room room) {
    final raw = (room.state?['myFleet'] as List?) ?? const [];
    return [
      for (final entry in raw)
        () {
          final ship = Map<String, dynamic>.from(entry as Map);
          final cells = ((ship['cells'] as List?) ?? const [])
              .map((e) => (e as num).toInt())
              .toList()
            ..sort();
          final length = (ship['length'] as num?)?.toInt() ?? cells.length;
          final first = cells.isEmpty ? 0 : cells.first;
          final horizontal =
              cells.length < 2 || cells[1] == cells[0] + 1;
          return _Ship(ship['name'] as String? ?? 'Ship', length,
              first ~/ _size, first % _size, horizontal);
        }()
    ];
  }

  String _fleetSig(Room room) =>
      _parseFleet(room).map((s) => s.cells.join(',')).join('|');

  @override
  void initState() {
    super.initState();
    // First load / rejoin: adopt silently, never replay shots or sounds.
    _animSeq = _seqOf(widget.room);
    _phase = _phaseOf(widget.room);
    _localFleet = _parseFleet(widget.room);
    _serverFleetSig = _fleetSig(widget.room);
  }

  @override
  void dispose() {
    _impactTimer?.cancel();
    AudioManager.instance.endAnimation('battleship-shot-$hashCode');
    _anim.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_BattleshipBoard old) {
    super.didUpdateWidget(old);
    final room = widget.room;
    final seq = _seqOf(room);
    final phase = _phaseOf(room);
    final rematch = _phase != 'PLACEMENT' && phase == 'PLACEMENT';

    if (old.room.code != room.code || seq < _animSeq || rematch) {
      // New room, rematch (seq resets), or optimistic rollback on ERROR:
      // adopt the shown position, stop any shot animation mid-flight.
      // A rollback keeps my locally edited fleet so I can re-Ready.
      _animSeq = seq;
      _awaitingSeq = null;
      _impactTimer?.cancel();
      _anim.stop();
      _animKind = null;
      AudioManager.instance.endAnimation('battleship-shot-$hashCode');
      if (old.room.code != room.code || rematch) {
        _localFleet = _parseFleet(room);
        _dirty = false;
        _selected = 0;
      }
      _serverFleetSig = _fleetSig(room);
      _phase = phase;
      return;
    }
    _phase = phase;

    // Placement: adopt a changed server draft only if I have not edited
    // locally (or already locked in) — my shuffle/rotate is mine.
    if (phase == 'PLACEMENT') {
      final sig = _fleetSig(room);
      if (sig != _serverFleetSig) {
        _serverFleetSig = sig;
        if (!_dirty || room.state?['myReady'] == true) {
          _localFleet = _parseFleet(room);
          _dirty = false;
          _selected = 0;
        }
      }
    }

    final lastShot = room.state?['lastShot'] as Map?;
    if (seq == _animSeq) {
      // Server reveal of my optimistic shot (same seq, result known):
      // splash/boom/horn synced to the result animation start.
      if (_awaitingSeq == seq &&
          lastShot != null &&
          lastShot['result'] != 'pending' &&
          (lastShot['seat'] as num?)?.toInt() == _mySeat) {
        _awaitingSeq = null;
        _startResult(lastShot, onEnemy: true);
      }
      return; // plain confirm / repeat broadcast: never replay
    }
    if (seq > _animSeq + 1) {
      _animSeq = seq; // reconnect catch-up jump: no replay
      _awaitingSeq = null;
      return;
    }
    _animSeq = seq;
    if (lastShot == null) return;
    final seat = (lastShot['seat'] as num?)?.toInt() ?? -1;
    final result = lastShot['result'] as String? ?? 'miss';
    if (seat == _mySeat && result == 'pending') {
      // My tap: crosshair ripple + whoosh this frame.
      _awaitingSeq = seq;
      _startAnim('pending', (lastShot['cell'] as num).toInt(),
          onEnemy: true, durationMs: 800);
      AudioManager.instance.play(AudioEvent.shotFire);
    } else if (seat == _mySeat) {
      // My shot confirmed without an optimistic frame: whoosh + result.
      _startResult(lastShot, onEnemy: true, whooshFirst: true);
    } else {
      // Opponent shot on broadcast: shell streak, impact at _impactMs.
      final kind = switch (result) {
        'hit' => 'incomingHit',
        'sunk' => 'incomingSunk',
        _ => 'incomingMiss',
      };
      _startAnim(kind, (lastShot['cell'] as num).toInt(),
          onEnemy: false,
          durationMs: result == 'sunk' ? 1150 : 850,
          sunkCells: _intList(lastShot['sunkCells']));
      AudioManager.instance.play(AudioEvent.shotFire);
      _impactTimer?.cancel();
      _impactTimer = Timer(const Duration(milliseconds: _impactMs),
          () => AudioManager.instance.play(_resultSound(result)));
    }
  }

  AudioEvent _resultSound(String result) => switch (result) {
        'hit' => AudioEvent.shotHit,
        'sunk' => AudioEvent.shipSunk,
        _ => AudioEvent.shotSplash,
      };

  void _startResult(Map lastShot, {required bool onEnemy, bool whooshFirst = false}) {
    final result = lastShot['result'] as String? ?? 'miss';
    _startAnim(result, (lastShot['cell'] as num).toInt(),
        onEnemy: onEnemy,
        durationMs: result == 'sunk' ? 1000 : 650,
        sunkCells: _intList(lastShot['sunkCells']));
    if (whooshFirst) AudioManager.instance.play(AudioEvent.shotFire);
    AudioManager.instance.play(_resultSound(result));
  }

  void _startAnim(String kind, int cell,
      {required bool onEnemy,
      required int durationMs,
      List<int> sunkCells = const []}) {
    _animKind = kind;
    _animCell = cell;
    _animOnEnemy = onEnemy;
    _animSunkCells = sunkCells;
    _anim.duration = Duration(milliseconds: durationMs);
    AudioManager.instance.beginAnimation('battleship-shot-$hashCode');
    _anim.forward(from: 0);
  }

  List<int> _intList(Object? raw) =>
      ((raw as List?) ?? const []).map((e) => (e as num).toInt()).toList();

  // ---------- placement editing (local, instant) ----------

  bool _fits(_Ship ship, {int? ignoreIndex}) {
    if (ship.row < 0 || ship.col < 0) return false;
    if (ship.horizontal && ship.col + ship.length > _size) return false;
    if (!ship.horizontal && ship.row + ship.length > _size) return false;
    final cells = ship.cells.toSet();
    for (var i = 0; i < _localFleet.length; i++) {
      if (i == ignoreIndex) continue;
      if (_localFleet[i].cells.any(cells.contains)) return false;
    }
    return true;
  }

  void _shuffle() {
    final occupied = <int>{};
    final fleet = <_Ship>[];
    for (var i = 0; i < _fleetLengths.length; i++) {
      final length = _fleetLengths[i];
      while (true) {
        final horizontal = _random.nextBool();
        final row =
            _random.nextInt(horizontal ? _size : _size - length + 1);
        final col =
            _random.nextInt(horizontal ? _size - length + 1 : _size);
        final ship = _Ship(_shipNames[i], length, row, col, horizontal);
        if (ship.cells.any(occupied.contains)) continue;
        occupied.addAll(ship.cells);
        fleet.add(ship);
        break;
      }
    }
    setState(() {
      _localFleet = fleet;
      _dirty = true;
      _selected = 0;
    });
    AudioManager.instance.play(AudioEvent.buttonTap);
  }

  void _rotate() {
    if (_selected >= _localFleet.length) return;
    final ship = _localFleet[_selected];
    // Try pivots bow -> middle -> stern, clamping back inside the grid;
    // first spot that fits without overlapping wins.
    final pivots = [0, ship.length ~/ 2, ship.length - 1];
    for (final pivot in pivots) {
      final pivotCell = ship.cells[pivot];
      final pr = pivotCell ~/ _size, pc = pivotCell % _size;
      var row = ship.horizontal ? pr - pivot : pr;
      var col = ship.horizontal ? pc : pc - pivot;
      row = row.clamp(0, ship.horizontal ? _size - ship.length : _size - 1);
      col = col.clamp(0, ship.horizontal ? _size - 1 : _size - ship.length);
      final turned = ship.moved(row, col, !ship.horizontal);
      if (_fits(turned, ignoreIndex: _selected)) {
        setState(() {
          _localFleet = [..._localFleet]..[_selected] = turned;
          _dirty = true;
        });
        AudioManager.instance.play(AudioEvent.buttonTap);
        return;
      }
    }
  }

  void _placementTap(int cell) {
    final shipIndex =
        _localFleet.indexWhere((s) => s.cells.contains(cell));
    if (shipIndex >= 0) {
      setState(() => _selected = shipIndex);
      return;
    }
    if (_selected >= _localFleet.length) return;
    final ship = _localFleet[_selected];
    final moved = ship.moved(cell ~/ _size, cell % _size, ship.horizontal);
    if (_fits(moved, ignoreIndex: _selected)) {
      setState(() {
        _localFleet = [..._localFleet]..[_selected] = moved;
        _dirty = true;
      });
      AudioManager.instance.play(AudioEvent.buttonTap);
    }
  }

  void _ready() {
    AudioManager.instance.play(AudioEvent.submitPop);
    widget.sendMove({
      'action': 'place',
      'placements': [
        for (final ship in _localFleet)
          {
            'row': ship.row,
            'col': ship.col,
            'horizontal': ship.horizontal,
            'length': ship.length,
          }
      ],
    });
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state!;
    final phase = state['phase'] as String? ?? 'PLACEMENT';
    final finished = state['finished'] == true || room.isFinished;
    final mySeat = _mySeat;
    final leftSeat = mySeat >= 0 ? mySeat : 0;
    final rightSeat = 1 - leftSeat;
    final turnSeat = (state['turn'] as num?)?.toInt() ?? 0;
    final afloat = _intList(state['shipsAfloat']);
    int afloatOf(int seat) => seat < afloat.length ? afloat[seat] : 5;
    final ready = ((state['ready'] as List?) ?? const [])
        .map((e) => e == true)
        .toList();
    bool readyOf(int seat) => seat < ready.length && ready[seat];

    return LayoutBuilder(builder: (context, constraints) {
      final gridSize = math.min(constraints.maxWidth, 380.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: _identityChip(leftSeat, afloatOf(leftSeat),
                    active: phase == 'BATTLE' && !finished && turnSeat == leftSeat,
                    ready: phase == 'PLACEMENT' && readyOf(leftSeat))),
            const SizedBox(width: 8),
            Expanded(
                child: _identityChip(rightSeat, afloatOf(rightSeat),
                    active: phase == 'BATTLE' && !finished && turnSeat == rightSeat,
                    ready: phase == 'PLACEMENT' && readyOf(rightSeat))),
          ]),
          const SizedBox(height: 8),
          if (phase == 'PLACEMENT')
            _placement(context, gridSize)
          else
            _battle(context, gridSize, finished: finished),
        ],
      );
    });
  }

  Widget _identityChip(int seat, int afloat,
      {required bool active, required bool ready}) {
    final room = widget.room;
    final seatInfo = seat < room.seats.length ? room.seats[seat] : null;
    final accent = context.pal.fg(ocean);
    // Fixed height + fixed count slot: turn/ready/afloat changes only
    // recolour, they never shift the grids.
    return Container(
      key: Key('battleship-chip-$seat'),
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: active
            ? ocean.withValues(alpha: context.pal.light ? 0.18 : 0.16)
            : context.pal.panel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? accent : context.pal.border,
          width: 2,
        ),
      ),
      child: Row(children: [
        if (seatInfo != null)
          avatar(seatInfo.displayName, seatInfo.avatarColor, radius: 13),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            seatInfo?.displayName ?? '?',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: active ? context.pal.ink : context.pal.muted,
            ),
          ),
        ),
        SizedBox(
          width: 22,
          child: ready
              ? Icon(Icons.check_circle, size: 18, color: accent)
              : const SizedBox.shrink(),
        ),
        const Text('🚢', style: TextStyle(fontSize: 14)),
        SizedBox(
          width: 24,
          child: Text(
            '$afloat',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _status(String text, {bool highlight = false}) => SizedBox(
        height: 22,
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: highlight ? context.pal.fg(ocean) : context.pal.muted,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  // ---------- placement UI ----------

  Widget _placement(BuildContext context, double gridSize) {
    final state = widget.room.state!;
    final myReady = state['myReady'] == true;
    final opponentReady = state['opponentReady'] == true;
    final editable = !myReady && _mySeat >= 0 && _localFleet.isNotEmpty;

    final shipAt = <int, int>{};
    for (var i = 0; i < _localFleet.length; i++) {
      for (final cell in _localFleet[i].cells) {
        shipAt[cell] = i;
      }
    }

    return Column(children: [
      // Ship selector pips: fixed height, tap to select.
      SizedBox(
        height: 34,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _localFleet.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: GestureDetector(
                  key: Key('battleship-ship-pip-$i'),
                  onTap: editable ? () => setState(() => _selected = i) : null,
                  child: Semantics(
                    button: true,
                    selected: i == _selected,
                    label: '${_localFleet[i].name} length ${_localFleet[i].length}',
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: i == _selected
                            ? ocean.withValues(
                                alpha: context.pal.light ? 0.22 : 0.28)
                            : context.pal.panel,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: i == _selected
                              ? context.pal.fg(ocean)
                              : context.pal.border,
                          width: 1.6,
                        ),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (var k = 0; k < _localFleet[i].length; k++)
                          Container(
                            width: 7,
                            height: 12,
                            margin: const EdgeInsets.symmetric(horizontal: 0.8),
                            decoration: BoxDecoration(
                              color: i == _selected
                                  ? context.pal.fg(ocean)
                                  : context.pal.muted,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Center(
        child: _grid(
          size: gridSize,
          keyPrefix: 'battleship-place',
          cellBuilder: (cell) {
            final shipIndex = shipAt[cell];
            return _cellContent(
              keyPrefix: 'battleship-place',
              ship: shipIndex == null ? null : _localFleet[shipIndex],
              cell: cell,
              selected: shipIndex != null && shipIndex == _selected,
              damaged: false,
              sunk: false,
              shotResult: null,
            );
          },
          onTapCell: editable ? _placementTap : null,
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 48,
        child: Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('battleship-shuffle'),
              onPressed: editable ? _shuffle : null,
              icon: const Text('🎲', style: TextStyle(fontSize: 17)),
              label: const Text('Shuffle'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('battleship-rotate'),
              onPressed: editable ? _rotate : null,
              icon: const Icon(Icons.rotate_right, size: 20),
              label: const Text('Rotate'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              key: const Key('battleship-ready'),
              onPressed: editable ? _ready : null,
              icon: Icon(myReady ? Icons.check_circle : Icons.anchor, size: 20),
              label: Text(myReady ? 'Ready' : 'Ready!'),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 4),
      _status(
        myReady
            ? (opponentReady ? '⚔️ Battle stations!' : '✓ Ready — waiting…')
            : 'Tap a ship, tap water to move it',
        highlight: myReady,
      ),
    ]);
  }

  // ---------- battle UI ----------

  Widget _battle(BuildContext context, double gridSize,
      {required bool finished}) {
    final room = widget.room;
    final state = room.state!;
    final myTurn = !finished && room.isMyTurn(widget.myUserId);

    Map<int, String> shotMap(String key) => {
          for (final entry in (state[key] as List?) ?? const [])
            ((entry as Map)['cell'] as num).toInt():
                entry['result'] as String? ?? 'miss'
        };
    final myShots = shotMap('myShots');
    final incoming = shotMap('incomingShots');
    final enemySunkCells = <int>{
      for (final ship in (state['enemySunkShips'] as List?) ?? const [])
        ..._intList((ship as Map)['cells'])
    };
    final myFleet = _parseFleet(room);
    final myShipAt = <int, _Ship>{
      for (final ship in myFleet)
        for (final cell in ship.cells) cell: ship
    };
    final mySunkShips = <String>{
      for (final entry in (state['myFleet'] as List?) ?? const [])
        if ((entry as Map)['sunk'] == true) entry['name'] as String
    };

    final enemyStatus = _shipStatus(state['enemyShipStatus']);
    final myStatus = _shipStatus(state['myShipStatus']);

    final botThinking =
        room.seats.any((s) => s.bot && s.id != widget.myUserId);
    final status = finished
        ? (room.winnerId == widget.myUserId ? '🏆 Fleet destroyed!' : '💀 Fleet sunk')
        : myTurn
            ? '🎯 Your shot'
            : (botThinking ? '🤖 aiming…' : 'Waiting…');

    return Column(children: [
      // Enemy fleet pips, fixed height: sunk ships strike through.
      SizedBox(
        height: 28,
        child: Row(children: [
          const Text('🎯', style: TextStyle(fontSize: 16)),
          const Spacer(),
          for (var i = 0; i < enemyStatus.length; i++)
            _fleetPip(enemyStatus[i], key: Key('battleship-enemy-pip-$i')),
        ]),
      ),
      const SizedBox(height: 4),
      Center(
        child: _grid(
          size: gridSize,
          keyPrefix: 'battleship-enemy',
          animOnThisGrid: _animOnEnemy,
          cellBuilder: (cell) {
            final result = myShots[cell];
            final sunk = enemySunkCells.contains(cell);
            return _cellContent(
              keyPrefix: 'battleship-enemy',
              ship: sunk ? _sunkShipAt(state, cell) : null,
              cell: cell,
              selected: false,
              damaged: result == 'hit' || result == 'sunk',
              sunk: sunk,
              shotResult: result,
            );
          },
          onTapCell: myTurn
              ? (cell) {
                  if (!myShots.containsKey(cell)) {
                    widget.sendMove({'action': 'fire', 'cell': cell});
                  }
                }
              : null,
        ),
      ),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _grid(
            size: 164,
            keyPrefix: 'battleship-own',
            animOnThisGrid: !_animOnEnemy,
            cellBuilder: (cell) {
              final ship = myShipAt[cell];
              final result = incoming[cell];
              return _cellContent(
                keyPrefix: 'battleship-own',
                ship: ship,
                cell: cell,
                selected: false,
                damaged: ship != null &&
                    (result == 'hit' || result == 'sunk'),
                sunk: ship != null && mySunkShips.contains(ship.name),
                shotResult: ship == null ? result : null,
                small: true,
              );
            },
            onTapCell: null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🛡️', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 4),
                for (var i = 0; i < myStatus.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(children: [
                      SizedBox(
                        width: 78,
                        child: Text(
                          myStatus[i]['name'] as String? ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: myStatus[i]['sunk'] == true
                                ? danger
                                : context.pal.muted,
                            decoration: myStatus[i]['sunk'] == true
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                      _fleetPip(myStatus[i],
                          key: Key('battleship-own-pip-$i')),
                    ]),
                  ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      _status(status, highlight: myTurn || finished),
    ]);
  }

  List<Map<String, dynamic>> _shipStatus(Object? raw) => [
        for (final entry in (raw as List?) ?? const [])
          Map<String, dynamic>.from(entry as Map)
      ];

  /// Rebuild a sunk enemy ship's geometry from its revealed cells.
  _Ship? _sunkShipAt(Map<String, dynamic> state, int cell) {
    for (final entry in (state['enemySunkShips'] as List?) ?? const []) {
      final ship = Map<String, dynamic>.from(entry as Map);
      final cells = _intList(ship['cells'])..sort();
      if (!cells.contains(cell)) continue;
      final horizontal = cells.length < 2 || cells[1] == cells[0] + 1;
      return _Ship(ship['name'] as String? ?? 'Ship',
          (ship['length'] as num?)?.toInt() ?? cells.length,
          cells.first ~/ _size, cells.first % _size, horizontal);
    }
    return null;
  }

  /// One fleet pip: length segments, sunk = dim red + strike line.
  /// Fixed size per length so sinking never shifts neighbours.
  Widget _fleetPip(Map<String, dynamic> status, {required Key key}) {
    final length = (status['length'] as num?)?.toInt() ?? 2;
    final sunk = status['sunk'] == true;
    final width = length * 11.0 + 8;
    return Semantics(
      label: '${status['name']}${sunk ? ' sunk' : ''}',
      child: SizedBox(
        key: key,
        width: width,
        height: 22,
        child: Stack(alignment: Alignment.center, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < length; k++)
              Container(
                width: 9,
                height: 13,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: sunk
                      ? const Color(0xFF8E3B3B)
                      : context.pal.fg(ocean),
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
          ]),
          if (sunk)
            Transform.rotate(
              angle: -0.18,
              child: Container(
                width: width - 2,
                height: 2.6,
                decoration: BoxDecoration(
                  color: danger,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  // ---------- grids ----------

  Widget _grid({
    required double size,
    required String keyPrefix,
    required Widget Function(int cell) cellBuilder,
    required void Function(int cell)? onTapCell,
    bool animOnThisGrid = false,
  }) {
    final light = context.pal.light;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: light
              ? const [Color(0xFF7ED6F2), Color(0xFF2FA8D8)]
              : const [Color(0xFF0B3D66), Color(0xFF062544)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: ocean.withValues(alpha: light ? 0.65 : 0.45), width: 1.6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: light ? 0.16 : 0.45),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _size, crossAxisSpacing: 1, mainAxisSpacing: 1),
          itemCount: _size * _size,
          itemBuilder: (_, cell) => GestureDetector(
            key: Key('$keyPrefix-cell-$cell'),
            behavior: HitTestBehavior.opaque,
            onTap: onTapCell == null ? null : () => onTapCell(cell),
            child: Container(
              decoration: BoxDecoration(
                color: ((cell ~/ _size + cell % _size).isEven
                        ? Colors.white
                        : Colors.black)
                    .withValues(alpha: light ? 0.13 : 0.07),
                borderRadius: BorderRadius.circular(4),
              ),
              child: cellBuilder(cell),
            ),
          ),
        ),
        if (animOnThisGrid && _animKind != null && _animCell != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) => CustomPaint(
                  key: Key('$keyPrefix-anim'),
                  painter: _ShotPainter(
                    progress: _anim.value,
                    kind: _animKind!,
                    cell: _animCell!,
                    sunkCells: _animSunkCells,
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  /// Cell contents: ship segment (rounded at bow/stern), damage flame,
  /// miss dot, pending crosshair.
  Widget _cellContent({
    required String keyPrefix,
    required _Ship? ship,
    required int cell,
    required bool selected,
    required bool damaged,
    required bool sunk,
    required String? shotResult,
    bool small = false,
  }) {
    final children = <Widget>[];
    if (ship != null) {
      final index = ship.cells.indexOf(cell);
      final isBow = index == 0;
      final isStern = index == ship.length - 1;
      final radius = small ? 3.0 : 7.0;
      final inset = small ? 1.2 : 3.2;
      children.add(Positioned.fill(
        child: Container(
          key: Key('$keyPrefix-ship-$cell'),
          margin: ship.horizontal
              ? EdgeInsets.fromLTRB(
                  isBow ? inset : 0, inset, isStern ? inset : 0, inset)
              : EdgeInsets.fromLTRB(
                  inset, isBow ? inset : 0, inset, isStern ? inset : 0),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: ship.horizontal ? Alignment.topCenter : Alignment.centerLeft,
              end: ship.horizontal ? Alignment.bottomCenter : Alignment.centerRight,
              colors: sunk
                  ? const [Color(0xFF6E3434), Color(0xFF3D1D1D)]
                  : selected
                      ? const [Color(0xFFFFD23F), Color(0xFFE8A100)]
                      : const [Color(0xFFB8C7D9), Color(0xFF6E87A3)],
            ),
            borderRadius: ship.horizontal
                ? BorderRadius.horizontal(
                    left: Radius.circular(isBow ? radius : 1.5),
                    right: Radius.circular(isStern ? radius : 1.5))
                : BorderRadius.vertical(
                    top: Radius.circular(isBow ? radius : 1.5),
                    bottom: Radius.circular(isStern ? radius : 1.5)),
            border: Border.all(
              color: selected
                  ? Colors.white
                  : Colors.black.withValues(alpha: 0.35),
              width: selected ? 1.8 : 0.8,
            ),
          ),
          child: damaged
              ? null
              : Center(
                  child: Container(
                    width: small ? 3 : 5,
                    height: small ? 3 : 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.30),
                    ),
                  ),
                ),
        ),
      ));
    }
    if (damaged) {
      children.add(Center(
        child: Icon(
          Icons.local_fire_department,
          key: Key('$keyPrefix-hit-$cell'),
          size: small ? 11 : 22,
          color: const Color(0xFFFF7A1A),
          shadows: const [Shadow(color: Color(0xFFB33A00), blurRadius: 4)],
        ),
      ));
    } else if (shotResult == 'miss') {
      children.add(Center(
        child: Container(
          key: Key('$keyPrefix-miss-$cell'),
          width: small ? 5 : 9,
          height: small ? 5 : 9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.85),
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.45), width: 2),
          ),
        ),
      ));
    } else if (shotResult == 'pending') {
      children.add(Center(
        child: Icon(
          Icons.gps_fixed,
          key: Key('$keyPrefix-pending-$cell'),
          size: 24,
          color: gold,
        ),
      ));
    } else if (shotResult == 'hit' || shotResult == 'sunk') {
      // Hit on a not-yet-sunk enemy ship: flame over open water.
      children.add(Center(
        child: Icon(
          Icons.local_fire_department,
          key: Key('$keyPrefix-hit-$cell'),
          size: small ? 11 : 24,
          color: const Color(0xFFFF7A1A),
          shadows: const [Shadow(color: Color(0xFFB33A00), blurRadius: 5)],
        ),
      ));
    }
    if (children.isEmpty) return const SizedBox.expand();
    return Stack(children: children);
  }
}

/// Shot animation overlay: pending crosshair ripple, splash rings,
/// explosion starburst, sunk shockwave + outline, and the incoming
/// shell streak that impacts into its result.
class _ShotPainter extends CustomPainter {
  final double progress;
  final String kind;
  final int cell;
  final List<int> sunkCells;

  const _ShotPainter({
    required this.progress,
    required this.kind,
    required this.cell,
    required this.sunkCells,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cellSize = size.width / _size;
    final centre = Offset(
        (cell % _size + 0.5) * cellSize, (cell ~/ _size + 0.5) * cellSize);
    final incoming = kind.startsWith('incoming');
    final result = incoming ? kind.substring('incoming'.length).toLowerCase() : kind;

    if (kind == 'pending') {
      _ripple(canvas, centre, cellSize, progress, gold);
      _crosshair(canvas, centre, cellSize * (0.34 + 0.1 * progress), gold);
      return;
    }
    if (incoming) {
      const impactAt = 0.38;
      if (progress < impactAt) {
        final t = Curves.easeIn.transform(progress / impactAt);
        final from = centre + Offset(cellSize * 2.6, -cellSize * 2.6);
        final pos = Offset.lerp(from, centre, t)!;
        // Trail + shell head + target crosshair.
        canvas.drawLine(
            Offset.lerp(from, pos, 0.55)!, pos,
            Paint()
              ..color = gold.withValues(alpha: 0.55)
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round);
        canvas.drawCircle(pos, cellSize * 0.13, Paint()..color = gold);
        canvas.drawCircle(
            pos, cellSize * 0.07, Paint()..color = Colors.white);
        _crosshair(canvas, centre, cellSize * 0.36, danger);
        return;
      }
      final t = ((progress - impactAt) / (1 - impactAt)).clamp(0.0, 1.0);
      _result(canvas, centre, cellSize, t, result);
      return;
    }
    _result(canvas, centre, cellSize, progress, result);
  }

  void _result(Canvas canvas, Offset centre, double cellSize, double t,
      String result) {
    switch (result) {
      case 'miss':
        _ripple(canvas, centre, cellSize, t, Colors.white);
        // Droplets flying out and falling back.
        for (var i = 0; i < 7; i++) {
          final angle = i / 7 * math.pi * 2 + 0.4;
          final dist = cellSize * 0.55 * Curves.easeOut.transform(t);
          final drop = centre +
              Offset(math.cos(angle) * dist,
                  math.sin(angle) * dist * 0.7 - cellSize * 0.3 * math.sin(math.pi * t));
          canvas.drawCircle(
              drop,
              cellSize * 0.07 * (1 - t * 0.5),
              Paint()
                ..color = const Color(0xFFBDEBFF)
                    .withValues(alpha: 0.95 * (1 - t)));
        }
      case 'hit':
        _explosion(canvas, centre, cellSize, t, scale: 1);
      case 'sunk':
        _explosion(canvas, centre, cellSize, t, scale: 1.45);
        // Shockwave ring + revealed ship outline.
        canvas.drawCircle(
            centre,
            cellSize * (0.4 + 1.5 * Curves.easeOut.transform(t)),
            Paint()
              ..color = gold.withValues(alpha: 0.7 * (1 - t))
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.5);
        if (sunkCells.length > 1) {
          final rows = sunkCells.map((c) => c ~/ _size);
          final cols = sunkCells.map((c) => c % _size);
          final rect = Rect.fromLTRB(
            (cols.reduce(math.min)) * cellSize + 2,
            (rows.reduce(math.min)) * cellSize + 2,
            (cols.reduce(math.max) + 1) * cellSize - 2,
            (rows.reduce(math.max) + 1) * cellSize - 2,
          );
          canvas.drawRRect(
              RRect.fromRectAndRadius(rect, const Radius.circular(10)),
              Paint()
                ..color = danger.withValues(alpha: 0.9)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3);
        }
    }
  }

  void _ripple(Canvas canvas, Offset centre, double cellSize, double t,
      Color color) {
    for (var i = 0; i < 3; i++) {
      final local = ((t - i * 0.18) / 0.64).clamp(0.0, 1.0);
      if (local <= 0) continue;
      canvas.drawCircle(
          centre,
          cellSize * (0.12 + 0.5 * Curves.easeOut.transform(local)),
          Paint()
            ..color = color.withValues(alpha: 0.75 * (1 - local))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6);
    }
  }

  void _crosshair(Canvas canvas, Offset centre, double r, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(centre, r, paint);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(centre + d * (r + 2), centre + d * (r + 7), paint);
    }
  }

  void _explosion(Canvas canvas, Offset centre, double cellSize, double t,
      {required double scale}) {
    final grow = Curves.easeOutBack.transform(t.clamp(0.0, 1.0));
    final fade = t < 0.55 ? 1.0 : 1 - (t - 0.55) / 0.45;
    final outer = cellSize * 0.62 * scale * grow;
    final inner = outer * 0.48;
    Path star(double o, double i, double rotation) {
      final path = Path();
      for (var k = 0; k < 16; k++) {
        final angle = rotation + k * math.pi / 8;
        final r = k.isEven ? o : i;
        final point =
            centre + Offset(math.cos(angle) * r, math.sin(angle) * r);
        if (k == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      return path..close();
    }

    canvas.drawPath(
        star(outer, inner, 0.2),
        Paint()
          ..color = const Color(0xFFFF7A1A).withValues(alpha: 0.95 * fade));
    canvas.drawPath(
        star(outer * 0.66, inner * 0.66, 0.55),
        Paint()
          ..color = gold.withValues(alpha: 0.95 * fade));
    canvas.drawCircle(centre, cellSize * 0.2 * scale * grow,
        Paint()..color = Colors.white.withValues(alpha: fade));
    // Sparks.
    for (var i = 0; i < 8; i++) {
      final angle = i / 8 * math.pi * 2 + 0.7;
      final dist = cellSize * (0.4 + 0.75 * t) * scale;
      canvas.drawCircle(
          centre + Offset(math.cos(angle) * dist, math.sin(angle) * dist),
          cellSize * 0.05,
          Paint()..color = gold.withValues(alpha: fade));
    }
  }

  @override
  bool shouldRepaint(covariant _ShotPainter old) =>
      old.progress != progress ||
      old.kind != kind ||
      old.cell != cell ||
      old.sunkCells != sunkCells;
}
