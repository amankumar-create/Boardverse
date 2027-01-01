import 'package:boardverse_app/main.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('five icon-only tabs, equal slots, no text labels',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tapped = -1;
    await tester.pumpWidget(MaterialApp(
      theme: boardverseTheme(),
      home: Scaffold(
        bottomNavigationBar:
            PlayfulNav(tab: 1, unread: 3, onTap: (i) => tapped = i),
      ),
    ));
    for (final label in ['Play', 'Rooms', 'Friends', 'Ranks', 'Me']) {
      expect(find.text(label), findsNothing, reason: 'no visible $label');
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    const icons = [
      Icons.sports_esports,
      Icons.meeting_room,
      Icons.people,
      Icons.emoji_events,
      Icons.person,
    ];
    final xs = <double>[];
    for (final icon in icons) {
      expect(find.byIcon(icon), findsOneWidget);
      final center = tester.getCenter(find.byIcon(icon));
      expect(center.dx, inInclusiveRange(0, 390));
      xs.add(center.dx);
    }
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i] - xs[i - 1], closeTo(78, 2));
    }
    expect(find.text('3'), findsOneWidget); // unread badge
    await tester.tap(find.byIcon(Icons.person));
    expect(tapped, 4);
    await tester.tap(find.byIcon(Icons.sports_esports));
    expect(tapped, 0);
  });
}
