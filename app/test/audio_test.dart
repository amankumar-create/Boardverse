import 'package:boardverse_app/audio/audio_manager.dart';
import 'package:boardverse_app/games/dice.dart';
import 'package:boardverse_app/games/optimistic.dart';
import 'package:boardverse_app/games/uno_renderer.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records dispatched recipes; maps back to events by identity.
class FakeEngine implements AudioEngine {
  final List<AudioEvent> played = [];
  int unlocks = 0;

  @override
  void unlock() => unlocks++;

  @override
  void play(SoundRecipe recipe) {
    played.add(
        soundRecipes.entries.firstWhere((e) => identical(e.value, recipe)).key);
  }
}

Map<String, dynamic> card(String id, String color, String type, int value) =>
    {'id': id, 'color': color, 'type': type, 'value': value};

Room unoRoom(Map<String, dynamic> state) => Room.fromJson({
      'code': 'UNO123',
      'gameId': 'uno',
      'gameName': 'Uno',
      'hostId': '1',
      'status': 'PLAYING',
      'minPlayers': 2,
      'maxPlayers': 4,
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
      ],
      'state': state,
    });

Map<String, dynamic> unoState() => {
      'players': ['1', '2'],
      'turn': 0,
      'finished': false,
      'winner': null,
      'lastEvent': 'Played red 5',
      'activeColor': 'red',
      'direction': 1,
      'moveSeq': 3,
      'lastPlayed': null,
      'lastDraw': null,
      'finalScore': null,
      'handCounts': {'1': 4, '2': 7},
      'unoPlayerIds': <String>[],
      'discardTop': card('t', 'red', 'number', 5),
      'discardCount': 4,
      'drawCount': 80,
      'myHand': [
        card('a', 'red', 'number', 3),
        card('b', 'blue', 'number', 9),
        card('c', 'red', 'draw2', -1),
        card('d', 'green', 'number', 5),
      ],
      'awaitingDrawDecision': false,
      'myDrawnCardId': null,
      'playableCardIds': ['a', 'c', 'd'],
    };

