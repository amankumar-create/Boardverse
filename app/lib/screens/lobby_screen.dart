import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../games/game_tiles.dart';
import '../models.dart';
import '../theme.dart';

/// Home tile order (Aman's pick): Uno, Tic-Tac-Toe, Chess, Ludo,
/// Snakes & Ladders, Connect Four, Punchline, Reversi, Dots and
/// Boxes, Battleship. Unknown/future
/// games go after these, keeping server order among themselves.
const preferredGameOrder = [
  'uno',
  'tic-tac-toe',
  'chess',
  'ludo',
  'snakes-and-ladders',
  'connect-four',
  'punchline',
  'reversi',
  'dots-and-boxes',
  'battleship',
];

List<GameInfo> orderGames(List<GameInfo> games) {
  int rank(GameInfo g) {
    final i = preferredGameOrder.indexOf(g.id);
    return i >= 0 ? i : preferredGameOrder.length;
  }

  final indexed = [for (var i = 0; i < games.length; i++) (i, games[i])];
  indexed.sort((a, b) {
    final r = rank(a.$2).compareTo(rank(b.$2));
    return r != 0 ? r : a.$1.compareTo(b.$1); // stable for unknown games
  });
  return [for (final e in indexed) e.$2];
}

/// Home: game tiles only. Joining lives in the Rooms tab (active rooms +
/// join-by-code pinned at its bottom).
class LobbyScreen extends StatelessWidget {
  final VoidCallback onEnterRoom;
  const LobbyScreen({super.key, required this.onEnterRoom});

  void _openGameSheet(BuildContext context, GameInfo game) {
    final state = context.read<AppState>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.pal.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (_) => _GameSheet(
        game: game,
        onPlayAi: (roomSize, rounds) {
          Navigator.of(context).pop();
          state.createRoom(game.id,
              vsBot: true, roomSize: roomSize, rounds: rounds);
          onEnterRoom();
        },
        onCreateRoom: (roomSize, rounds) {
          Navigator.of(context).pop();
          state.createRoom(game.id,
              vsBot: false, roomSize: roomSize, rounds: rounds);
          onEnterRoom();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final games = orderGames(state.games);
    return RefreshIndicator(
      onRefresh: state.refreshLobby,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 2 columns on phones, more as width grows; cap tile size so
          // desktop doesn't get billboard tiles.
          final columns = constraints.maxWidth < 560
              ? 2
              : constraints.maxWidth < 900
                  ? 3
                  : 4;
          return PlayfulBackground(
            accent: lime,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                const SectionHeader(
                    icon: Icons.sports_esports, color: lime, label: 'Play'),
                const SizedBox(height: 14),
                if (games.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                        child: CircularProgressIndicator(
                            color: context.pal.fg(lime))),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1,
                    ),
                    itemCount: games.length,
                    itemBuilder: (_, i) => GameTile(
                      game: games[i],
                      onTap: () => _openGameSheet(context, games[i]),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Tap-a-tile sheet: choose room size, then Play with AI (bots fill the
/// remaining seats) or Create room (share the code with friends).
class _GameSheet extends StatefulWidget {
  final GameInfo game;
  final void Function(int roomSize, int rounds) onPlayAi;
  final void Function(int roomSize, int rounds) onCreateRoom;
  const _GameSheet({
    required this.game,
    required this.onPlayAi,
    required this.onCreateRoom,
  });

  @override
  State<_GameSheet> createState() => _GameSheetState();
}

class _GameSheetState extends State<_GameSheet> {
  late int roomSize = widget.game.minPlayers;
  int rounds = 5;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final sizes = [for (var n = game.minPlayers; n <= game.maxPlayers; n++) n];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.pal.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: gameAccent(game.id).withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(game.icon, style: const TextStyle(fontSize: 32)),
              ),
              const SizedBox(width: 14),
              Text(game.name,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 20),
            const _SheetHeading('Players'),
            const SizedBox(height: 8),
            _NumberRow(
              values: sizes,
              selected: roomSize,
              accent: gameAccent(game.id),
              semanticsLabel: (n) => '$n players',
              onTap: (n) => setState(() => roomSize = n),
            ),
            if (game.id == 'punchline') ...[
              const SizedBox(height: 18),
              const _SheetHeading('Rounds'),
              const SizedBox(height: 8),
              _NumberRow(
                values: const [3, 5, 7],
                selected: rounds,
                accent: gameAccent(game.id),
                semanticsLabel: (n) => '$n rounds',
                onTap: (n) => setState(() => rounds = n),
              ),
            ],
            const SizedBox(height: 22),
            Row(children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: roomSize > 2
                      ? 'Play with AI, you plus ${roomSize - 1} bots'
                      : 'Play with AI',
                  child: PressableScale(
                    onTap: () => widget.onPlayAi(roomSize, rounds),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: lime,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(children: [
                        const Text('🤖', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 4),
                        Text(
                            roomSize > 2 ? 'AI ×${roomSize - 1}' : 'Play vs AI',
                            style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w900,
                                fontSize: 15)),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Create room and share code',
                  child: PressableScale(
                    onTap: () => widget.onCreateRoom(roomSize, rounds),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: gameAccent(game.id),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Column(children: [
                        Text('👥', style: TextStyle(fontSize: 34)),
                        SizedBox(height: 4),
                        Text('Friends',
                            style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w900,
                                fontSize: 15)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Plain-text section heading, flush left — same alignment for every
/// selector in the sheet.
class _SheetHeading extends StatelessWidget {
  final String text;
  const _SheetHeading(this.text);

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(text,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
    );
  }
}

/// Row of equal-size number chips: number alone, centred, same height
/// and gaps for every value.
class _NumberRow extends StatelessWidget {
  final List<int> values;
  final int selected;
  final Color accent;
  final String Function(int) semanticsLabel;
  final ValueChanged<int> onTap;
  const _NumberRow({
    required this.values,
    required this.selected,
    required this.accent,
    required this.semanticsLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < values.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _NumberChip(
              value: values[i],
              selected: selected == values[i],
              accent: accent,
              semanticsLabel: semanticsLabel(values[i]),
              onTap: () => onTap(values[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _NumberChip extends StatelessWidget {
  final int value;
  final bool selected;
  final Color accent;
  final String semanticsLabel;
  final VoidCallback onTap;
  const _NumberChip({
    required this.value,
    required this.selected,
    required this.accent,
    required this.semanticsLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Material(
        color: selected ? accent : context.pal.panel2,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 56,
            child: Center(
              child: ExcludeSemantics(
                child: Text('$value',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: selected ? Colors.black : context.pal.ink)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
