import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../theme.dart';

/// Battleship renderer: secret placement, then alternating shots.
///
/// Placement is edited locally (the server only ever sees the final
/// fleet): a random draft fleet is already afloat, 🎲 Shuffle re-rolls
/// it instantly, and Ready sends the full placement list. Ships move
/// by dragging (a lifted ghost follows the finger, the cells under it
/// tint green/red for fits/won't-fit, release snaps to the nearest
/// cell, and an invalid drop animates back to where it started), by
/// tapping a ship to pick it up then tapping water to place its bow,
/// and rotate via ⟳ Rotate or a double-tap (first pivot that fits;
/// a rotation that fits nowhere flashes red). The placement grid
/// claims its gestures eagerly so a drag never fights page scroll. Battle shows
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
const _shipNames = [
  'Carrier',
  'Battleship',
  'Cruiser',
  'Submarine',
  'Destroyer'
];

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
    with TickerProviderStateMixin {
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
  String?
      _animKind; // pending|miss|hit|sunk|incomingMiss|incomingHit|incomingSunk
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

  // Pick-up / drag state. A lifted ship is held (tap water to place,
  // drag it, double-tap or ⟳ to rotate); while dragging, a ghost hull
  // follows the pointer and the candidate cells tint green/red. On
  // release the ghost snaps to the candidate cell if it fits, else
  // animates back to the origin — the fleet only changes once the
  // snap lands, so an invalid drop never disturbs it.
  int? _lifted;
  int? _dragIndex;
  _Ship? _dragOrigin;
  Offset _grabOffset = Offset.zero; // pointer minus ship top-left
  Offset? _dragPointer;
  double _cellSize = 1;
  int? _activePointer;
  Offset _downPos = Offset.zero;
  int? _downShip;
  bool _dragging = false; // past touch slop, ghost live
  Offset? _snapFrom;
  Offset? _snapTo;
  _Ship? _snapShip;
  bool _snapValid = false;
  List<int> _snapTintCells = const [];
  Set<int> _flashCells = const {};
  Timer? _flashTimer;
  int? _lastTapShip;
  Duration? _lastTapStamp;
  bool _wasLiftedBeforeTap = false;

  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) _finishSnap();
    });

  bool get _dragBusy => _dragIndex != null;

  _Ship? get _dragCandidate {
    final origin = _dragOrigin;
    final pointer = _dragPointer;
    if (origin == null || pointer == null) return null;
    final topLeft = pointer - _grabOffset;
    return origin.moved((topLeft.dy / _cellSize).round(),
        (topLeft.dx / _cellSize).round(), origin.horizontal);
  }

  bool get _dragValid {
    final candidate = _dragCandidate;
    return candidate != null && _fits(candidate, ignoreIndex: _dragIndex);
  }

  Offset get _ghostTopLeft => (_dragPointer ?? Offset.zero) - _grabOffset;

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
          final horizontal = cells.length < 2 || cells[1] == cells[0] + 1;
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
    _flashTimer?.cancel();
    _snap.dispose();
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
        _resetInteraction();
      }
      _serverFleetSig = _fleetSig(room);
      _phase = phase;
      return;
    }
    _phase = phase;
    if (phase != 'PLACEMENT' && (_lifted != null || _dragBusy)) {
      _resetInteraction();
    }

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
          _resetInteraction();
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

  void _startResult(Map lastShot,
      {required bool onEnemy, bool whooshFirst = false}) {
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

  void _resetInteraction() {
    _lifted = null;
    _dragIndex = null;
    _dragOrigin = null;
    _dragPointer = null;
    _activePointer = null;
    _downShip = null;
    _dragging = false;
    _snapFrom = null;
    _snapTo = null;
    _snapShip = null;
    _snapTintCells = const [];
    _flashCells = const {};
    _flashTimer?.cancel();
    _lastTapShip = null;
    _lastTapStamp = null;
    if (_snap.isAnimating) _snap.stop();
  }

  /// Cells of [ship] that lie inside the grid (a candidate hanging
  /// off the edge tints only its visible part).
  List<int> _visibleCells(_Ship ship) => [
        for (var k = 0; k < ship.length; k++)
          if ((ship.horizontal ? ship.row : ship.row + k) >= 0 &&
              (ship.horizontal ? ship.row : ship.row + k) < _size &&
              (ship.horizontal ? ship.col + k : ship.col) >= 0 &&
              (ship.horizontal ? ship.col + k : ship.col) < _size)
            (ship.horizontal ? ship.row : ship.row + k) * _size +
                (ship.horizontal ? ship.col + k : ship.col)
      ];

  void _flash(Iterable<int> cells) {
    _flashTimer?.cancel();
    setState(() => _flashCells = cells.toSet());
    _flashTimer = Timer(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => _flashCells = const {});
    });
  }

  void _shuffle() {
    final occupied = <int>{};
    final fleet = <_Ship>[];
    for (var i = 0; i < _fleetLengths.length; i++) {
      final length = _fleetLengths[i];
      while (true) {
        final horizontal = _random.nextBool();
        final row = _random.nextInt(horizontal ? _size : _size - length + 1);
        final col = _random.nextInt(horizontal ? _size - length + 1 : _size);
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
      _lifted = null;
      _lastTapShip = null;
      _flashCells = const {};
    });
    AudioManager.instance.play(AudioEvent.buttonTap);
  }

  /// Rotate ship [index] in place: try pivots bow -> middle -> stern,
  /// clamping back inside the grid; first spot that fits without
  /// overlapping wins (adjacency is fine). Fits nowhere: flash the
  /// attempted cells red and leave the ship exactly as it was.
  bool _rotateShip(int index) {
    if (index >= _localFleet.length) return false;
    final ship = _localFleet[index];
    final pivots = [0, ship.length ~/ 2, ship.length - 1];
    _Ship? attempted;
    for (final pivot in pivots) {
      final pivotCell = ship.cells[pivot];
      final pr = pivotCell ~/ _size, pc = pivotCell % _size;
      var row = ship.horizontal ? pr - pivot : pr;
      var col = ship.horizontal ? pc : pc - pivot;
      row = row.clamp(0, ship.horizontal ? _size - ship.length : _size - 1);
      col = col.clamp(0, ship.horizontal ? _size - 1 : _size - ship.length);
      final turned = ship.moved(row, col, !ship.horizontal);
      attempted ??= turned;
      if (_fits(turned, ignoreIndex: index)) {
        setState(() {
          _localFleet = [..._localFleet]..[index] = turned;
          _dirty = true;
        });
        AudioManager.instance.play(AudioEvent.buttonTap);
        return true;
      }
    }
    _flash(_visibleCells(attempted!));
    return false;
  }

  void _rotate() {
    if (_dragBusy) return;
    _rotateShip(_selected);
  }

  void _pickUp(int index) {
    setState(() {
      _selected = index;
      _lifted = index;
    });
    AudioManager.instance.play(AudioEvent.buttonTap);
  }

  void _putDown(int index) {
    setState(() {
      _selected = index;
      _lifted = null;
    });
    AudioManager.instance.play(AudioEvent.discPlace);
  }

  /// Tap on a placed ship: pick it up (or put it back down if already
  /// held). A second tap within 350ms is a double-tap: rotate in
  /// place, ending held only if it was held before the pair — so a
  /// plain double-tap rotates and settles, while double-tapping a
  /// held ship rotates it in hand.
  void _shipTap(int index, Duration stamp) {
    final isDouble = _lastTapShip == index &&
        _lastTapStamp != null &&
        stamp - _lastTapStamp! <= const Duration(milliseconds: 350);
    if (isDouble) {
      _lastTapShip = null;
      _lastTapStamp = null;
      setState(() => _selected = index);
      _rotateShip(index);
      setState(() => _lifted = _wasLiftedBeforeTap ? index : null);
      return;
    }
    _wasLiftedBeforeTap = _lifted == index;
    _lastTapShip = index;
    _lastTapStamp = stamp;
    if (_lifted == index) {
      _putDown(index);
    } else {
      _pickUp(index);
    }
  }

  void _pipTap(int index) {
    _lastTapShip = null;
    _lastTapStamp = null;
    if (_lifted == index) {
      _putDown(index);
    } else {
      _pickUp(index);
    }
  }

  /// Tap on water: place the held (or merely selected) ship's bow
  /// there. Won't fit: flash the attempted cells, ship stays held.
  void _waterTap(int cell) {
    _lastTapShip = null;
    _lastTapStamp = null;
    if (_selected >= _localFleet.length) return;
    final ship = _localFleet[_selected];
    final moved = ship.moved(cell ~/ _size, cell % _size, ship.horizontal);
    if (_fits(moved, ignoreIndex: _selected)) {
      setState(() {
        _localFleet = [..._localFleet]..[_selected] = moved;
        _dirty = true;
        _lifted = null;
      });
      AudioManager.instance.play(AudioEvent.discPlace);
    } else {
      final visible = _visibleCells(moved);
      _flash(visible.isEmpty ? [cell] : visible);
    }
  }

  // Raw pointer handling on the placement grid (touch + mouse alike).
  // The grid claims gestures eagerly (see _placementGrid), so these
  // events are the whole story: a press that stays within slop is a
  // tap, a press on a ship that moves becomes a drag.
  int? _cellAt(Offset pos, double cellSize) {
    final col = (pos.dx / cellSize).floor();
    final row = (pos.dy / cellSize).floor();
    if (row < 0 || row >= _size || col < 0 || col >= _size) return null;
    return row * _size + col;
  }

  void _pointerDown(PointerDownEvent event, double cellSize) {
    if (_activePointer != null || _snapFrom != null) return;
    _activePointer = event.pointer;
    _cellSize = cellSize;
    _downPos = event.localPosition;
    _dragging = false;
    final cell = _cellAt(event.localPosition, cellSize);
    final index = cell == null
        ? -1
        : _localFleet.indexWhere((s) => s.cells.contains(cell));
    _downShip = index >= 0 ? index : null;
    if (_downShip != null && _selected != _downShip) {
      setState(() => _selected = _downShip!);
    }
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    if (!_dragging) {
      final index = _downShip;
      if (index == null) return;
      if ((event.localPosition - _downPos).distance < 10) return;
      final ship = _localFleet[index];
      setState(() {
        _dragIndex = index;
        _dragOrigin = ship;
        _selected = index;
        _lifted = index;
        _grabOffset =
            _downPos - Offset(ship.col * _cellSize, ship.row * _cellSize);
        _dragPointer = event.localPosition;
        _dragging = true;
        _flashCells = const {};
        _lastTapShip = null;
        _lastTapStamp = null;
      });
      AudioManager.instance.play(AudioEvent.buttonTap);
      return;
    }
    setState(() => _dragPointer = event.localPosition);
  }

  void _pointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    if (_dragging) {
      _endDrag();
      return;
    }
    _downShip = null;
    final cell = _cellAt(event.localPosition, _cellSize);
    if (cell == null) return;
    final index = _localFleet.indexWhere((s) => s.cells.contains(cell));
    if (index >= 0) {
      _shipTap(index, event.timeStamp);
    } else {
      _waterTap(cell);
    }
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    if (_dragging) {
      _endDrag(cancelled: true);
    } else {
      _downShip = null;
    }
  }

  void _endDrag({bool cancelled = false}) {
    final candidate = _dragCandidate;
    final origin = _dragOrigin;
    if (candidate == null || origin == null) {
      setState(_resetInteraction);
      return;
    }
    final valid = !cancelled && _fits(candidate, ignoreIndex: _dragIndex);
    final target = valid ? candidate : origin;
    setState(() {
      _dragging = false;
      _snapFrom = _ghostTopLeft;
      _snapTo = Offset(target.col * _cellSize, target.row * _cellSize);
      _snapShip = target;
      _snapValid = valid;
      _snapTintCells = _visibleCells(candidate);
    });
    _snap.duration = Duration(milliseconds: valid ? 90 : 220);
    _snap.forward(from: 0);
  }

  void _finishSnap() {
    final target = _snapShip;
    final index = _dragIndex;
    if (target == null || index == null) return;
    final valid = _snapValid;
    setState(() {
      if (valid) {
        _localFleet = [..._localFleet]..[index] = target;
        _dirty = true;
      }
      _selected = index;
      _lifted = null;
      _dragIndex = null;
      _dragOrigin = null;
      _dragPointer = null;
      _downShip = null;
      _snapFrom = null;
      _snapTo = null;
      _snapShip = null;
      _snapTintCells = const [];
    });
    AudioManager.instance
        .play(valid ? AudioEvent.discPlace : AudioEvent.buttonTap);
  }

  void _ready() {
    AudioManager.instance.play(AudioEvent.submitPop);
    setState(() => _lifted = null);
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
    final ready =
        ((state['ready'] as List?) ?? const []).map((e) => e == true).toList();
    bool readyOf(int seat) => seat < ready.length && ready[seat];

    return LayoutBuilder(builder: (context, constraints) {
      final gridSize = math.min(constraints.maxWidth, 380.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: _identityChip(leftSeat, afloatOf(leftSeat),
                    active:
                        phase == 'BATTLE' && !finished && turnSeat == leftSeat,
                    ready: phase == 'PLACEMENT' && readyOf(leftSeat))),
            const SizedBox(width: 8),
            Expanded(
                child: _identityChip(rightSeat, afloatOf(rightSeat),
                    active:
                        phase == 'BATTLE' && !finished && turnSeat == rightSeat,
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
    final controlsEnabled = editable && !_dragBusy;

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
                  onTap: controlsEnabled ? () => _pipTap(i) : null,
                  child: Semantics(
                    button: true,
                    selected: i == _selected,
                    label:
                        '${_localFleet[i].name} length ${_localFleet[i].length}',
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
                          width: i == _lifted ? 2.6 : 1.6,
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
      Center(child: _placementGrid(gridSize, editable)),
      const SizedBox(height: 8),
      SizedBox(
        height: 48,
        child: Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('battleship-shuffle'),
              onPressed: controlsEnabled ? _shuffle : null,
              icon: const Text('🎲', style: TextStyle(fontSize: 17)),
              label: const Text('Shuffle'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('battleship-rotate'),
              onPressed: controlsEnabled ? _rotate : null,
              icon: const Icon(Icons.rotate_right, size: 20),
              label: const Text('Rotate'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              key: const Key('battleship-ready'),
              onPressed: controlsEnabled ? _ready : null,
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
            : _dragBusy
                ? ((_snapFrom != null ? _snapValid : _dragValid)
                    ? 'Release to drop'
                    : "✕ Won't fit there")
                : _lifted != null
                    ? 'Tap water to place · double-tap rotates'
                    : 'Drag a ship · double-tap to rotate',
        highlight: myReady || _lifted != null || _dragBusy,
      ),
    ]);
  }

  /// Placement grid with drag-and-drop. Geometry is exact (inner
  /// width / 10 per cell) so the ghost, candidate tint and snap all
  /// line up with the cells. While editable the grid claims every
  /// gesture eagerly — a drag starting here never scrolls the page —
  /// and raw pointer events drive tap / double-tap / drag for touch
  /// and mouse alike. Locked (ready / spectating) it claims nothing
  /// and the page scrolls over it as usual.
  Widget _placementGrid(double gridSize, bool editable) {
    final light = context.pal.light;
    final inner = gridSize - 10;
    final cell = inner / _size;
    final shipAt = <int, int>{};
    for (var i = 0; i < _localFleet.length; i++) {
      for (final c in _localFleet[i].cells) {
        shipAt[c] = i;
      }
    }
    // Candidate tint while dragging/snapping, red flash otherwise.
    final tintCells = _snapFrom != null
        ? _snapTintCells
        : _dragging
            ? _visibleCells(_dragCandidate!)
            : _flashCells.toList();
    final tintValid = _snapFrom != null ? _snapValid : _dragging && _dragValid;
    final tintKey = _dragBusy ? 'battleship-drag-tint' : 'battleship-flash';
    final tintColor = tintValid ? const Color(0xFF2FD35F) : danger;
    final origin = _dragOrigin;

    return Container(
      width: gridSize,
      height: gridSize,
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
      child: MouseRegion(
        cursor: !editable
            ? SystemMouseCursors.basic
            : _dragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
        child: RawGestureDetector(
          gestures: editable
              ? <Type, GestureRecognizerFactory>{
                  EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                      EagerGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                    (_) {},
                  ),
                }
              : const <Type, GestureRecognizerFactory>{},
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown:
                editable ? (event) => _pointerDown(event, cell) : null,
            onPointerMove: editable ? _pointerMove : null,
            onPointerUp: editable ? _pointerUp : null,
            onPointerCancel: editable ? _pointerCancel : null,
            child: SizedBox(
              width: inner,
              height: inner,
              child: Stack(clipBehavior: Clip.none, children: [
                for (var c = 0; c < _size * _size; c++)
                  Positioned(
                    left: (c % _size) * cell,
                    top: (c ~/ _size) * cell,
                    width: cell,
                    height: cell,
                    child: Container(
                      key: Key('battleship-place-cell-$c'),
                      margin: const EdgeInsets.all(0.5),
                      decoration: BoxDecoration(
                        color: ((c ~/ _size + c % _size).isEven
                                ? Colors.white
                                : Colors.black)
                            .withValues(alpha: light ? 0.13 : 0.07),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Builder(builder: (context) {
                        final shipIndex = shipAt[c];
                        final content = _cellContent(
                          keyPrefix: 'battleship-place',
                          ship:
                              shipIndex == null ? null : _localFleet[shipIndex],
                          cell: c,
                          selected: shipIndex != null && shipIndex == _selected,
                          damaged: false,
                          sunk: false,
                          shotResult: null,
                        );
                        // Held/dragged ship: origin fades under its
                        // lifted hull, showing where it came from.
                        final dimmed = shipIndex != null &&
                            (shipIndex == _lifted || shipIndex == _dragIndex);
                        return dimmed
                            ? Opacity(opacity: 0.25, child: content)
                            : content;
                      }),
                    ),
                  ),
                for (final c in tintCells)
                  Positioned(
                    left: (c % _size) * cell,
                    top: (c ~/ _size) * cell,
                    width: cell,
                    height: cell,
                    child: IgnorePointer(
                      child: Container(
                        key: Key('$tintKey-$c'),
                        margin: const EdgeInsets.all(0.5),
                        decoration: BoxDecoration(
                          color: tintColor.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                              color: tintColor.withValues(alpha: 0.9),
                              width: 1.5),
                        ),
                      ),
                    ),
                  ),
                if (_lifted != null &&
                    !_dragBusy &&
                    _lifted! < _localFleet.length)
                  Positioned(
                    left: _localFleet[_lifted!].col * cell,
                    top: _localFleet[_lifted!].row * cell - 3,
                    child: IgnorePointer(
                      child: _shipHull(_localFleet[_lifted!], cell,
                          key: const Key('battleship-lifted-ship')),
                    ),
                  ),
                if (_dragBusy && origin != null)
                  Positioned(
                    left: _snapFrom?.dx ?? _ghostTopLeft.dx,
                    top: (_snapFrom?.dy ?? _ghostTopLeft.dy) - 4,
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _snap,
                        builder: (context, child) => Transform.translate(
                          offset: _snapFrom == null
                              ? Offset.zero
                              : Offset.lerp(Offset.zero, _snapTo! - _snapFrom!,
                                  Curves.easeOut.transform(_snap.value))!,
                          child: child,
                        ),
                        child: _shipHull(origin, cell,
                            key: const Key('battleship-drag-ghost'),
                            ghost: true,
                            valid: _snapFrom != null ? _snapValid : _dragValid),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Continuous hull for a held/dragged ship: gold, raised on a
  /// shadow, slightly scaled up. The drag ghost is semi-transparent
  /// with a green/red rim matching the candidate tint.
  Widget _shipHull(_Ship ship, double cell,
      {required Key key, bool ghost = false, bool valid = true}) {
    final width = (ship.horizontal ? ship.length : 1) * cell;
    final height = (ship.horizontal ? 1 : ship.length) * cell;
    return Semantics(
      label: '${ship.name}${ghost ? ' dragging' : ' lifted'}',
      child: Opacity(
        opacity: ghost ? 0.85 : 0.97,
        child: Transform.scale(
          scale: ghost ? 1.05 : 1.03,
          child: SizedBox(
            key: key,
            width: width,
            height: height,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: ship.horizontal
                        ? Alignment.topCenter
                        : Alignment.centerLeft,
                    end: ship.horizontal
                        ? Alignment.bottomCenter
                        : Alignment.centerRight,
                    colors: const [Color(0xFFFFD23F), Color(0xFFE8A100)],
                  ),
                  borderRadius: BorderRadius.circular(cell * 0.34),
                  border: Border.all(
                    color: ghost
                        ? (valid ? const Color(0xFF2FD35F) : danger)
                        : Colors.white,
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Flex(
                  direction: ship.horizontal ? Axis.horizontal : Axis.vertical,
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var k = 0; k < ship.length; k++)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.30),
                        ),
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

    final botThinking = room.seats.any((s) => s.bot && s.id != widget.myUserId);
    final status = finished
        ? (room.winnerId == widget.myUserId
            ? '🏆 Fleet destroyed!'
            : '💀 Fleet sunk')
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
                damaged: ship != null && (result == 'hit' || result == 'sunk'),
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
                      _fleetPip(myStatus[i], key: Key('battleship-own-pip-$i')),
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
      return _Ship(
          ship['name'] as String? ?? 'Ship',
          (ship['length'] as num?)?.toInt() ?? cells.length,
          cells.first ~/ _size,
          cells.first % _size,
          horizontal);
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
                  color: sunk ? const Color(0xFF8E3B3B) : context.pal.fg(ocean),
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
              begin:
                  ship.horizontal ? Alignment.topCenter : Alignment.centerLeft,
              end: ship.horizontal
                  ? Alignment.bottomCenter
                  : Alignment.centerRight,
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
    final result =
        incoming ? kind.substring('incoming'.length).toLowerCase() : kind;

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
            Offset.lerp(from, pos, 0.55)!,
            pos,
            Paint()
              ..color = gold.withValues(alpha: 0.55)
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round);
        canvas.drawCircle(pos, cellSize * 0.13, Paint()..color = gold);
        canvas.drawCircle(pos, cellSize * 0.07, Paint()..color = Colors.white);
        _crosshair(canvas, centre, cellSize * 0.36, danger);
        return;
      }
      final t = ((progress - impactAt) / (1 - impactAt)).clamp(0.0, 1.0);
      _result(canvas, centre, cellSize, t, result);
      return;
    }
    _result(canvas, centre, cellSize, progress, result);
  }

  void _result(
      Canvas canvas, Offset centre, double cellSize, double t, String result) {
    switch (result) {
      case 'miss':
        _ripple(canvas, centre, cellSize, t, Colors.white);
        // Droplets flying out and falling back.
        for (var i = 0; i < 7; i++) {
          final angle = i / 7 * math.pi * 2 + 0.4;
          final dist = cellSize * 0.55 * Curves.easeOut.transform(t);
          final drop = centre +
              Offset(
                  math.cos(angle) * dist,
                  math.sin(angle) * dist * 0.7 -
                      cellSize * 0.3 * math.sin(math.pi * t));
          canvas.drawCircle(
              drop,
              cellSize * 0.07 * (1 - t * 0.5),
              Paint()
                ..color =
                    const Color(0xFFBDEBFF).withValues(alpha: 0.95 * (1 - t)));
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

  void _ripple(
      Canvas canvas, Offset centre, double cellSize, double t, Color color) {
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
    for (final d in const [
      Offset(1, 0),
      Offset(-1, 0),
      Offset(0, 1),
      Offset(0, -1)
    ]) {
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
        final point = centre + Offset(math.cos(angle) * r, math.sin(angle) * r);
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
    canvas.drawPath(star(outer * 0.66, inner * 0.66, 0.55),
        Paint()..color = gold.withValues(alpha: 0.95 * fade));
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
