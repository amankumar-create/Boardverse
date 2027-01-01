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
    final state =
        chessState('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
    final next =
        applyOptimisticMove('chess', state, {'from': 'e2', 'to': 'e4'}, 0)!;
    expect(next['fen'],
        startsWith('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b'));
    expect(next['turn'], 1);
    expect(next['optimistic'], isTrue);
    expect(next['legalMoves'], isEmpty);
    // Confirmed state untouched for rollback.
    expect(state['fen'], contains('PPPPPPPP'));
  });

  test('chess optimistic capture updates captured bag', () {
    final state = chessState('4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1');
    final next =
        applyOptimisticMove('chess', state, {'from': 'e4', 'to': 'd5'}, 0)!;
    expect(next['fen'], startsWith('4k3/8/8/3P4/8/8/8/4K3 b'));
    expect(next['capturedByWhite'], ['p']);
  });

  test('chess optimistic castling swings the rook', () {
    final state = chessState('4k3/8/8/8/8/8/8/4K2R w K - 0 1');
    final next =
        applyOptimisticMove('chess', state, {'from': 'e1', 'to': 'g1'}, 0)!;
    expect(next['fen'], startsWith('4k3/8/8/8/8/8/8/5RK1 b'));
  });

  test('chess optimistic en passant removes the victim', () {
    final state = chessState('4k3/8/8/3Pp3/8/8/8/4K3 w - e6 0 1');
    final next =
        applyOptimisticMove('chess', state, {'from': 'd5', 'to': 'e6'}, 0)!;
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
    final ttt = applyOptimisticMove(
        'tic-tac-toe',
        {
          'players': ['1', 'bot-1'],
          'turn': 0,
          'board': List.filled(9, 0),
        },
        {'cell': 4},
        0)!;
    expect((ttt['board'] as List)[4], 1);
    expect(ttt['turn'], 1);

    final c4 = applyOptimisticMove(
        'connect-four',
        {
          'players': ['1', 'bot-1'],
          'turn': 1,
          'board': List.filled(42, 0),
        },
        {'col': 3},
        1)!;
    expect((c4['board'] as List)[5 * 7 + 3], 2);
  });

  Map<String, dynamic> unoState() => {
        'players': ['1', '2', '3'],
        'turn': 0,
        'direction': 1,
        'moveSeq': 3,
        'activeColor': 'red',
        'discardTop': {'id': 't', 'color': 'red', 'type': 'number', 'value': 5},
        'discardCount': 4,
        'drawCount': 80,
        'handCounts': {'1': 3, '2': 7, '3': 7},
        'unoPlayerIds': <String>[],
        'myHand': [
          {'id': 'a', 'color': 'red', 'type': 'number', 'value': 3},
          {'id': 's', 'color': 'red', 'type': 'skip', 'value': -1},
          {'id': 'w', 'color': 'wild', 'type': 'wild4', 'value': -1},
        ],
        'awaitingDrawDecision': false,
        'myDrawnCardId': null,
        'playableCardIds': ['a', 's', 'w'],
        'lastPlayed': null,
        'lastDraw': null,
      };

  test('uno play removes card, sets discard, predicts turn', () {
    final state = unoState();
    final next = applyOptimisticMove(
        'uno', state, {'action': 'play', 'cardId': 'a'}, 0)!;
    expect((next['myHand'] as List).length, 2);
    expect((next['discardTop'] as Map)['id'], 'a');
    expect(next['turn'], 1);
    expect(next['moveSeq'], 4); // pre-bumped: confirm won't replay flight
    expect((next['lastPlayed'] as Map)['seq'], 4);
    expect(next['playableCardIds'], isEmpty);
    expect((state['myHand'] as List).length, 3); // rollback copy pristine
  });

  test('uno skip and wild4 predict exact turn, victim count, colour', () {
    final skip = applyOptimisticMove(
        'uno', unoState(), {'action': 'play', 'cardId': 's'}, 0)!;
    expect(skip['turn'], 2); // player 2 skipped

    final wild = applyOptimisticMove('uno', unoState(),
        {'action': 'play', 'cardId': 'w', 'chosenColor': 'blue'}, 0)!;
    expect(wild['activeColor'], 'blue');
    expect(wild['turn'], 2); // victim loses turn
    expect((wild['handCounts'] as Map)['2'], 11); // +4
    expect(wild['drawCount'], 76);
    expect((wild['lastDraw'] as Map)['playerId'], '2');
    expect((wild['lastDraw'] as Map)['count'], 4);
    expect((wild['lastDraw'] as Map)['seq'], wild['moveSeq']);
  });

  test('uno reverse flips direction; 2P reverse goes again', () {
    final s = unoState()
      ..['myHand'] = [
        {'id': 'r', 'color': 'red', 'type': 'reverse', 'value': -1},
        {'id': 'a', 'color': 'red', 'type': 'number', 'value': 3},
      ];
    final next =
        applyOptimisticMove('uno', s, {'action': 'play', 'cardId': 'r'}, 0)!;
    expect(next['direction'], -1);
    expect(next['turn'], 2); // previous seat in new direction

    final s2 = unoState()
      ..['players'] = ['1', '2']
      ..['myHand'] = [
        {'id': 'r', 'color': 'red', 'type': 'reverse', 'value': -1},
        {'id': 'a', 'color': 'red', 'type': 'number', 'value': 3},
      ];
    final next2 =
        applyOptimisticMove('uno', s2, {'action': 'play', 'cardId': 'r'}, 0)!;
    expect(next2['turn'], 0);
  });

  test('uno draw marks pending reveal, locks input, keeps turn', () {
    final next =
        applyOptimisticMove('uno', unoState(), {'action': 'draw'}, 0)!;
    expect(next['optimisticDraw'], isTrue);
    expect(next['playableCardIds'], isEmpty);
    expect(next['turn'], 0);
    expect(next['moveSeq'], 4);
    expect((next['myHand'] as List).length, 3); // card not guessed
  });

  test('uno pass advances in direction; illegal optimistic moves null', () {
    final s = unoState()..['awaitingDrawDecision'] = true;
    final next = applyOptimisticMove('uno', s, {'action': 'pass'}, 0)!;
    expect(next['turn'], 1);
    expect(next['awaitingDrawDecision'], isFalse);
    expect(
        applyOptimisticMove(
            'uno', unoState(), {'action': 'play', 'cardId': 'nope'}, 0),
        isNull);
    expect(
        applyOptimisticMove(
            'uno', unoState(), {'action': 'play', 'cardId': 'w'}, 0),
        isNull); // wild without colour
  });

  test('punchline submit and vote lock in instantly', () {
    final submit = applyOptimisticMove(
        'punchline',
        {'players': ['1', '2', '3'], 'turn': 0, 'submittedCount': 1},
        {'action': 'submit', 'text': 'gross answer'},
        0)!;
    expect(submit['myAnswerSubmitted'], isTrue);
    expect(submit['myAnswer'], 'gross answer');
    expect(submit['submittedCount'], 2);
    expect(submit['turn'], 0); // phase game: no turn flip

    final vote = applyOptimisticMove(
        'punchline',
        {'players': ['1', '2', '3'], 'turn': 0, 'votedCount': 0},
        {'action': 'vote', 'answerId': 'x'},
        0)!;
    expect(vote['myVoteAnswerId'], 'x');
    expect(vote['votedCount'], 1);
  });

  test('dice games have no optimistic state (animation-only instead)', () {
    expect(
        applyOptimisticMove(
            'ludo',
            {
              'players': ['1', 'bot-1'],
              'turn': 0
            },
            {'action': 'roll'},
            0),
        isNull);
    expect(
        applyOptimisticMove(
            'snakes-and-ladders',
            {
              'players': ['1', 'bot-1'],
              'turn': 0
            },
            {'action': 'roll'},
            0),
        isNull);
  });
}
