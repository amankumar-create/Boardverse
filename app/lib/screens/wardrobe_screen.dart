import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

/// Avatar builder 🎨 + wardrobe shop 🛍️. Prices and ownership always
/// come from the server (AppState.wardrobeItems / ownedItemIds); these
/// screens only preview, buy and equip.

const _categoryMeta = <String, (IconData, String, Color)>{
  'skin': (Icons.face, 'Skin', coral),
  'hair': (Icons.content_cut, 'Hair', violet),
  'hairColor': (Icons.color_lens, 'Hair colour', pink),
  'eyes': (Icons.visibility, 'Eyes', sky),
  'mouth': (Icons.mood, 'Mouth', orange),
  'outfit': (Icons.checkroom, 'Outfit', teal),
  'outfitColor': (Icons.palette, 'Outfit colour', lime),
  'accessory': (Icons.auto_awesome, 'Extras', gold),
  'background': (Icons.wallpaper, 'Backdrop', sky),
};

void openAvatarBuilder(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const AvatarBuilderScreen()));
}

void openWardrobeShop(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const WardrobeShopScreen()));
}

Future<void> _ensureWardrobe(BuildContext context) async {
  final state = context.read<AppState>();
  if (!state.wardrobeLoaded) await state.refreshWardrobe();
}

void _snack(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

/// One catalogue tile: live preview of the item on [previewBase], name,
/// and a fixed-height state slot (price pill / owned / equipped) so the
/// grid never shifts.
class _ItemTile extends StatelessWidget {
  final WardrobeItem item;
  final AvatarConfig previewBase;
  final bool selected;
  final bool owned;
  final VoidCallback onTap;
  final double previewSize;
  const _ItemTile({
    required this.item,
    required this.previewBase,
    required this.selected,
    required this.owned,
    required this.onTap,
    this.previewSize = 48,
  });

  @override
  Widget build(BuildContext context) {
    final locked = !owned;
    final swatchCategories = {'skin', 'hairColor', 'outfitColor'};
    final showSwatch = item.swatch != null &&
        (swatchCategories.contains(item.category) ||
            (item.category == 'background' && item.free));
    return Semantics(
      button: true,
      selected: selected,
      label: '${item.name}'
          '${locked ? ', locked, ${item.price} coins' : owned && !item.free ? ', owned' : ''}'
          '${selected ? ', equipped' : ''}',
      child: PressableScale(
        onTap: onTap,
        child: Container(
          key: ValueKey('item-${item.id}'),
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 5),
          decoration: BoxDecoration(
            color: context.pal.panel,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? lime : context.pal.border,
              width: selected ? 2.6 : 1.2,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: previewSize,
                child: Center(
                  child: showSwatch
                      ? Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hexColor(item.swatch!),
                            border: Border.all(
                                color: context.pal.border, width: 1.4),
                          ),
                        )
                      : AvatarView(
                          config: previewBase.withItem(item.category, item.id),
                          size: previewSize),
                ),
              ),
              const SizedBox(height: 4),
              Text(item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              SizedBox(
                height: 20,
                child: selected
                    ? _pill(context, '✓', lime)
                    : locked
                        ? _pill(context, '🪙 ${item.price}', gold)
                        : item.free
                            ? _pill(context, 'Free', teal)
                            : _pill(context, 'Owned ✓', sky),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.pal.light ? 0.26 : 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              color: context.pal.fg(color))),
    );
  }
}

class _CategoryTabs extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelect;
  final bool includeAll;
  const _CategoryTabs(
      {required this.selected,
      required this.onSelect,
      this.includeAll = false});

  @override
  Widget build(BuildContext context) {
    final cats = [
      if (includeAll) 'all',
      ...AvatarConfig.categories,
    ];
    return SizedBox(
      height: 58,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final cat = cats[i];
          final (icon, label, color) = cat == 'all'
              ? (Icons.storefront, 'All', gold)
              : _categoryMeta[cat]!;
          final isSel = cat == selected;
          return Semantics(
            button: true,
            selected: isSel,
            label: label,
            child: PressableScale(
              onTap: () => onSelect(cat),
              child: Container(
                key: ValueKey('cat-$cat'),
                width: 54,
                decoration: BoxDecoration(
                  color: isSel
                      ? color
                      : color.withValues(
                          alpha: context.pal.light ? 0.20 : 0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon,
                    size: 25,
                    color: isSel ? Colors.black : context.pal.fg(color)),
              ),
            ),
          );
        },
      ),
    );
  }
}

