import 'package:boardverse_app/app_state.dart';
import 'package:boardverse_app/models.dart';
import 'package:boardverse_app/screens/profile_sheet.dart';
import 'package:boardverse_app/screens/social_screens.dart';
import 'package:boardverse_app/screens/wardrobe_screen.dart';
import 'package:boardverse_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

WardrobeItem _item(String id, String cat, String name, int price,
        [String? swatch]) =>
    WardrobeItem.fromJson({
      'id': id,
      'category': cat,
      'name': name,
      'icon': '✨',
      'price': price,
      if (swatch != null) 'swatch': swatch,
    });

/// AppState with the wardrobe server stubbed in memory: catalogue with
/// server prices, buy deducts, save records the equipped look.
class FakeState extends AppState {
  AvatarConfig? savedAvatar;
  final List<String> bought = [];

  FakeState({bool light = false}) : super(lightTheme: light) {
    me = User.fromJson({
      'id': '1',
      'username': 'aman',
      'displayName': 'Aman',
      'avatarColor': '#B4FF39',
      'points': 320,
      'wins': 3,
      'gamesPlayed': 5,
      'coins': 200,
      'avatar': AvatarConfig.defaults.toJson(),
    });
    wardrobeItems = [
      _item('skin-3', 'skin', 'Honey', 0, '#E8B07D'),
      _item('hair-crop', 'hair', 'Crop', 0),
      _item('hair-long', 'hair', 'Long', 0),
      _item('hair-bun', 'hair', 'Bun', 80),
      _item('haircolor-black', 'hairColor', 'Black', 0, '#26221F'),
      _item('eyes-round', 'eyes', 'Round', 0),
      _item('mouth-smile', 'mouth', 'Smile', 0),
      _item('outfit-tee', 'outfit', 'Tee', 0),
      _item('outfitcolor-lime', 'outfitColor', 'Lime', 0, '#B4FF39'),
      _item('acc-none', 'accessory', 'None', 0),
      _item('acc-cap', 'accessory', 'Cap', 80),
      _item('acc-crown', 'accessory', 'Crown', 300),
      _item('bg-lime', 'background', 'Lime', 0, '#B4FF39'),
      _item('bg-sky', 'background', 'Sky', 0, '#4DC9FF'),
    ];
    ownedItemIds = {};
    wardrobeLoaded = true;
  }

  @override
  Future<void> refreshWardrobe() async {}

  @override
  Future<void> buyItem(String itemId) async {
    final item = wardrobeItems.firstWhere((i) => i.id == itemId);
    if (me!.coins < item.price) {
      throw Exception('Not enough coins 🪙');
    }
    bought.add(itemId);
    ownedItemIds = {...ownedItemIds, itemId};
    me = User.fromJson({...me!.toJson(), 'coins': me!.coins - item.price});
    notifyListeners();
  }

  @override
  Future<void> saveAvatar(AvatarConfig config) async {
    savedAvatar = config;
    me = User.fromJson({...me!.toJson(), 'avatar': config.toJson()});
    notifyListeners();
  }
}