Future<void> pumpUno(WidgetTester tester, Room room) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: boardverseTheme(light: false),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Builder(
            builder: (context) => unoRenderer(context, room, '1', (_) {}),
          ),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('AudioManager', () {
    late FakeEngine engine;
    late DateTime now;
    late AudioManager audio;

    setUp(() {
      engine = FakeEngine();
      now = DateTime(2027, 1, 2);
      audio = AudioManager(engine: engine, clock: () => now);
    });

    test('dedupe: same key plays once, different key plays again', () {
      expect(audio.play(AudioEvent.cardPlay, dedupeKey: 'uno:X:4'), isTrue);
      now = now.add(const Duration(seconds: 1));
      expect(audio.play(AudioEvent.cardPlay, dedupeKey: 'uno:X:4'), isFalse);
      expect(audio.play(AudioEvent.cardPlay, dedupeKey: 'uno:X:5'), isTrue);
      expect(engine.played, [AudioEvent.cardPlay, AudioEvent.cardPlay]);
    });

    test('cooldown suppresses rapid repeats', () {
      expect(audio.play(AudioEvent.tokenMove), isTrue);
      now = now.add(const Duration(milliseconds: 30));
      expect(audio.play(AudioEvent.tokenMove), isFalse);
      now = now.add(const Duration(milliseconds: 60));
      expect(audio.play(AudioEvent.tokenMove), isTrue);
    });

    test('mute blocks playback and queued sounds', () {
      audio.setEnabled(false);
      expect(audio.play(AudioEvent.win), isFalse);
      audio.beginAnimation('a');
      audio.playAfterAnimations(AudioEvent.yourTurn);
      audio.endAnimation('a');
      expect(engine.played, isEmpty);
    });

    test('mute choice persists', () async {
      SharedPreferences.setMockInitialValues({});
      audio.setEnabled(false);
      await Future<void>.delayed(Duration.zero);
      final reloaded = AudioManager(engine: FakeEngine());
      await reloaded.loadSettings();
      expect(reloaded.enabled, isFalse);
    });

    test('playAfterAnimations waits for last animation, in order', () {
      audio.beginAnimation('flight');
      audio.beginAnimation('dice');
      audio.playAfterAnimations(AudioEvent.yourTurn, dedupeKey: 't1');
      audio.endAnimation('flight');
      expect(engine.played, isEmpty);
      audio.endAnimation('dice');
      expect(engine.played, [AudioEvent.yourTurn]);
      // Same turn key again (repeat broadcast): deduped.
      audio.playAfterAnimations(AudioEvent.yourTurn, dedupeKey: 't1');
      expect(engine.played, [AudioEvent.yourTurn]);
    });

    test('queued sound dropped if animation stuck too long', () {
      audio.beginAnimation('stuck');
      audio.playAfterAnimations(AudioEvent.win);
      now = now.add(const Duration(seconds: 30));
      audio.endAnimation('stuck');
      expect(engine.played, isEmpty);
    });

    test('resetAnimations drops queue (leaving room)', () {
      audio.beginAnimation('flight');
      audio.playAfterAnimations(AudioEvent.win);
      audio.resetAnimations();
      expect(audio.hasActiveAnimations, isFalse);
      expect(audio.queuedCount, 0);
      expect(engine.played, isEmpty);
    });

    test('engine failure never throws', () {
      final broken = AudioManager(engine: _BrokenEngine(), clock: () => now);
      expect(broken.play(AudioEvent.win), isFalse);
      broken.unlock(); // no throw
    });
  });

  group('sync hooks', () {
    late FakeEngine engine;

    late DateTime now;
    setUp(() {
      engine = FakeEngine();
      now = DateTime(2027, 1, 2);
      AudioManager.instance.debugSetEngine(engine);
      AudioManager.instance.debugSetClock(() => now);
      AudioManager.instance.setEnabled(true);
      AudioManager.instance.debugResetState();
    });

    testWidgets(
        'uno optimistic play: whoosh at flight start, '
        'confirm does not replay', (tester) async {
      final original = unoRoom(unoState());
      await pumpUno(tester, original);
      expect(engine.played, isEmpty); // first load is silent

      final optimistic = applyOptimisticMove(
          'uno', unoState(), {'action': 'play', 'cardId': 'a'}, 0);
      await pumpUno(tester, original.copyWithState(optimistic));
      await tester.pump(const Duration(milliseconds: 50));
      expect(engine.played, [AudioEvent.cardPlay]);

      // Server confirm: same moveSeq, optimistic flag gone.
      final confirmed = Map<String, dynamic>.from(optimistic!)
        ..remove('optimistic');
      await pumpUno(tester, original.copyWithState(confirmed));
      await tester.pump(const Duration(milliseconds: 900));
      expect(engine.played, [AudioEvent.cardPlay]); // still one
    });

    testWidgets(
        'uno penalty draws: each card sounds at its own '
        'flight start, staggered', (tester) async {
      final original = unoRoom(unoState());
      await pumpUno(tester, original);
      final optimistic = applyOptimisticMove(
          'uno', unoState(), {'action': 'play', 'cardId': 'c'}, 0);
      await pumpUno(tester, original.copyWithState(optimistic));
      await tester.pump(const Duration(milliseconds: 50));
      // Throw whoosh only; penalty cards haven't lifted yet.
      expect(engine.played, [AudioEvent.cardPlay]);
      // First penalty flight starts at 550ms.
      now = now.add(const Duration(milliseconds: 560));
      await tester.pump(const Duration(milliseconds: 560));
      expect(engine.played, [AudioEvent.cardPlay, AudioEvent.cardPenalty]);
      // Second at 850ms.
      now = now.add(const Duration(milliseconds: 320));
      await tester.pump(const Duration(milliseconds: 320));
      expect(engine.played, [
        AudioEvent.cardPlay,
        AudioEvent.cardPenalty,
        AudioEvent.cardPenalty
      ]);
      await tester.pump(const Duration(milliseconds: 800));
    });

    testWidgets(
        'dice: rattle at tumble start, land at settle, '
        'queued ding after', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: DiceTumbler(value: 0, rollSignal: 0, result: null),
        ),
      ));
      AudioManager.instance
          .playAfterAnimations(AudioEvent.yourTurn, dedupeKey: 'dice-test');
      expect(engine.played, [AudioEvent.yourTurn]); // nothing running

      engine.played.clear();
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: DiceTumbler(value: 0, rollSignal: 1, result: 4, resultSeq: 1),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 50));
      expect(engine.played, [AudioEvent.diceRoll]);
      AudioManager.instance
          .playAfterAnimations(AudioEvent.yourTurn, dedupeKey: 'dice-test-2');
      now = now.add(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 1600));
      expect(engine.played,
          [AudioEvent.diceRoll, AudioEvent.diceLand, AudioEvent.yourTurn]);
    });
  });
}

class _BrokenEngine implements AudioEngine {
  @override
  void unlock() => throw StateError('no audio');

  @override
  void play(SoundRecipe recipe) => throw StateError('no audio');
}
