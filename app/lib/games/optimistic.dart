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
/// Only deterministic placement games opt in. Dice games (Ludo, Snakes &
/// Ladders) are excluded: their outcome is server randomness, so there is
/// nothing truthful to render early.
///
/// Returns the optimistic state, or null when the game/move has no
/// optimistic rendering (caller then just sends the move as before).
Json? applyOptimisticMove(
    String gameId, Json state, Map<String, dynamic> move, int mySeat) {
  if (mySeat < 0) return null;
  // Deep-copy so the confirmed state stays pristine for rollback.
  final next =
      Map<String, dynamic>.from(jsonDecode(jsonEncode(state)) as Map);
  final applied = switch (gameId) {
    'chess' => _chess(next, move),
    'tic-tac-toe' => _ticTacToe(next, move, mySeat),
    'connect-four' => _connectFour(next, move, mySeat),
    _ => false,
  };
  if (!applied) return null;
  next['optimistic'] = true;
  // Hand the turn over locally so the UI stops accepting input and shows
  // "waiting" until the server confirms.
  final players = (next['players'] as List?) ?? [];
  if (players.length > 1) {
    next['turn'] = (mySeat + 1) % players.length;
  }
  return next;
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