Widget _app(AppState state, Widget home) => ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: boardverseTheme(light: state.lightTheme),
        home: home,
      ),
    );

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('avatar renders config, falls back to initial without one',
      (tester) async {
    _phone(tester);
    final config =
        AvatarConfig.defaults.withItem('accessory', 'acc-crown');
    await tester.pumpWidget(_app(
      FakeState(),
      Scaffold(
        body: Row(children: [
          avatar('Aman', '#B4FF39', radius: 16, config: config),
          avatar('BoardBot', '#9AA58A', radius: 16), // bot: no config
        ]),
      ),
    ));
    expect(find.byType(AvatarView), findsOneWidget);
    expect(find.text('B'), findsOneWidget); // initial fallback
    final view = tester.widget<AvatarView>(find.byType(AvatarView));
    expect(view.config['accessory'], 'acc-crown');
    // Same outer size either way (radius*2 + 2px ring each side).
    expect(tester.getSize(find.byType(AvatarView)), const Size(32, 32));
  });

  testWidgets('UserAvatar carries the config through', (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(
        state, Scaffold(body: UserAvatar(user: state.me!, radius: 20))));
    expect(find.byType(AvatarView), findsOneWidget);
  });

  testWidgets('builder: preview changes on tap, save sends the look',
      (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const AvatarBuilderScreen()));
    await tester.pump();

    AvatarConfig preview() => tester
        .widget<AvatarView>(find.byKey(const ValueKey('builder-preview')))
        .config;
    expect(preview()['hair'], 'hair-crop');
    expect(find.text('200'), findsOneWidget); // coin pill

    await tester.tap(find.byKey(const ValueKey('item-hair-long')));
    await tester.pump();
    expect(preview()['hair'], 'hair-long');

    await tester.tap(find.byKey(const ValueKey('builder-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.savedAvatar?['hair'], 'hair-long');
    expect(find.text('Saved ✓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('builder: locked premium previews, buys, then saves',
      (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const AvatarBuilderScreen()));
    await tester.pump();

    expect(find.text('🪙 80'), findsWidgets); // locked price pill
    await tester.tap(find.byKey(const ValueKey('item-hair-bun')));
    await tester.pump();
    // Try-on preview + buy bar instead of Save.
    expect(find.byKey(const ValueKey('builder-buy')), findsOneWidget);
    expect(find.text('80 · Buy Bun'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('builder-buy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.bought, ['hair-bun']);
    expect(find.text('120'), findsOneWidget); // balance pill updated
    expect(find.byKey(const ValueKey('builder-save')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('builder-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.savedAvatar?['hair'], 'hair-bun');
    expect(tester.takeException(), isNull);
  });

  testWidgets('shop: locked price, buy updates balance, equip wears it',
      (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const WardrobeShopScreen()));
    await tester.pump();

    // First unowned premium is pre-selected and previewed on my avatar.
    final preview = tester
        .widget<AvatarView>(find.byKey(const ValueKey('shop-preview')));
    expect(preview.config['hair'], 'hair-bun');
    expect(find.text('80 · Buy Bun'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shop-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.bought, ['hair-bun']);
    expect(find.text('120'), findsOneWidget); // balance updated
    expect(find.text('Equip Bun'), findsOneWidget); // owned state

    await tester.tap(find.byKey(const ValueKey('shop-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.savedAvatar?['hair'], 'hair-bun');
    expect(find.text('Equipped'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shop: unaffordable item cannot be bought', (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const WardrobeShopScreen()));
    await tester.pump();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cat-accessory')), 60,
        scrollable: find.byType(Scrollable).first);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cat-accessory')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('item-acc-crown')));
    await tester.pump();
    expect(find.text('Need 🪙 300'), findsOneWidget);
    final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('shop-action')));
    expect(button.onPressed, isNull);
    expect(state.bought, isEmpty);
  });

  testWidgets('profile: coin pill + builder/shop entries', (tester) async {
    _phone(tester);
    final state = FakeState();
    await tester.pumpWidget(_app(state, const Scaffold(body: ProfileScreen())));
    await tester.pump();
    expect(find.byType(CoinPill), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-builder')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-shop')), findsOneWidget);
    expect(find.byType(AvatarView), findsOneWidget); // big profile avatar
    expect(tester.takeException(), isNull);
  });

  for (final light in [false, true]) {
    testWidgets(
        'builder + shop fit 390x844 (${light ? 'light' : 'dark'})',
        (tester) async {
      _phone(tester);
      final state = FakeState(light: light);
      await tester.pumpWidget(_app(state, const AvatarBuilderScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Every category tab renders its grid without overflow.
      for (final cat in AvatarConfig.categories) {
        await tester.ensureVisible(find.byKey(ValueKey('cat-$cat')));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('cat-$cat')));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'builder $cat');
      }
      await tester.pumpWidget(_app(state, const WardrobeShopScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('shop-preview')), findsOneWidget);
    });
  }
}
