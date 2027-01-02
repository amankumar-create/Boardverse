import 'dart:convert';

import '../models.dart';

/// Optimistic (presentation-only) move application.
///
/// The server stays authoritative: this just renders your own move the
/// instant you tap, instead of after a full websocket round trip to a
/// free-tier server. AppState keeps the last server-confirmed state and
/// rolls back to it if the server replies ERROR; the next ROOM_UPDATE
/// always supersedes the optimistic state, so divergence self-heals.
///
/// STANDING RULE (all current and future games): optimistic-first.
///  * Deterministic move (placement, card play, submit, vote): apply it
///    locally the instant the player taps; the server confirms after.
///  * Server-random outcome (dice roll, card draw): start the animation
///    instantly on tap and reveal the server's result when it lands —
///    never show a guessed outcome, never wait idle for the reply.
/// A game that does neither needs a deliberate reason.
///
/// Returns the optimistic state, or null when the game/move has no
/// optimistic rendering (caller then just sends the move as before).
Json? applyOptimisticMove(
    String gameId, Json state, Map<String, dynamic> move, int mySeat) {
  if (mySeat < 0) return null;
  // Deep-copy so the confirmed state stays pristine for rollback.
  final next = Map<String, dynamic>.from(jsonDecode(jsonEncode(state)) as Map);
  final applied = switch (gameId) {
    'chess' => _chess(next, move),
    'tic-tac-toe' => _ticTacToe(next, move, mySeat),
    'connect-four' => _connectFour(next, move, mySeat),
    'reversi' => _reversi(next, move, mySeat),
    'dots-and-boxes' => _dotsAndBoxes(next, move, mySeat),
    'battleship' => _battleship(next, move, mySeat),
    'uno' => _uno(next, move, mySeat),
    'punchline' => _punchline(next, move),
    _ => false,
  };
  if (!applied) return null;
  next['optimistic'] = true;
  // Hand the turn over locally so the UI stops accepting input and shows
  // "waiting" until the server confirms — unless the game handler already
  // predicted the exact next turn (Uno skip/reverse/…) or has no turns
  // to hand over (Punchline phases, Uno draw awaiting the reveal).
  if (next.remove('optimisticTurnSet') != true) {
    final players = (next['players'] as List?) ?? [];
    if (players.length > 1) {
      next['turn'] = (mySeat + 1) % players.length;
    }
  }
  return next;
}

/// Punchline: submit/vote are deterministic — show the locked-in state
/// the instant the player taps instead of after the round trip.
bool _punchline(Json state, Map<String, dynamic> move) {
  switch (move['action']) {
    case 'submit':
      final text = (move['text'] as String?)?.trim() ?? '';
      if (text.isEmpty || state['myAnswerSubmitted'] == true) return false;
      state['myAnswerSubmitted'] = true;
      state['myAnswer'] = text;
      state['submittedCount'] =
          ((state['submittedCount'] as num?)?.toInt() ?? 0) + 1;
    case 'vote':
      final id = move['answerId'] as String?;
      if (id == null || state['myVoteAnswerId'] != null) return false;
      state['myVoteAnswerId'] = id;
      state['votedCount'] = ((state['votedCount'] as num?)?.toInt() ?? 0) + 1;
    default:
      return false;
  }
  state['optimisticTurnSet'] = true; // phase game: no turn to flip
  return true;
}