Widget _loadingOrError(
    BuildContext context, String? error, VoidCallback retry) {
  return Center(
    child: error == null
        ? CircularProgressIndicator(color: context.pal.fg(lime))
        : Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🛍️', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 10),
            Text(error, style: TextStyle(color: context.pal.muted)),
            const SizedBox(height: 12),
            FilledButton(onPressed: retry, child: const Text('Retry')),
          ]),
  );
}

// ---------------------------------------------------------------- Builder
class AvatarBuilderScreen extends StatefulWidget {
  const AvatarBuilderScreen({super.key});
  @override
  State<AvatarBuilderScreen> createState() => _AvatarBuilderScreenState();
}

class _AvatarBuilderScreenState extends State<AvatarBuilderScreen> {
  AvatarConfig? _draft;
  String _category = 'hair';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      await _ensureWardrobe(context);
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;
    final draft = _draft ??= me.avatar ?? AvatarConfig.defaults;
    final byId = {for (final i in state.wardrobeItems) i.id: i};
    final lockedDraft = [
      for (final cat in AvatarConfig.categories)
        if (byId[draft[cat]] != null && !state.ownsItem(byId[draft[cat]]!))
          byId[draft[cat]]!,
    ];
    final items =
        state.wardrobeItems.where((i) => i.category == _category).toList();
    final dirty = draft != (me.avatar ?? AvatarConfig.defaults);

