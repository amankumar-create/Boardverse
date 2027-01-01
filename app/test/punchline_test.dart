import 'package:boardverse_app/games/punchline_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Room roomWith(Map<String, dynamic> state) => Room.fromJson({
      'code': 'ABC123',
      'gameId': 'punchline',
      'gameName': 'Punchline',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 3,
      'maxPlayers': 8,
      'seats': [
        {
          'id': '1',
          'displayName': 'Aman',
          'bot': false,
          'online': true,
          'avatarColor': '#B4FF39'
        },
        {
          'id': '2',
          'displayName': 'Priya',
          'bot': false,
          'online': true,
          'avatarColor': '#FFD23F'
        },
        {
          'id': 'bot-x-0',
          'displayName': 'BoardBot 🤖',
          'bot': true,
          'online': true,
          'avatarColor': '#9AA58A'
        },
      ],
      'state': state,
    });

Map<String, dynamic> baseState(String phase) => {
      'players': ['1', '2', 'bot-x-0'],
      'turn': 0,
      'finished': phase == 'FINAL',
      'winner': null,
      'lastEvent': '',
      'phase': phase,
      'round': 1,
      'totalRounds': 5,
      'question': 'What would be the worst superpower to have?',
      'category': 'Absurd hypotheticals',
      'phaseDeadline': DateTime.now().millisecondsSinceEpoch + 60000,
      'phaseDurationMs': 60000,
      'phaseSeq': 1,
      'submittedCount': 0,
      'votedCount': 0,
      'playerCount': 3,
      'myAnswerSubmitted': false,
      'myAnswer': null,
      'myVoteAnswerId': null,
      'answers': [],
      'results': [],
      'standings': [
        {'playerId': '1', 'score': 0, 'roundsWon': 0, 'totalVotes': 0},
        {'playerId': '2', 'score': 0, 'roundsWon': 0, 'totalVotes': 0},
        {'playerId': 'bot-x-0', 'score': 0, 'roundsWon': 0, 'totalVotes': 0},
      ],
      'winners': [],
    };

Future<void> pump(WidgetTester tester, Room room,
    void Function(Map<String, dynamic>) sendMove) async {
  await tester.pumpWidget(MaterialApp(
    theme: boardverseTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Builder(
          builder: (context) => punchlineRenderer(context, room, '1', sendMove),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('answer phase: type and submit', (tester) async {
    Map<String, dynamic>? sent;
    await pump(tester, roomWith(baseState('ANSWER')), (m) => sent = m);
    expect(find.textContaining('worst superpower'), findsOneWidget);
    expect(find.text('Submit 🚀'), findsOneWidget);
    await tester.enterText(
        find.byType(TextField), 'Invisibility, but only when embarrassed');
    await tester.pump();
    await tester.tap(find.text('Submit 🚀'));
    expect(sent, {
      'action': 'submit',
      'text': 'Invisibility, but only when embarrassed'
    });
  });

  testWidgets('submitted state shows own answer and waiting count',
      (tester) async {
    final state = baseState('ANSWER')
      ..['myAnswerSubmitted'] = true
      ..['myAnswer'] = 'my witty line'
      ..['submittedCount'] = 2;
    await pump(tester, roomWith(state), (_) {});
    expect(find.text('my witty line'), findsOneWidget);
    expect(find.textContaining('2/3'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('vote phase excludes own answer and locks vote', (tester) async {
    final state = baseState('VOTE')
      ..['answers'] = [
        {'id': 'a1', 'text': 'priya answer'},
        {'id': 'a2', 'text': 'bot answer'},
      ]
      ..['myAnswerSubmitted'] = true
      ..['myAnswer'] = 'my own secret answer';
    Map<String, dynamic>? sent;
    await pump(tester, roomWith(state), (m) => sent = m);
    expect(find.text('priya answer'), findsOneWidget);
    expect(find.text('my own secret answer'), findsNothing,
        reason: 'own answer never shown for voting');
    await tester.tap(find.text('bot answer'));
    await tester.pump();
    await tester.tap(find.text('Vote 🗳️'));
    expect(sent, {'action': 'vote', 'answerId': 'a2'});
  });

  testWidgets('results reveal authors, votes, points and standings',
      (tester) async {
    final state = baseState('RESULTS')
      ..['results'] = [
        {
          'authorId': '2',
          'text': 'priya answer',
          'votes': 2,
          'points': 5,
          'winner': true
        },
        {
          'authorId': '1',
          'text': 'aman answer',
          'votes': 1,
          'points': 2,
          'winner': false
        },
      ]
      ..['standings'] = [
        {'playerId': '2', 'score': 5, 'roundsWon': 1, 'totalVotes': 2},
        {'playerId': '1', 'score': 2, 'roundsWon': 0, 'totalVotes': 1},
        {'playerId': 'bot-x-0', 'score': 0, 'roundsWon': 0, 'totalVotes': 0},
      ];
    await pump(tester, roomWith(state), (_) {});
    expect(find.text('priya answer'), findsOneWidget);
    expect(find.text('Priya'), findsWidgets);
    expect(find.textContaining('2 votes'), findsOneWidget);
    expect(find.textContaining('+5 pts'), findsOneWidget);
    expect(find.text('⭐ Scores'), findsOneWidget);
  });

  testWidgets('final shows joint winners and rankings', (tester) async {
    final state = baseState('FINAL')
      ..['winners'] = ['1', '2']
      ..['standings'] = [
        {'playerId': '1', 'score': 9, 'roundsWon': 2, 'totalVotes': 6},
        {'playerId': '2', 'score': 9, 'roundsWon': 2, 'totalVotes': 5},
        {'playerId': 'bot-x-0', 'score': 3, 'roundsWon': 1, 'totalVotes': 2},
      ];
    await pump(tester, roomWith(state), (_) {});
    expect(find.textContaining('Joint winners'), findsOneWidget);
    expect(find.textContaining('Aman'), findsWidgets);
  });
}