/// Uno. Play/pass are fully deterministic given direction + seats, so the
/// next turn is predicted exactly (skip/reverse/+2/+4/win included).
/// Draw is server-random: we only mark the pending draw (input locked,
/// card-back flight starts instantly); the card itself is revealed when
/// the server state lands. moveSeq is bumped locally to the value the
/// server will broadcast, so the confirmation doesn't replay the flight.
bool _uno(Json state, Map<String, dynamic> move, int mySeat) {
  final players = ((state['players'] as List?) ?? []).map((e) => '$e').toList();
  if (players.length < 2 || mySeat >= players.length) return false;
  final me = players[mySeat];
  final direction = (state['direction'] as num?)?.toInt() ?? 1;
  final seq = ((state['moveSeq'] as num?)?.toInt() ?? 0) + 1;
  int seatAt(int steps, [int dir = 0]) =>
      (mySeat + (dir == 0 ? direction : dir) * steps) % players.length;
  final counts =
      Map<String, dynamic>.from((state['handCounts'] as Map?) ?? const {});

  switch (move['action']) {
    case 'play':
      final hand = ((state['myHand'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final idx = hand.indexWhere((c) => '${c['id']}' == '${move['cardId']}');
      if (idx < 0) return false;
      final card = hand.removeAt(idx);
      final type = card['type'] as String? ?? 'number';
      final wild = type == 'wild' || type == 'wild4';
      final chosen = move['chosenColor'] as String?;
      if (wild && chosen == null) return false;
      state['myHand'] = hand;
      state['discardTop'] = card;
      state['discardCount'] =
          ((state['discardCount'] as num?)?.toInt() ?? 0) + 1;
      state['activeColor'] = wild ? chosen : card['color'];
      state['awaitingDrawDecision'] = false;
      state['myDrawnCardId'] = null;
      state['playableCardIds'] = <String>[];
      counts[me] = hand.length;
      // Victim of +2/+4 draws and loses the turn (deck-short edge cases
      // self-heal on the server broadcast).
      if (type == 'draw2' || type == 'wild4') {
        final n = type == 'draw2' ? 2 : 4;
        final victim = players[seatAt(1)];
        counts[victim] = ((counts[victim] as num?)?.toInt() ?? 0) + n;
        final drawCount = (state['drawCount'] as num?)?.toInt() ?? 0;
        state['drawCount'] = drawCount > n ? drawCount - n : 0;
      }
      state['handCounts'] = counts;
      state['unoPlayerIds'] = [
        for (final e in counts.entries)
          if ((e.value as num).toInt() == 1) e.key
      ];
      state['moveSeq'] = seq;
      state['lastPlayed'] = {'playerId': me, 'card': card, 'seq': seq};
      // +2/+4: renderer sequences staggered penalty flights after the
      // throw, count increments per landing (server confirms same seq).
      state['lastDraw'] = (type == 'draw2' || type == 'wild4')
          ? {
              'playerId': players[seatAt(1)],
              'count': type == 'draw2' ? 2 : 4,
              'seq': seq,
            }
          : null;
      if (hand.isEmpty) {
        state['turn'] = mySeat; // win: server marks finished on confirm
      } else if (type == 'reverse') {
        state['direction'] = -direction;
        state['turn'] = seatAt(players.length == 2 ? 2 : 1, -direction);
      } else if (type == 'skip' || type == 'draw2' || type == 'wild4') {
        state['turn'] = seatAt(2);
      } else {
        state['turn'] = seatAt(1);
      }
    case 'draw':
      if (state['awaitingDrawDecision'] == true) return false;
      state['optimisticDraw'] = true; // renderer flies a card back now
      state['playableCardIds'] = <String>[]; // input locked till reveal
      final drawCount = (state['drawCount'] as num?)?.toInt() ?? 0;
      if (drawCount > 0) state['drawCount'] = drawCount - 1;
      counts[me] = ((counts[me] as num?)?.toInt() ?? 0) + 1;
      state['handCounts'] = counts;
      state['moveSeq'] = seq;
      state['lastPlayed'] = null;
      state['lastDraw'] = {'playerId': me, 'count': 1, 'seq': seq};
      state['turn'] = mySeat; // server decides: play-or-pass, or advance
    case 'pass':
      if (state['awaitingDrawDecision'] != true) return false;
      state['awaitingDrawDecision'] = false;
      state['myDrawnCardId'] = null;
      state['playableCardIds'] = <String>[];
      state['moveSeq'] = seq;
      state['turn'] = seatAt(1);
    default:
      return false;
  }
  state['optimisticTurnSet'] = true;
  return true;
}


/// Battleship. Placement confirm is deterministic: lock my fleet in
/// instantly (and if the opponent was already ready, predict the exact
/// battle start — seat 0 fires first). A shot's outcome is server-side
/// knowledge (the enemy fleet is secret), so firing renders a pending
/// marker + whoosh animation instantly and never guesses hit/miss; the
/// server broadcast reveals the result on the same moveSeq (pre-bumped
/// here), and an ERROR rolls the marker back. A hit grants no extra
/// turn, so the next turn is predicted exactly.
bool _battleship(Json state, Map<String, dynamic> move, int mySeat) {
  final players = ((state['players'] as List?) ?? []).map((e) => '$e').toList();
  if (players.length != 2 || mySeat >= 2) return false;
  switch (move['action']) {
    case 'place':
    case 'ready':
      if (state['phase'] != 'PLACEMENT' || state['myReady'] == true) {
        return false;
      }
      if (move['action'] == 'place') {
        final placements = move['placements'] as List?;
        if (placements == null || placements.length != 5) return false;
        const names = ['Carrier', 'Battleship', 'Cruiser', 'Submarine', 'Destroyer'];
        const lengths = [5, 4, 3, 3, 2];
        final used = List.filled(placements.length, false);
        final fleet = <Map<String, dynamic>>[];
        for (var i = 0; i < 5; i++) {
          var found = false;
          for (var j = 0; j < placements.length; j++) {
            if (used[j]) continue;
            final p = Map<String, dynamic>.from(placements[j] as Map);
            if ((p['length'] as num?)?.toInt() != lengths[i]) continue;
            used[j] = true;
            found = true;
            final row = (p['row'] as num).toInt();
            final col = (p['col'] as num).toInt();
            final horizontal = p['horizontal'] == true;
            fleet.add({
              'name': names[i],
              'length': lengths[i],
              'cells': [
                for (var k = 0; k < lengths[i]; k++)
                  (horizontal ? row : row + k) * 10 + (horizontal ? col + k : col)
              ],
              'hits': <int>[],
              'sunk': false,
            });
            break;
          }
          if (!found) return false;
        }
        state['myFleet'] = fleet;
      }
      state['myReady'] = true;
      final ready = ((state['ready'] as List?) ?? [false, false])
          .map((e) => e == true)
          .toList();
      while (ready.length < 2) {
        ready.add(false);
      }
      ready[mySeat] = true;
      state['ready'] = ready;
      if (ready.every((r) => r)) {
        state['phase'] = 'BATTLE';
        state['turn'] = 0;
        state['lastEvent'] = '⚔️ Battle stations!';
      } else {
        state['lastEvent'] = 'Fleet ready — waiting for opponent…';
      }
    case 'fire':
      if (state['phase'] != 'BATTLE' || state['finished'] == true) return false;
      final cell = (move['cell'] as num?)?.toInt();
      if (cell == null || cell < 0 || cell >= 100) return false;
      final shots = ((state['myShots'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (shots.any((s) => (s['cell'] as num?)?.toInt() == cell)) return false;
      shots.add({'cell': cell, 'result': 'pending'});
      state['myShots'] = shots;
      final seq = ((state['moveSeq'] as num?)?.toInt() ?? 0) + 1;
      state['moveSeq'] = seq;
      state['lastShot'] = {
        'seat': mySeat,
        'cell': cell,
        'result': 'pending',
        'sunkCells': <int>[],
        'sunkName': null,
        'seq': seq,
      };
      state['turn'] = 1 - mySeat; // hit or miss, the turn passes
    default:
      return false; // shuffle is edited locally; server shuffle unused here
  }
  state['optimisticTurnSet'] = true;
  return true;
}

bool _ticTacToe(Json state, Map<String, dynamic> move, int mySeat) {
  final cell = (move['cell'] as num?)?.toInt();
  final board = (state['board'] as List?)?.cast<dynamic>();
  if (cell == null || board == null || cell < 0 || cell >= board.length) {
    return false;
  }
  if ((board[cell] as num).toInt() != 0) return false;
  board[cell] = mySeat + 1;
  state['board'] = board;
  return true;
}

bool _connectFour(Json state, Map<String, dynamic> move, int mySeat) {
  final col = (move['col'] as num?)?.toInt();
  final board = (state['board'] as List?)?.cast<dynamic>();
  if (col == null || board == null || col < 0 || col >= 7) return false;
  // Board is row-major from the top; disc lands on the lowest empty cell.
  for (var row = 5; row >= 0; row--) {
    final i = row * 7 + col;
    if (i < board.length && (board[i] as num).toInt() == 0) {
      board[i] = mySeat + 1;
      state['board'] = board;
      return true;
    }
  }
  return false; // column full: server will reject, nothing to render
}

/// Reversi is fully deterministic: place the disc, flip every outflanked
/// line, and predict the exact next turn — including the automatic pass
/// (opponent has no move, I go again) and game end. moveSeq is pre-bumped
/// to the value the server will broadcast so the flip animation and its
/// sounds fire once, on tap, and the confirmation dedupes.
bool _reversi(Json state, Map<String, dynamic> move, int mySeat) {
  final cell = (move['cell'] as num?)?.toInt();
  final raw = state['board'] as List?;
  if (cell == null || raw == null || raw.length != 64) return false;
  if (cell < 0 || cell >= 64) return false;
  final board = raw.map((e) => (e as num).toInt()).toList();
  final disc = mySeat + 1;

  List<int> flipsFor(int at, int colour) {
    if (board[at] != 0) return const [];
    final flips = <int>[];
    final row = at ~/ 8, col = at % 8;
    for (final (dr, dc) in const [
      (-1, -1),
      (-1, 0),
      (-1, 1),
      (0, -1),
      (0, 1),
      (1, -1),
      (1, 0),
      (1, 1),
    ]) {
      final line = <int>[];
      var r = row + dr, c = col + dc;
      while (r >= 0 &&
          r < 8 &&
          c >= 0 &&
          c < 8 &&
          board[r * 8 + c] == 3 - colour) {
        line.add(r * 8 + c);
        r += dr;
        c += dc;
      }
      if (line.isNotEmpty &&
          r >= 0 &&
          r < 8 &&
          c >= 0 &&
          c < 8 &&
          board[r * 8 + c] == colour) {
        flips.addAll(line);
      }
    }
    return flips;
  }

  List<int> legalFor(int colour) => [
        for (var i = 0; i < 64; i++)
          if (board[i] == 0 && flipsFor(i, colour).isNotEmpty) i
      ];

  final flips = flipsFor(cell, disc);
  if (flips.isEmpty) return false; // server will reject; nothing to render
  // Nearest-first, matching the server, so the flip wave rolls outward.
  flips.sort((a, b) {
    int dist(int f) {
      final dr = (f ~/ 8 - cell ~/ 8).abs();
      final dc = (f % 8 - cell % 8).abs();
      return dr > dc ? dr : dc;
    }

    return dist(a).compareTo(dist(b));
  });
  board[cell] = disc;
  for (final f in flips) {
    board[f] = disc;
  }
  final black = board.where((c) => c == 1).length;
  final white = board.where((c) => c == 2).length;

  state['board'] = board;
  state['scores'] = [black, white];
  state['lastMove'] = cell;
  state['lastMoveSeat'] = mySeat;
  state['flipped'] = flips;
  state['moveSeq'] = ((state['moveSeq'] as num?)?.toInt() ?? 0) + 1;

  final opponentMoves = legalFor(3 - disc);
  if (opponentMoves.isNotEmpty) {
    state['passed'] = false;
    state['legalMoves'] = opponentMoves;
    state['turn'] = 1 - mySeat;
    state['lastEvent'] =
        '${mySeat == 0 ? 'Black' : 'White'} flips ${flips.length}';
  } else {
    final myMoves = legalFor(disc);
    if (myMoves.isNotEmpty) {
      state['passed'] = true;
      state['legalMoves'] = myMoves;
      state['turn'] = mySeat; // opponent passes, I go again
      state['lastEvent'] = 'No moves — pass';
    } else {
      state['passed'] = false;
      state['legalMoves'] = <int>[];
      state['turn'] = mySeat;
      state['finished'] = true;
      final players =
          ((state['players'] as List?) ?? []).map((e) => '$e').toList();
      state['winner'] = black == white ? null : players[black > white ? 0 : 1];
      state['lastEvent'] = black == white
          ? 'Draw $black–$white'
          : '${black > white ? 'Black' : 'White'} wins '
              '${black > white ? black : white}–${black > white ? white : black}';
    }
  }
  state['optimisticTurnSet'] = true;
  return true;
}

/// Dots and Boxes is fully deterministic: claim the edge, fill any
/// box it completes (one or two), and predict the exact next turn —
/// a box claim keeps the turn with me, otherwise it passes on.
/// moveSeq is pre-bumped to the value the server will broadcast so
/// the draw/fill animation and its sounds fire once, on tap, and
/// the confirmation dedupes. Edge ids mirror the backend: horizontal
/// row * 4 + col (0..19), vertical 20 + row * 5 + col (20..39).
bool _dotsAndBoxes(Json state, Map<String, dynamic> move, int mySeat) {
  final edge = (move['edge'] as num?)?.toInt();
  final rawEdges = state['edges'] as List?;
  final rawBoxes = state['boxes'] as List?;
  if (edge == null || rawEdges == null || rawBoxes == null) return false;
  if (rawEdges.length != 40 || rawBoxes.length != 16) return false;
  if (edge < 0 || edge >= 40) return false;
  final edges = rawEdges.map((e) => (e as num).toInt()).toList();
  final boxes = rawBoxes.map((e) => (e as num).toInt()).toList();
  if (edges[edge] != -1) return false; // claimed: nothing to render
  final players = ((state['players'] as List?) ?? []).map((e) => '$e').toList();
  if (players.length < 2 || mySeat >= players.length) return false;

  List<int> boxEdges(int box) {
    final row = box ~/ 4, col = box % 4;
    return [
      row * 4 + col, // top
      (row + 1) * 4 + col, // bottom
      20 + row * 5 + col, // left
      20 + row * 5 + col + 1, // right
    ];
  }

  List<int> adjacentBoxes(int e) {
    if (e < 20) {
      final row = e ~/ 4, col = e % 4;
      return [
        if (row > 0) (row - 1) * 4 + col,
        if (row < 4) row * 4 + col,
      ];
    }
    final v = e - 20;
    final row = v ~/ 5, col = v % 5;
    return [
      if (col > 0) row * 4 + col - 1,
      if (col < 4) row * 4 + col,
    ];
  }

  edges[edge] = mySeat;
  final completed = <int>[];
  for (final box in adjacentBoxes(edge)) {
    if (boxes[box] == -1 && boxEdges(box).every((e) => edges[e] != -1)) {
      boxes[box] = mySeat;
      completed.add(box);
    }
  }
  final scores = ((state['scores'] as List?) ?? [])
      .map((e) => (e as num).toInt())
      .toList();
  while (scores.length < players.length) {
    scores.add(0);
  }
  scores[mySeat] += completed.length;

  state['edges'] = edges;
  state['boxes'] = boxes;
  state['scores'] = scores;
  state['lastEdge'] = edge;
  state['lastEdgeSeat'] = mySeat;
  state['lastCompleted'] = completed;
  state['moveSeq'] = ((state['moveSeq'] as num?)?.toInt() ?? 0) + 1;

  if (edges.every((e) => e != -1)) {
    state['extraTurn'] = false;
    state['turn'] = mySeat;
    state['finished'] = true;
    final best = scores.reduce((a, b) => a > b ? a : b);
    final winners = [
      for (var i = 0; i < players.length; i++)
        if (scores[i] == best) players[i]
    ];
    if (winners.length == players.length) {
      state['winners'] = <String>[];
      state['winner'] = null;
      state['lastEvent'] = 'Draw $best–$best';
    } else if (winners.length == 1) {
      state['winners'] = winners;
      state['winner'] = winners.first;
      state['lastEvent'] = 'Most boxes wins $best';
    } else {
      state['winners'] = winners;
      state['winner'] = null;
      state['lastEvent'] = 'Joint winners with $best boxes';
    }
  } else if (completed.isNotEmpty) {
    state['extraTurn'] = true;
    state['turn'] = mySeat; // box claimed: I go again
    state['lastEvent'] =
        completed.length == 2 ? 'Double box! Go again' : 'Box! Go again';
  } else {
    state['extraTurn'] = false;
    state['turn'] = (mySeat + 1) % players.length;
    state['lastEvent'] = 'Edge claimed';
  }
  state['optimisticTurnSet'] = true;
  return true;
}

/// Applies a chess move to the piece placement only. No legality checks —
/// the tap already came from the server-provided legalMoves, and the
/// server re-validates. Handles captures, castling rook swing, en
/// passant victim removal and promotion piece choice.
bool _chess(Json state, Map<String, dynamic> move) {
  final from = move['from'] as String?;
  final to = move['to'] as String?;
  final fen = state['fen'] as String?;
  if (from == null || to == null || fen == null) return false;

  final pieces = <String, String>{};
  final rows = fen.split(' ').first.split('/');
  for (var r = 0; r < rows.length && r < 8; r++) {
    var f = 0;
    for (final ch in rows[r].split('')) {
      final empty = int.tryParse(ch);
      if (empty != null) {
        f += empty;
      } else {
        pieces['${'abcdefgh'[f]}${8 - r}'] = ch;
        f++;
      }
    }
  }
  final piece = pieces.remove(from);
  if (piece == null) return false;
  final white = piece == piece.toUpperCase();
  var captured = pieces[to];

  // En passant: pawn moves diagonally onto an empty square; the victim
  // sits beside the origin square.
  if (piece.toLowerCase() == 'p' && captured == null && from[0] != to[0]) {
    captured = pieces.remove('${to[0]}${from[1]}');
  }

  var placed = piece;
  final promo = move['promotion'] as String?;
  if (piece.toLowerCase() == 'p' && (to[1] == '8' || to[1] == '1')) {
    final p = (promo == null || promo.isEmpty) ? 'q' : promo[0].toLowerCase();
    placed = white ? p.toUpperCase() : p;
  }
  pieces[to] = placed;

  // Castling: king jumps two files, rook swings over.
  if (piece.toLowerCase() == 'k' &&
      (to.codeUnitAt(0) - from.codeUnitAt(0)).abs() == 2) {
    final rank = from[1];
    final kingside = to[0] == 'g';
    final rook = pieces.remove(kingside ? 'h$rank' : 'a$rank');
    if (rook != null) pieces[kingside ? 'f$rank' : 'd$rank'] = rook;
  }

  if (captured != null) {
    final bagKey = white ? 'capturedByWhite' : 'capturedByBlack';
    final bag = ((state[bagKey] as List?) ?? []).cast<dynamic>();
    bag.add(captured);
    state[bagKey] = bag;
  }

  // Rebuild FEN placement; flip side to move. Castling rights / en
  // passant target are approximated — presentation only, the server FEN
  // replaces this on confirmation.
  final placement = StringBuffer();
  for (var rank = 8; rank >= 1; rank--) {
    var empty = 0;
    for (var f = 0; f < 8; f++) {
      final p = pieces['${'abcdefgh'[f]}$rank'];
      if (p == null) {
        empty++;
      } else {
        if (empty > 0) placement.write(empty);
        empty = 0;
        placement.write(p);
      }
    }
    if (empty > 0) placement.write(empty);
    if (rank > 1) placement.write('/');
  }
  final fenParts = fen.split(' ');
  state['fen'] =
      '$placement ${white ? 'b' : 'w'} ${fenParts.length > 2 ? fenParts[2] : '-'} - '
      '${fenParts.length > 4 ? fenParts[4] : '0'} ${fenParts.length > 5 ? fenParts[5] : '1'}';
  state['legalMoves'] = <String, dynamic>{};
  state['lastMove'] = {'from': from, 'to': to};
  state['check'] = false;
  if (state['status'] == 'check') state['status'] = 'playing';
  return true;
}
