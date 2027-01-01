import 'package:boardverse_app/games/dice.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget harness({
  required int signal,
  int value = 2,
  int? result,
  int resultSeq = 0,
  ValueChanged<bool>? onRolling,
}) {
  return MaterialApp(
    theme: boardverseTheme(),
    home: Scaffold(
      body: Center(
        child: DiceTumbler(
          value: value,
          rollSignal: signal,
          result: result,
          resultSeq: resultSeq,
          onRollingChanged: onRolling,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('tumble starts on signal, settles on server result at ~1.5s',
      (tester) async {
    final rolling = <bool>[];
    await tester.pumpWidget(harness(signal: 0, onRolling: rolling.add));
    expect(find.byKey(const ValueKey('dice-face-2')), findsOneWidget);

    // Tap: signal bumps, no result yet — tumbling immediately.
    await tester.pumpWidget(harness(signal: 1, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 300));
    expect(rolling, [true]);

    // Server result (5) lands mid-tumble; die keeps tumbling to ~1.5s.
    await tester.pumpWidget(
        harness(signal: 1, result: 5, resultSeq: 1, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 600));
    expect(rolling, [true], reason: 'still tumbling before 1.5s');

    await tester.pump(const Duration(milliseconds: 800));
    expect(rolling, [true, false]);
    expect(find.byKey(const ValueKey('dice-face-5')), findsOneWidget);
  });

  testWidgets('slow server: keeps tumbling past 1.5s, settles on result',
      (tester) async {
    final rolling = <bool>[];
    await tester.pumpWidget(harness(signal: 0, onRolling: rolling.add));
    await tester.pumpWidget(harness(signal: 1, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 2200));
    expect(rolling, [true], reason: 'no result yet, still tumbling');

    await tester.pumpWidget(
        harness(signal: 1, result: 6, resultSeq: 1, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 100));
    expect(rolling, [true, false]);
    expect(find.byKey(const ValueKey('dice-face-6')), findsOneWidget);
  });

  testWidgets('opponent roll: result known at signal, still full tumble',
      (tester) async {
    final rolling = <bool>[];
    await tester.pumpWidget(harness(signal: 0, onRolling: rolling.add));
    await tester.pumpWidget(
        harness(signal: 1, result: 4, resultSeq: 1, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 700));
    expect(rolling, [true]);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(rolling, [true, false]);
    expect(find.byKey(const ValueKey('dice-face-4')), findsOneWidget);
  });

  testWidgets('same value rolled twice settles both times', (tester) async {
    final rolling = <bool>[];
    await tester.pumpWidget(harness(signal: 0, value: 6, onRolling: rolling.add));
    for (var i = 1; i <= 2; i++) {
      await tester.pumpWidget(
          harness(signal: i, value: 6, onRolling: rolling.add));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(harness(
          signal: i, value: 6, result: 6, resultSeq: i, onRolling: rolling.add));
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.byKey(const ValueKey('dice-face-6')), findsOneWidget);
    }
    expect(rolling, [true, false, true, false]);
  });

  testWidgets('safety timeout: result never fed, settles on server face ~3s',
      (tester) async {
    final rolling = <bool>[];
    await tester.pumpWidget(harness(signal: 0, value: 2, onRolling: rolling.add));
    // Tap; server state face updates to 6 but the result feed is missed
    // (identical event string / reconnect replay).
    await tester.pumpWidget(harness(signal: 1, value: 6, onRolling: rolling.add));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(rolling, [true], reason: 'still tumbling before the cap');
    await tester.pump(const Duration(milliseconds: 700));
    expect(rolling, [true, false],
        reason: 'Rolling can never stick past ~3s');
    expect(find.byKey(const ValueKey('dice-face-6')), findsOneWidget);
  });
}
