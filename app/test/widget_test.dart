import 'package:boardverse_app/games/renderers.dart';
import 'package:boardverse_app/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('renderer registry covers every backend game id', () {
    expect(
        gameRenderers.keys,
        containsAll([
          'connect-four',
          'snakes-and-ladders',
          'ludo',
          'tic-tac-toe',
          'chess',
          'reversi',
          'dots-and-boxes',
          'battleship'
        ]));
  });

  test('room model derives turn and winner from state', () {
    final room = Room.fromJson({
      'code': 'ABC123',
      'gameId': 'tic-tac-toe',
      'gameName': 'Tic-Tac-Toe',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 2,
      'seats': [
        {'id': '1', 'displayName': 'Aman', 'bot': false, 'online': true},
        {'id': 'bot-1', 'displayName': 'BoardBot', 'bot': true, 'online': true},
      ],
      'state': {
        'players': ['1', 'bot-1'],
        'turn': 1,
        'finished': false,
        'winner': null,
        'lastEvent': 'X played',
      },
    });
    expect(room.isMyTurn('1'), isFalse);
    expect(room.isMyTurn('bot-1'), isTrue);
    expect(room.seatOf('bot-1'), 1);
  });
}
