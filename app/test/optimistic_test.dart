import 'package:boardverse_app/games/optimistic.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> chessState(String fen) => {
      'players': ['1', 'bot-1'],
      'turn': 0,
      'fen': fen,
      'legalMoves': {
        'e2': [
          {'to': 'e4'}
        ]
      },
      'capturedByWhite': <String>[],
      'capturedByBlack': <String>[],
      'status': 'playing',
      'check': false,
    };

void main() {
  test('chess optimistic move renders instantly and flips turn', () {
    final state = chessState(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
    final next = applyOptimisticMove('chess', state, {'from': 'e2', 'to': 'e4'}, 0)!;
    expect(next['fen'], startsWith('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b'));
    expect(next['turn'], 1);
    expect(next['optimistic'], isTrue);
    expect(next['legalMoves'], isEmpty);
    // Confirmed state untouched for rollback.
    expect(state['fen'], contains('PPPPPPPP'));
  });

  test('chess optimistic capture updates captured bag', () {
    final state = chessState('4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1');
    final next = applyOptimisticMove('chess', state, {'from': 'e4', 'to': 'd5'}, 0)!;
    expect(next['fen'], startsWith('4k3/8/8/3P4/8/8/8/4K3 b'));
    expect(next['capturedByWhite'], ['p']);
  });

  test('chess optimistic castling swings the rook', () {
    final state = chessState('4k3/8/8/8/8/8/8/4K2R w K - 0 1');
    final next = applyOptimisticMove('chess', state, {'from': 'e1', 'to': 'g1'}, 0)!;
    expect(next['fen'], startsWith('4k3/8/8/8/8/8/8/5RK1 b'));
  });

  test('chess optimistic en passant removes the victim', () {
    final state = chessState('4k3/8/8/3Pp3/8/8/8/4K3 w - e6 0 1');
    final next = applyOptimisticMove('chess', state, {'from': 'd5', 'to': 'e6'}, 0)!;
    expect(next['fen'], startsWith('4k3/8/4P3/8/8/8/8/4K3 b'));
    expect(next['capturedByWhite'], ['p']);
  });

  test('chess optimistic promotion places chosen piece', () {
    final state = chessState('k7/4P3/8/8/8/8/8/4K3 w - - 0 1');
    final next = applyOptimisticMove(
        'chess', state, {'from': 'e7', 'to': 'e8', 'promotion': 'n'}, 0)!;
    expect(next['fen'], startsWith('k3N3/8/8/8/8/8/8/4K3 b'));
  });

  test('tic-tac-toe and connect-four place instantly', () {
    final ttt = applyOptimisticMove('tic-tac-toe', {
      'players': ['1', 'bot-1'],
      'turn': 0,
      'board': List.filled(9, 0),
    }, {'cell': 4}, 0)!;
    expect((ttt['board'] as List)[4], 1);
    expect(ttt['turn'], 1);

    final c4 = applyOptimisticMove('connect-four', {
      'players': ['1', 'bot-1'],
      'turn': 1,
      'board': List.filled(42, 0),
    }, {'col': 3}, 1)!;
    expect((c4['board'] as List)[5 * 7 + 3], 2);
  });

  test('dice games have no optimistic rendering', () {
    expect(
        applyOptimisticMove('ludo', {'players': ['1', 'bot-1'], 'turn': 0},
            {'action': 'roll'}, 0),
        isNull);
    expect(
        applyOptimisticMove('snakes-and-ladders',
            {'players': ['1', 'bot-1'], 'turn': 0}, {'action': 'roll'}, 0),
        isNull);
  });
}