    return Scaffold(
      appBar: AppBar(
        title: const Text('🎨', style: TextStyle(fontSize: 24)),
        actions: [
          CoinPill(coins: me.coins),
          IconButton(
            key: const ValueKey('builder-open-shop'),
            icon: const Text('🛍️', style: TextStyle(fontSize: 21)),
            tooltip: 'Shop',
            onPressed: () => openWardrobeShop(context),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: !state.wardrobeLoaded
          ? _loadingOrError(context, _error, _load)
          : PlayfulBackground(
              accent: violet,
              child: Column(children: [
                const SizedBox(height: 6),
                // Fixed preview slot: category/item changes never shift it.
                SizedBox(
                  height: 186,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient:
                            LinearGradient(colors: [violet, pink, gold, teal]),
                      ),
                      child: AvatarView(
                          key: const ValueKey('builder-preview'),
                          config: draft,
                          size: 166),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _CategoryTabs(
                  selected: _category,
                  onSelect: (c) => setState(() => _category = c),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.80,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final item = items[i];
                      return _ItemTile(
                        item: item,
                        previewSize: 64,
                        previewBase: draft,
                        selected: draft[item.category] == item.id,
                        owned: state.ownsItem(item),
                        onTap: () => setState(() =>
                            _draft = draft.withItem(item.category, item.id)),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: lockedDraft.isNotEmpty
                        ? FilledButton.icon(
                            key: const ValueKey('builder-buy'),
                            onPressed: _busy
                                ? null
                                : () => _buyLocked(state, lockedDraft),
                            icon: const Text('🪙',
                                style: TextStyle(fontSize: 17)),
                            label: Text(lockedDraft.length == 1
                                ? '${lockedDraft.first.price} · Buy ${lockedDraft.first.name}'
                                : '${lockedDraft.fold(0, (a, i) => a + i.price)} · Buy ${lockedDraft.length} items'),
                            style: FilledButton.styleFrom(
                              backgroundColor: gold,
                              minimumSize: const Size.fromHeight(54),
                            ),
                          )
                        : FilledButton.icon(
                            key: const ValueKey('builder-save'),
                            onPressed: _busy || !dirty
                                ? null
                                : () => _save(state, draft),
                            icon: const Icon(Icons.check),
                            label: Text(dirty ? 'Save look' : 'Saved ✓'),
                            style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(54)),
                          ),
                  ),
                ),
              ]),
            ),
    );
  }

  Future<void> _buyLocked(AppState state, List<WardrobeItem> locked) async {
    setState(() => _busy = true);
    try {
      for (final item in locked) {
        await state.buyItem(item.id);
      }
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(AppState state, AvatarConfig draft) async {
    setState(() => _busy = true);
    try {
      await state.saveAvatar(draft);
      if (mounted) _snack(context, '✨ New look saved');
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

// ---------------------------------------------------------------- Shop
class WardrobeShopScreen extends StatefulWidget {
  const WardrobeShopScreen({super.key});
  @override
  State<WardrobeShopScreen> createState() => _WardrobeShopScreenState();
}

class _WardrobeShopScreenState extends State<WardrobeShopScreen> {
  String _filter = 'accessory'; // extras first: the shop window
  String? _selectedId;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      await _ensureWardrobe(context);
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;
    final myLook = me.avatar ?? AvatarConfig.defaults;
    final visible = _filter == 'all'
        ? state.wardrobeItems
        : state.wardrobeItems.where((i) => i.category == _filter).toList();
    WardrobeItem? selected;
    for (final i in state.wardrobeItems) {
      if (i.id == _selectedId) selected = i;
    }
    selected ??=
        state.wardrobeItems.where((i) => !state.ownsItem(i)).firstOrNull ??
            state.wardrobeItems.firstOrNull;
    final preview = selected == null
        ? myLook
        : myLook.withItem(selected.category, selected.id);
    final equipped =
        selected != null && myLook[selected.category] == selected.id;
    final owned = selected != null && state.ownsItem(selected);
    final affordable = selected != null && me.coins >= selected.price;

    return Scaffold(
      appBar: AppBar(
        title: const Text('🛍️', style: TextStyle(fontSize: 24)),
        actions: [
          CoinPill(coins: me.coins),
          const SizedBox(width: 14),
        ],
      ),
      body: !state.wardrobeLoaded
          ? _loadingOrError(context, _error, _load)
          : PlayfulBackground(
              accent: gold,
              child: Column(children: [
                const SizedBox(height: 4),
                // Fixed preview slot: tapping items swaps the look only.
                SizedBox(
                  height: 168,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AvatarView(
                          key: const ValueKey('shop-preview'),
                          config: preview,
                          size: 148),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: 118,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(selected?.icon ?? '✨',
                                style: const TextStyle(fontSize: 30)),
                            Text(selected?.name ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 19, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 5),
                            Text(
                              equipped
                                  ? 'Equipped ✓'
                                  : owned
                                      ? 'Owned ✓'
                                      : '🪙 ${selected?.price ?? 0}',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: context.pal
                                      .fg(equipped || owned ? teal : gold)),
                            ),
                            const SizedBox(height: 3),
                            Text('🏆 +50 · 🤝 +25 · 🎮 +10',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: context.pal.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                _CategoryTabs(
                  selected: _filter,
                  includeAll: true,
                  onSelect: (c) => setState(() => _filter = c),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.82,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final item = visible[i];
                      return _ItemTile(
                        item: item,
                        previewBase: myLook,
                        selected: selected?.id == item.id,
                        owned: state.ownsItem(item),
                        onTap: () => setState(() => _selectedId = item.id),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: FilledButton.icon(
                      key: const ValueKey('shop-action'),
                      onPressed: _busy || selected == null || equipped
                          ? null
                          : owned
                              ? () => _equip(state, preview)
                              : affordable
                                  ? () => _buy(state, selected!)
                                  : null,
                      icon: Text(
                          equipped
                              ? '✓'
                              : owned
                                  ? '✨'
                                  : '🪙',
                          style: const TextStyle(fontSize: 17)),
                      label: Text(equipped
                          ? 'Equipped'
                          : owned
                              ? 'Equip ${selected.name}'
                              : affordable
                                  ? '${selected.price} · Buy ${selected.name}'
                                  : 'Need 🪙 ${selected?.price ?? 0}'),
                      style: FilledButton.styleFrom(
                        backgroundColor: owned || equipped ? lime : gold,
                        minimumSize: const Size.fromHeight(54),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
    );
  }

  Future<void> _buy(AppState state, WardrobeItem item) async {
    // Pin selection so the preview/button stay on this item (now owned)
    // instead of jumping to the next locked one.
    setState(() {
      _busy = true;
      _selectedId = item.id;
    });
    try {
      await state.buyItem(item.id);
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _equip(AppState state, AvatarConfig preview) async {
    setState(() => _busy = true);
    try {
      await state.saveAvatar(preview);
      if (mounted) _snack(context, '✨ Equipped');
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
